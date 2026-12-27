"""Door keypad and lock checks. The 4-digit code is verified on the Pico.

The app sends only a SHA-256 hash. The raw code is never stored in the
sync response. QR invitation scanning is separate and is not handled here.
"""

import hashlib

try:
    import ubinascii as binascii
except ImportError:
    import binascii

try:
    from time import ticks_add, ticks_diff
except ImportError:
    def ticks_add(ticks, delta):
        return ticks + delta

    def ticks_diff(later, earlier):
        return later - earlier

LOCK_MS = 5000
LOCKOUT_MS = 60000
MAX_FAILURES = 5

KEYS = (
    ("1", "2", "3", "A"),
    ("4", "5", "6", "B"),
    ("7", "8", "9", "C"),
    ("*", "0", "#", "D"),
)


def hash_pin(pin):
    digest = hashlib.sha256(pin.encode()).digest()
    return binascii.hexlify(digest).decode()


def pin_matches(pin, pin_hash):
    if not pin_hash or not isinstance(pin, str) or len(pin) != 4 or not pin.isdigit():
        return False
    return hash_pin(pin) == pin_hash


def whole_version(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, float) and value == int(value):
        return int(value)
    if isinstance(value, str) and value.isdigit():
        return int(value)
    return None


class DoorAccess:
    def __init__(self):
        self.pin_hash = None
        self.version = 0
        self.entered = ""
        self.failures = 0
        self.lockout_until = 0
        self.unlocked_until = 0
        self.last_result = "idle"
        self.keypad_status = "not_installed"
        self.lock_state = "locked"

    def apply_config(self, config):
        if not isinstance(config, dict):
            return
        version = whole_version(config.get("version"))
        pin_hash = config.get("pin_hash")
        if version is None:
            return
        if version < self.version:
            return
        self.version = version
        if isinstance(pin_hash, str) and len(pin_hash) == 64:
            self.pin_hash = pin_hash
        else:
            self.pin_hash = None

    def press(self, key, now_ms):
        if self.keypad_status != "online":
            return None
        if self.lockout_until and ticks_diff(now_ms, self.lockout_until) < 0:
            self.last_result = "locked_out"
            return "locked_out"
        if key == "*":
            self.entered = ""
            self.last_result = "idle"
            return "cleared"
        if key == "#":
            return self._submit(now_ms)
        if key in "0123456789" and len(self.entered) < 4:
            self.entered += key
            return "digit"
        return None

    def tick(self, now_ms):
        if self.unlocked_until and ticks_diff(now_ms, self.unlocked_until) >= 0:
            self.unlocked_until = 0
            self.lock_state = "locked"
            return "relock"
        if self.lockout_until and ticks_diff(now_ms, self.lockout_until) >= 0:
            self.lockout_until = 0
            self.failures = 0
            if self.last_result == "locked_out":
                self.last_result = "idle"
        return None

    def snapshot(self):
        return {
            "keypad": self.keypad_status,
            "lock": self.lock_state if self.keypad_status == "online" else None,
            "pin_set": self.pin_hash is not None,
            "pin_version": self.version,
            "last_result": self.last_result,
        }

    def _submit(self, now_ms):
        entered = self.entered
        self.entered = ""
        if pin_matches(entered, self.pin_hash):
            self.failures = 0
            self.lock_state = "unlocked"
            self.unlocked_until = ticks_add(now_ms, LOCK_MS)
            self.last_result = "granted"
            return "granted"
        self.failures += 1
        self.last_result = "denied"
        if self.failures >= MAX_FAILURES:
            self.lockout_until = ticks_add(now_ms, LOCKOUT_MS)
            self.last_result = "locked_out"
            return "locked_out"
        return "denied"


class Keypad:
    def __init__(self, config):
        self.ready = False
        self._rows = []
        self._cols = []
        self._last = None
        if not getattr(config, "KEYPAD_INSTALLED", False):
            return
        try:
            from machine import Pin
        except ImportError:
            return
        self._rows = [Pin(pin, Pin.OUT) for pin in config.PIN_KEYPAD_ROWS]
        self._cols = [Pin(pin, Pin.IN, Pin.PULL_UP) for pin in config.PIN_KEYPAD_COLS]
        for row in self._rows:
            row.value(1)
        self.ready = True

    def read_key(self):
        if not self.ready:
            return None
        found = None
        for row_index, row in enumerate(self._rows):
            row.value(0)
            for col_index, col in enumerate(self._cols):
                if col.value() == 0:
                    found = KEYS[row_index][col_index]
            row.value(1)
        if found is None:
            self._last = None
            return None
        if found == self._last:
            return None
        self._last = found
        return found
