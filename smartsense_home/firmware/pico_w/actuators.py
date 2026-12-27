"""Logic-level outputs for the fan, lamp, and buzzer.

GPIO pins must drive a transistor, MOSFET, or relay module. Do not connect
mains wiring to the Pico. Follow the driver module rating and the lab's
electrical safety rules.
"""

try:
    from machine import PWM, Pin
except ImportError:
    PWM = Pin = None


class Actuators:
    def __init__(self, config):
        self.ready = False
        self.fan_on = False
        self.fan_speed = 0
        self.led_on = False
        self.led_brightness = 0
        self.buzzer_on = False
        self.lock_unlocked = False
        self._fan = None
        self._led = None
        self._buzzer = None
        self._lock = None
        if PWM is None:
            return
        self._fan = PWM(Pin(config.PIN_FAN))
        self._fan.freq(25000)
        self._led = PWM(Pin(config.PIN_LED))
        self._led.freq(1000)
        self._buzzer = Pin(config.PIN_BUZZER, Pin.OUT)
        if getattr(config, "KEYPAD_INSTALLED", False):
            self._lock = Pin(config.PIN_LOCK, Pin.OUT)
        self.ready = True
        self._write_outputs()

    def set_fan(self, on, speed):
        speed = int(speed)
        self.fan_on = bool(on) and speed > 0
        self.fan_speed = speed if self.fan_on else 0
        self._write_outputs()

    def set_led(self, on, brightness):
        brightness = int(brightness)
        self.led_on = bool(on) and brightness > 0
        self.led_brightness = brightness if self.led_on else 0
        self._write_outputs()

    def set_buzzer(self, on):
        self.buzzer_on = bool(on)
        self._write_outputs()

    def set_lock(self, unlocked):
        self.lock_unlocked = bool(unlocked)
        self._write_outputs()

    def apply_updates(self, updates):
        if "fan_on" in updates or "fan_speed" in updates:
            self.set_fan(updates.get("fan_on", self.fan_on), updates.get("fan_speed", self.fan_speed))
        if "led_on" in updates or "led_brightness" in updates:
            self.set_led(updates.get("led_on", self.led_on), updates.get("led_brightness", self.led_brightness))
        if "buzzer_on" in updates:
            self.set_buzzer(updates["buzzer_on"])
        if updates.get("door_open"):
            return "door_open"

    def snapshot(self):
        if not self.ready:
            return {
                "fan": {"state": None, "speed": None},
                "led": {"state": None, "brightness": None},
                "buzzer": {"state": None},
            }
        return {
            "fan": {"state": "on" if self.fan_on else "off", "speed": self.fan_speed},
            "led": {"state": "on" if self.led_on else "off", "brightness": self.led_brightness},
            "buzzer": {"state": "on" if self.buzzer_on else "off"},
        }

    def _write_outputs(self):
        if not self.ready:
            return
        self._fan.duty_u16(int(self.fan_speed / 100 * 65535))
        self._led.duty_u16(int(self.led_brightness / 100 * 65535))
        self._buzzer.value(1 if self.buzzer_on else 0)
        if self._lock is not None:
            self._lock.value(1 if self.lock_unlocked else 0)
