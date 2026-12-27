"""OLED status for fused values, sensor faults, and the demo door."""


def _value(reading, key, digits=1):
    if not isinstance(reading, dict) or reading.get("status") != "online":
        return "FAULT"
    value = reading.get(key)
    if value is None:
        return "FAULT"
    if digits == 0:
        return str(int(round(value)))
    return ("%." + str(digits) + "f") % value


class OledDisplay:
    def __init__(self, config, i2c):
        self.ready = False
        self._oled = None
        if not getattr(config, "OLED_INSTALLED", False) or i2c is None:
            return
        try:
            from ssd1306 import SSD1306

            self._oled = SSD1306(128, 64, i2c, getattr(config, "OLED_ADDRESS", 0x3C))
            self.ready = True
        except Exception:
            self.ready = False

    def show(self, fused, readings, door_state, gas_alert):
        if not self.ready:
            return
        temp = fused.get("temperature", {}).get("fused")
        lux = fused.get("light", {}).get("fused")
        humidity = fused.get("humidity", {}).get("fused")
        self._oled.fill(0)
        self._oled.text("SmartSense Home", 0, 0)
        self._oled.text("T " + ("FAULT" if temp is None else ("%.1f C" % temp)), 0, 12)
        self._oled.text("L " + ("FAULT" if lux is None else ("%d lx" % int(round(lux)))), 0, 22)
        self._oled.text("H " + ("FAULT" if humidity is None else ("%d %%" % int(round(humidity)))), 0, 32)
        self._oled.text(
            "DS %s  T36 %s" % (_value(readings.get("ds18b20"), "temperature"), _value(readings.get("tmp36"), "temperature")),
            0,
            42,
        )
        door = "OPEN" if door_state == "open" else "SHUT"
        gas = "GAS" if gas_alert else "OK"
        self._oled.text("Door %s  %s" % (door, gas), 0, 54)
        self._oled.show()
