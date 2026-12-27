"""Sensor fusion calculated on the Raspberry Pi Pico W.

The phone displays these results and does not recompute them.
The final fused value is the inverse-variance weighted mean of readings
that survive the range and agreement checks.
"""


def _finite(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return False
    if value != value:
        return False
    if value == float("inf") or value == float("-inf"):
        return False
    return True


def _online_value(sensor, key):
    if not isinstance(sensor, dict) or sensor.get("status") != "online":
        return None
    value = sensor.get(key)
    if not _finite(value):
        return None
    return float(value)


def _median(values):
    ordered = sorted(values)
    count = len(ordered)
    if count == 0:
        return None
    mid = count // 2
    if count % 2:
        return ordered[mid]
    return (ordered[mid - 1] + ordered[mid]) / 2


def _agree(values, sigma, minimum):
    if len(values) < 3:
        return values
    kept = dict(values)
    changed = True
    while changed and len(kept) >= 3:
        changed = False
        center = _median(list(kept.values()))
        for name, value in list(kept.items()):
            limit = max(3 * float(sigma.get(name, minimum)), minimum)
            if abs(value - center) > limit:
                del kept[name]
                changed = True
                break
    return kept


def fuse_channel(pairs, weights, unit, sigma=None, minimum_delta=1.5):
    values = {}
    for name, value in pairs:
        if _finite(value):
            values[name] = float(value)
    if not values:
        return {
            "arithmetic_mean": None,
            "weighted_mean": None,
            "fused": None,
            "unit": unit,
            "weights": {},
            "inputs_used": [],
        }

    arithmetic = sum(values.values()) / len(values)
    sigma = sigma or {}
    agreed = _agree(values, sigma, minimum_delta)
    selected = {}
    for name in agreed:
        spread = sigma.get(name)
        if _finite(spread) and spread > 0:
            selected[name] = 1.0 / (float(spread) * float(spread))
        else:
            weight = weights.get(name, 0) if isinstance(weights, dict) else 0
            if _finite(weight) and weight > 0:
                selected[name] = float(weight)
    if not selected:
        selected = {name: 1.0 for name in agreed}
    total = sum(selected.values())
    normalized = {name: selected[name] / total for name in selected}
    weighted = sum(agreed[name] * normalized[name] for name in normalized)
    return {
        "arithmetic_mean": round(arithmetic, 2),
        "weighted_mean": round(weighted, 2),
        "fused": round(weighted, 2),
        "unit": unit,
        "weights": {name: round(normalized[name], 4) for name in normalized},
        "inputs_used": list(agreed.keys()),
    }


def fuse_environment(sensors, weights, sigma=None):
    sensors = sensors or {}
    weights = weights or {}
    sigma = sigma or {}
    tmp36 = sensors.get("tmp36") or sensors.get("lm35")
    sht40 = sensors.get("sht40") or sensors.get("sht31")
    return {
        "temperature": fuse_channel(
            [
                ("ds18b20", _online_value(sensors.get("ds18b20"), "temperature")),
                ("tmp36", _online_value(tmp36, "temperature")),
                ("dht11", _online_value(sensors.get("dht11"), "temperature")),
            ],
            weights.get("temperature") or {},
            "C",
            sigma.get("temperature") or {},
            1.5,
        ),
        "light": fuse_channel(
            [
                ("bh1750", _online_value(sensors.get("bh1750"), "illuminance")),
                ("ldr", _online_value(sensors.get("ldr"), "illuminance")),
            ],
            weights.get("light") or {},
            "lux",
            sigma.get("light") or {},
            15,
        ),
        "humidity": fuse_channel(
            [
                ("dht11", _online_value(sensors.get("dht11"), "humidity")),
                ("sht40", _online_value(sht40, "humidity")),
            ],
            weights.get("humidity") or {},
            "%",
            sigma.get("humidity") or {},
            8,
        ),
    }
