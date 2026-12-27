"""Compute MAE and RMSE for sensor fusion experiments.

CSV columns:
timestamp,sht40,ds18b20,tmp36,dht11,bh1750,ldr

The SHT40 is the temperature reference. The BH1750 is the light reference
when both light columns are present. Failed or blank readings are skipped.
"""

import csv
import math
import sys


def _number(value):
    if value is None:
        return None
    text = str(value).strip()
    if not text:
        return None
    try:
        number = float(text)
    except ValueError:
        return None
    if not math.isfinite(number):
        return None
    return number


def _metrics(errors):
    if not errors:
        return None, None, 0
    mae = sum(abs(error) for error in errors) / len(errors)
    rmse = math.sqrt(sum(error * error for error in errors) / len(errors))
    return mae, rmse, len(errors)


def _mean(values):
    return sum(values) / len(values)


def _weighted(values, weights):
    total = 0.0
    weight_sum = 0.0
    for name, value in values.items():
        weight = weights.get(name, 0.0)
        total += value * weight
        weight_sum += weight
    if weight_sum <= 0:
        return None
    return total / weight_sum


def evaluate(path):
    series = {
        "ds18b20": [],
        "tmp36": [],
        "dht11": [],
        "plain_mean": [],
        "weighted_mean": [],
        "bh1750": [],
        "ldr": [],
        "light_mean": [],
    }
    temp_weights = {"ds18b20": 0.5, "tmp36": 0.2, "dht11": 0.3}
    with open(path, newline="") as handle:
        for row in csv.DictReader(handle):
            reference = _number(row.get("sht40"))
            temps = {
                name: _number(row.get(name))
                for name in ("ds18b20", "tmp36", "dht11")
            }
            present = {name: value for name, value in temps.items() if value is not None}
            if reference is not None:
                for name, value in present.items():
                    series[name].append(value - reference)
                if present:
                    series["plain_mean"].append(_mean(list(present.values())) - reference)
                    weighted = _weighted(present, temp_weights)
                    if weighted is not None:
                        series["weighted_mean"].append(weighted - reference)
            light_ref = _number(row.get("bh1750"))
            ldr = _number(row.get("ldr"))
            if light_ref is not None:
                series["bh1750"].append(0.0)
                if ldr is not None:
                    series["ldr"].append(ldr - light_ref)
                    series["light_mean"].append(((light_ref + ldr) / 2) - light_ref)

    print("series,mae,rmse,samples")
    for name, errors in series.items():
        mae, rmse, count = _metrics(errors)
        if count == 0:
            print("%s,,,%d" % (name, count))
        else:
            print("%s,%.4f,%.4f,%d" % (name, mae, rmse, count))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python fusion_metrics.py readings.csv")
    evaluate(sys.argv[1])
