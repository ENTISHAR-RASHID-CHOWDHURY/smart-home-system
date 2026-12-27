"""Physical sensor reads for the Raspberry Pi Pico W.

A sensor that is not listed as installed is reported as not_installed.
A read that fails or falls outside a physically plausible range is
reported as error with a null measurement. No substitute value is created.
"""

import time

try:
    from machine import ADC, I2C, Pin
    import dht
    import ds18x20
    import onewire
except ImportError:
    ADC = I2C = Pin = dht = ds18x20 = onewire = None


def _not_installed():
    return {"status": "not_installed"}


def _error(extra=None):
    result = {"status": "error"}
    if extra:
        result.update(extra)
    return result


def _crc8(data):
    crc = 0xFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 0x80:
                crc = ((crc << 1) ^ 0x31) & 0xFF
            else:
                crc = (crc << 1) & 0xFF
    return crc


def _calibrate(config, name, value):
    table = getattr(config, "CALIBRATION", {}) or {}
    item = table.get(name) or {}
    scale = item.get("a", 1.0)
    offset = item.get("b", 0.0)
    return (float(scale) * float(value)) + float(offset)


class SensorHub:
    def __init__(self, config):
        self.config = config
        self._ds = None
        self._ds_rom = None
        self._ds_pending = False
        self._dht = None
        self._tmp36 = None
        self._ldr = None
        self._mq2 = None
        self._pir = None
        self._i2c = None
        self.i2c = None
        self._prepare()

    def _enabled(self, name):
        return bool(self.config.SENSORS.get(name))

    def _prepare(self):
        if Pin is None:
            return
        if self._enabled("ds18b20"):
            bus = onewire.OneWire(Pin(self.config.PIN_DS18B20))
            self._ds = ds18x20.DS18X20(bus)
            roms = self._ds.scan()
            self._ds_rom = roms[0] if roms else None
            if self._ds is not None and self._ds_rom is not None:
                try:
                    self._ds.convert_temp()
                    self._ds_pending = True
                except Exception:
                    self._ds_pending = False
        if self._enabled("dht11"):
            self._dht = dht.DHT11(Pin(self.config.PIN_DHT11))
        if self._enabled("tmp36"):
            self._tmp36 = ADC(Pin(self.config.PIN_TMP36))
        if self._enabled("ldr"):
            self._ldr = ADC(Pin(self.config.PIN_LDR))
        if self._enabled("mq2"):
            self._mq2 = ADC(Pin(self.config.PIN_MQ2))
        if self._enabled("pir"):
            self._pir = Pin(self.config.PIN_PIR, Pin.IN, Pin.PULL_DOWN)
        if self._enabled("bh1750") or self._enabled("sht40") or getattr(self.config, "OLED_INSTALLED", False):
            self._i2c = I2C(
                0,
                sda=Pin(self.config.PIN_I2C_SDA),
                scl=Pin(self.config.PIN_I2C_SCL),
                freq=100000,
            )
            self.i2c = self._i2c

    def read(self):
        return {
            "ds18b20": self._read_ds18b20(),
            "tmp36": self._read_tmp36(),
            "dht11": self._read_dht11(),
            "bh1750": self._read_bh1750(),
            "ldr": self._read_ldr(),
            "sht40": self._read_sht40(),
            "pir": self._read_pir(),
            "mq2": self._read_mq2(),
        }

    def _read_ds18b20(self):
        if not self._enabled("ds18b20"):
            return {**_not_installed(), "temperature": None, "unit": "C"}
        if self._ds is None or self._ds_rom is None:
            return {**_error(), "temperature": None, "unit": "C"}
        try:
            if not self._ds_pending:
                self._ds.convert_temp()
                self._ds_pending = True
                return {**_error(), "temperature": None, "unit": "C"}
            celsius = self._ds.read_temp(self._ds_rom)
            self._ds.convert_temp()
            self._ds_pending = True
            if celsius is None or celsius < -55 or celsius > 125 or celsius == 85:
                return {**_error(), "temperature": None, "unit": "C"}
            calibrated = _calibrate(self.config, "ds18b20", celsius)
            return {"temperature": round(calibrated, 2), "unit": "C", "status": "online"}
        except Exception:
            self._ds_pending = False
            return {**_error(), "temperature": None, "unit": "C"}

    def _read_tmp36(self):
        if not self._enabled("tmp36"):
            return {**_not_installed(), "temperature": None, "unit": "C"}
        try:
            total = 0
            for _ in range(16):
                total += self._tmp36.read_u16()
            raw = int(total / 16)
            millivolts = raw / 65535 * 3300
            celsius = (millivolts - 500) / 10
            if celsius < -40 or celsius > 125:
                return {"temperature": None, "unit": "C", "raw_adc": raw, "status": "error"}
            calibrated = _calibrate(self.config, "tmp36", celsius)
            return {"temperature": round(calibrated, 2), "unit": "C", "raw_adc": raw, "status": "online"}
        except Exception:
            return {**_error(), "temperature": None, "unit": "C"}

    def _read_dht11(self):
        if not self._enabled("dht11"):
            return {**_not_installed(), "temperature": None, "humidity": None}
        try:
            self._dht.measure()
            celsius = self._dht.temperature()
            humidity = self._dht.humidity()
            if celsius < -20 or celsius > 60 or humidity < 0 or humidity > 100:
                return {"temperature": None, "humidity": None, "status": "error"}
            calibrated = _calibrate(self.config, "dht11", celsius)
            return {
                "temperature": round(float(calibrated), 2),
                "humidity": round(float(humidity), 2),
                "unit_temperature": "C",
                "unit_humidity": "%",
                "status": "online",
            }
        except Exception:
            return {"temperature": None, "humidity": None, "status": "error"}

    def _read_bh1750(self):
        if not self._enabled("bh1750"):
            return {**_not_installed(), "illuminance": None, "unit": "lux"}
        try:
            self._i2c.writeto(self.config.BH1750_ADDRESS, b"\x20")
            time.sleep_ms(180)
            data = self._i2c.readfrom(self.config.BH1750_ADDRESS, 2)
            lux = ((data[0] << 8) | data[1]) / 1.2
            if lux < 0 or lux > 1000000:
                return {"illuminance": None, "unit": "lux", "status": "error"}
            calibrated = _calibrate(self.config, "bh1750", lux)
            return {"illuminance": round(calibrated, 1), "unit": "lux", "status": "online"}
        except Exception:
            return {"illuminance": None, "unit": "lux", "status": "error"}

    def _read_ldr(self):
        if not self._enabled("ldr"):
            return {**_not_installed(), "illuminance": None, "unit": "lux"}
        try:
            raw = self._ldr.read_u16()
            if not self.config.LDR_CALIBRATED:
                return {
                    "illuminance": None,
                    "unit": "lux",
                    "raw_adc": raw,
                    "status": "uncalibrated",
                }
            ratio = max(raw, 1) / 65535
            lux = float(self.config.LDR_A) * (ratio ** float(self.config.LDR_B))
            lux = _calibrate(self.config, "ldr", lux)
            if lux < 0 or lux > 1000000:
                return {"illuminance": None, "unit": "lux", "raw_adc": raw, "status": "error"}
            return {"illuminance": round(lux, 1), "unit": "lux", "raw_adc": raw, "status": "online"}
        except Exception:
            return {"illuminance": None, "unit": "lux", "status": "error"}

    def _read_sht40(self):
        if not self._enabled("sht40"):
            return {**_not_installed(), "temperature": None, "humidity": None}
        try:
            self._i2c.writeto(self.config.SHT40_ADDRESS, b"\xFD")
            time.sleep_ms(10)
            data = self._i2c.readfrom(self.config.SHT40_ADDRESS, 6)
            if _crc8(data[0:2]) != data[2] or _crc8(data[3:5]) != data[5]:
                return {"temperature": None, "humidity": None, "status": "error"}
            temp_raw = (data[0] << 8) | data[1]
            hum_raw = (data[3] << 8) | data[4]
            celsius = -45 + (175 * temp_raw / 65535)
            humidity = -6 + (125 * hum_raw / 65535)
            if humidity < 0:
                humidity = 0
            if humidity > 100:
                humidity = 100
            if celsius < -40 or celsius > 125:
                return {"temperature": None, "humidity": None, "status": "error"}
            return {
                "temperature": round(celsius, 2),
                "humidity": round(humidity, 2),
                "unit_temperature": "C",
                "unit_humidity": "%",
                "status": "online",
            }
        except Exception:
            return {"temperature": None, "humidity": None, "status": "error"}

    def _read_pir(self):
        if not self._enabled("pir"):
            return {**_not_installed(), "motion": None}
        try:
            return {"motion": bool(self._pir.value()), "status": "online"}
        except Exception:
            return {"motion": None, "status": "error"}

    def _read_mq2(self):
        if not self._enabled("mq2"):
            return {**_not_installed(), "raw_adc": None, "alert": None, "concentration_ppm": None}
        try:
            raw = self._mq2.read_u16()
            threshold = self.config.MQ2_ALERT_RAW
            alert = None if threshold is None else raw >= int(threshold)
            ppm = None
            status = "online"
            if self.config.MQ2_CALIBRATED:
                ppm = self._mq2_ppm(raw)
                if ppm is None:
                    status = "error"
            return {
                "raw_adc": raw,
                "alert": alert,
                "concentration_ppm": ppm,
                "status": status,
            }
        except Exception:
            return {"raw_adc": None, "alert": None, "concentration_ppm": None, "status": "error"}

    def _mq2_ppm(self, raw):
        """Optional power-curve estimate. Used only when calibration constants are set.

        The analog count is not itself a gas concentration.
        """
        try:
            ratio = max(raw, 1) / 65535
            ppm = float(self.config.MQ2_PPM_A) * (ratio ** float(self.config.MQ2_PPM_B))
        except Exception:
            return None
        if ppm < 0 or ppm > 100000:
            return None
        return round(ppm, 1)
