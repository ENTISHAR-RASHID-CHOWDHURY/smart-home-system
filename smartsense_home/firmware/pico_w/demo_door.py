"""SG90 demo door. The servo opens from the owner app, the keypad, the mode button, or the gas alarm."""

try:
    from machine import PWM, Pin
except ImportError:
    PWM = Pin = None

try:
    from time import ticks_add, ticks_diff
except ImportError:
    def ticks_add(ticks, delta):
        return ticks + delta

    def ticks_diff(later, earlier):
        return later - earlier


class DemoDoor:
    def __init__(self, config):
        self.ready = False
        self.state = "closed"
        self.source = None
        self._pwm = None
        self._open_until = 0
        self._closed_us = int(getattr(config, "SERVO_CLOSED_US", 500))
        self._open_us = int(getattr(config, "SERVO_OPEN_US", 2400))
        self._hold_ms = int(getattr(config, "DOOR_OPEN_MS", 5000))
        self._safety_ms = int(getattr(config, "DOOR_SAFETY_MS", 60000))
        if not getattr(config, "SERVO_INSTALLED", False) or PWM is None:
            return
        self._pwm = PWM(Pin(config.PIN_SERVO))
        self._pwm.freq(50)
        self.ready = True
        self.close()

    def _duty(self, pulse_us):
        return int(pulse_us * 65535 / 20000)

    def _write(self, pulse_us):
        if self._pwm is not None:
            self._pwm.duty_u16(self._duty(pulse_us))

    def open(self, now_ms, source, hold_ms=None):
        self.state = "open"
        self.source = source
        if hold_ms is None:
            hold_ms = self._safety_ms if source == "app" else self._hold_ms
        hold_ms = int(hold_ms)
        self._open_until = ticks_add(now_ms, hold_ms) if hold_ms > 0 else 0
        self._write(self._open_us)
        return "open"

    def close(self):
        self.state = "closed"
        self.source = None
        self._open_until = 0
        self._write(self._closed_us)
        return "closed"

    def tick(self, now_ms):
        if self.state == "open" and self._open_until and ticks_diff(now_ms, self._open_until) >= 0:
            self.close()
            return "closed"
        return None

    def snapshot(self):
        return {
            "servo": self.state if self.ready else None,
            "servo_ready": self.ready,
            "opened_by": self.source,
        }
