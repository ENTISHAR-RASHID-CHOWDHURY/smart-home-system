"""SmartSense Home controller loop for the Raspberry Pi Pico W.

Sensors are read locally, fusion and automation run locally, and the
Supabase device_sync function receives reports and returns commands. A failed sync does
not stop automatic control, the gas alarm, or the demo door.
"""

import json
import time

import network

import actuators
import config
import control_logic
import demo_door
import door_access
import fusion
import oled_display
import sensors
import sync

FIRMWARE_VERSION = getattr(config, "FIRMWARE_VERSION", "1.2.0")
CACHE_PATH = "automation_cache.json"
DOOR_CACHE_PATH = "door_cache.json"
SAFE_AUTOMATION = {
    "version": 0,
    "mode": "manual",
    "temperature": {"enabled": False},
    "light": {"enabled": False},
    "motion": {"enabled": False},
}


def load_json(path, fallback):
    try:
        with open(path) as handle:
            return json.load(handle)
    except Exception:
        return fallback


def save_json(path, value):
    with open(path, "w") as handle:
        json.dump(value, handle)


def iso_now(clock_ready):
    if not clock_ready:
        return None
    year, month, day, hour, minute, second, _, _ = time.gmtime()
    return "%04d-%02d-%02dT%02d:%02d:%02dZ" % (year, month, day, hour, minute, second)


def set_clock_from_iso(value):
    try:
        import machine

        date, clock = value.replace("Z", "").split("T")
        year, month, day = [int(part) for part in date.split("-")]
        hour, minute, second = [int(float(part)) for part in clock.split(":")]
        machine.RTC().datetime((year, month, day, 0, hour, minute, second, 0))
        return True
    except Exception:
        return False


def ensure_wifi(wlan, on_wait=None):
    if wlan.isconnected():
        return True
    wlan.active(True)
    if not wlan.isconnected():
        wlan.connect(config.WIFI_SSID, config.WIFI_PASSWORD)
    started = time.ticks_ms()
    while not wlan.isconnected():
        if on_wait is not None:
            on_wait()
        if time.ticks_diff(time.ticks_ms(), started) > config.WIFI_TIMEOUT_S * 1000:
            return False
        time.sleep_ms(50)
    return True


def sync_ntp():
    try:
        import ntptime

        ntptime.settime()
        return True
    except Exception:
        return False


def rule_active(status):
    return status == "running"


def whole_number(value, fallback=0):
    try:
        return int(value)
    except Exception:
        return fallback


def commands_url():
    configured = getattr(config, "COMMANDS_URL", "")
    if isinstance(configured, str) and len(configured) > 8:
        return configured
    sync_url = config.SYNC_URL
    if sync_url.endswith("/device_sync"):
        return sync_url[: -len("/device_sync")] + "/device_commands"
    return sync_url


def build_report(mode, version, temperature_status, light_status, motion_status, rules, gas_status):
    return {
        "mode": mode,
        "config_version": version,
        "gas": gas_status,
        "rules": {
            "temperature": {
                "enabled": bool(rules.get("temperature", {}).get("enabled")),
                "active": rule_active(temperature_status),
                "status": temperature_status,
            },
            "light": {
                "enabled": bool(rules.get("light", {}).get("enabled")),
                "active": rule_active(light_status),
                "status": light_status,
            },
            "motion": {
                "enabled": bool(rules.get("motion", {}).get("enabled")),
                "active": rule_active(motion_status),
                "status": motion_status,
            },
        },
    }


def make_watchdog():
    try:
        from machine import WDT

        timeout = int(getattr(config, "WATCHDOG_MS", 8000))
        return WDT(timeout=timeout)
    except Exception:
        return None


def run():
    required = [config.WIFI_SSID, config.WIFI_PASSWORD, config.SYNC_URL, config.HOME_ID, config.DEVICE_ID, config.DEVICE_KEY, config.SUPABASE_ANON_KEY]
    if any(not isinstance(value, str) or len(value) < 2 for value in required):
        raise RuntimeError("config.py is incomplete. Copy config.py.example and set the provisioning values.")

    watchdog = make_watchdog()
    wlan = network.WLAN(network.STA_IF)
    hub = sensors.SensorHub(config)
    outputs = actuators.Actuators(config)
    keypad = door_access.Keypad(config)
    door = door_access.DoorAccess()
    servo = demo_door.DemoDoor(config)
    oled = oled_display.OledDisplay(config, hub.i2c)
    door.keypad_status = "online" if keypad.ready else "not_installed"
    door.apply_config(load_json(DOOR_CACHE_PATH, {"version": 0, "pin_hash": None}))
    automation = load_json(CACHE_PATH, SAFE_AUTOMATION)
    pending_results = []
    applied_command_ids = []
    door_events = []
    last_sync = 0
    last_commands = 0
    last_cycle = 0
    last_fan_switch = None
    last_motion = None
    clock_ready = False
    gas_latched = False
    button = None
    button_was_down = False
    try:
        from machine import Pin

        button = Pin(config.PIN_MODE_BUTTON, Pin.IN, Pin.PULL_UP)
    except Exception:
        button = None

    def feed():
        if watchdog is not None:
            watchdog.feed()

    def poll_door():
        now_ms = time.ticks_ms()
        key = keypad.read_key()
        if key is not None:
            result = door.press(key, now_ms)
            if result == "granted":
                servo.open(now_ms, "keypad")
                door_events.append({"action": "open", "source": "keypad"})
        relock = door.tick(now_ms)
        outputs.set_lock(door.lock_state == "unlocked")
        if relock == "relock" and servo.source == "keypad" and servo.state == "open":
            servo.close()
            door_events.append({"action": "close", "source": "keypad"})
        closed = servo.tick(now_ms)
        if closed == "closed":
            door_events.append({"action": "close", "source": "timer"})
        feed()

    def apply_commands(commands):
        applied = []
        for command in commands or []:
            command_id = command.get("id")
            if command_id in applied_command_ids:
                continue
            ok, detail, updates = control_logic.apply_command(command, automation.get("mode"))
            if ok and updates:
                if updates.get("door_open"):
                    servo.open(time.ticks_ms(), "app")
                    door_events.append({
                        "action": "open",
                        "source": "app",
                        "command_id": command.get("id"),
                    })
                elif updates.get("door_close"):
                    servo.close()
                    door_events.append({
                        "action": "close",
                        "source": "app",
                        "command_id": command.get("id"),
                    })
                else:
                    outputs.apply_updates(updates)
            applied.append({
                "command_id": command_id,
                "status": "acknowledged" if ok else "failed",
                "detail": detail,
            })
            if command_id is not None:
                applied_command_ids.append(command_id)
                if len(applied_command_ids) > 20:
                    del applied_command_ids[0]
        return applied

    while True:
        poll_door()
        now_ms = time.ticks_ms()

        if button is not None:
            down = button.value() == 0
            if down and not button_was_down:
                if servo.state == "open":
                    servo.close()
                    door_events.append({"action": "close", "source": "button"})
                else:
                    servo.open(now_ms, "button")
                    door_events.append({"action": "open", "source": "button"})
            button_was_down = down

        command_due = time.ticks_diff(now_ms, last_commands) >= getattr(config, "COMMAND_PERIOD_S", 1) * 1000
        if command_due and wlan.isconnected():
            last_commands = now_ms
            try:
                pulled = sync.post_commands(
                    commands_url(),
                    config.DEVICE_KEY,
                    config.SUPABASE_ANON_KEY,
                    config.HOME_ID,
                    config.DEVICE_ID,
                )
                pending_results.extend(apply_commands(pulled.get("commands")))
            except Exception:
                pass

        if time.ticks_diff(now_ms, last_cycle) < config.LOOP_PERIOD_S * 1000:
            time.sleep_ms(30)
            feed()
            continue
        last_cycle = now_ms

        try:
            wifi_ok = False
            try:
                wifi_ok = ensure_wifi(wlan, poll_door)
            except Exception:
                wifi_ok = False
            if wifi_ok and not clock_ready:
                clock_ready = sync_ntp()
            poll_door()

            readings = hub.read()
            fused = fusion.fuse_environment(
                readings,
                config.FUSION_WEIGHTS,
                getattr(config, "FUSION_SIGMA", None),
            )
            mode = automation.get("mode") if automation.get("mode") in ("automatic", "manual") else "manual"
            rules = automation
            temperature_status = "disabled"
            light_status = "disabled"
            motion_status = "disabled"
            gas_status = "clear"
            now_s = time.time()
            alarm = control_logic.gas_alarm_active(readings.get("mq2"))

            if alarm:
                gas_status = "alarm"
                outputs.set_buzzer(True)
                outputs.set_fan(True, 100)
                if not gas_latched:
                    servo.open(time.ticks_ms(), "gas", hold_ms=0)
                    door_events.append({"action": "open", "source": "gas"})
                    gas_latched = True
            else:
                if gas_latched:
                    outputs.set_buzzer(False)
                    if servo.source == "gas" and servo.state == "open":
                        servo.close()
                        door_events.append({"action": "close", "source": "gas"})
                    gas_latched = False
                gas_status = "clear" if readings.get("mq2", {}).get("status") == "online" else "unavailable"
                if mode == "automatic" and outputs.ready:
                    fan_on, fan_speed, last_fan_switch, temperature_status = control_logic.fan_decision(
                        fused["temperature"]["fused"],
                        outputs.fan_on,
                        outputs.fan_speed,
                        rules.get("temperature") or {},
                        now_s,
                        last_fan_switch,
                    )
                    outputs.set_fan(fan_on, fan_speed)
                    brightness, light_status = control_logic.light_brightness(
                        fused["light"]["fused"],
                        rules.get("light") or {},
                    )
                    motion = readings.get("pir", {}).get("motion") if readings.get("pir", {}).get("status") == "online" else None
                    brightness, last_motion, motion_status = control_logic.motion_override(
                        brightness,
                        motion,
                        rules.get("motion") or {},
                        now_s,
                        last_motion,
                    )
                    if brightness is not None:
                        outputs.set_led(brightness > 0, brightness)

            oled.show(fused, readings, servo.state, alarm)

            due = time.ticks_diff(time.ticks_ms(), last_sync) >= config.SYNC_PERIOD_S * 1000
            if wifi_ok and due:
                rssi = None
                try:
                    rssi = wlan.status("rssi")
                except Exception:
                    rssi = None
                door_report = door.snapshot()
                door_report.update(servo.snapshot())
                body = {
                    "home_id": config.HOME_ID,
                    "device_id": config.DEVICE_ID,
                    "firmware": FIRMWARE_VERSION,
                    "timestamp": iso_now(clock_ready),
                    "wifi": {"connected": True, "rssi": rssi},
                    "sensors": readings,
                    "fusion": fused,
                    "appliances": outputs.snapshot(),
                    "door": door_report,
                    "door_events": door_events[-8:],
                    "automation": build_report(
                        mode,
                        whole_number(automation.get("version"), 0),
                        temperature_status,
                        light_status,
                        motion_status,
                        rules,
                        gas_status,
                    ),
                    "command_results": pending_results,
                }
                try:
                    response = sync.post_sync(config.SYNC_URL, config.DEVICE_KEY, config.SUPABASE_ANON_KEY, body)
                    pending_results = []
                    door_events = []
                    if response.get("server_time") and not clock_ready:
                        clock_ready = set_clock_from_iso(response["server_time"])
                    if isinstance(response.get("automation"), dict):
                        automation = response["automation"]
                        save_json(CACHE_PATH, automation)
                    if isinstance(response.get("door"), dict):
                        door.apply_config(response["door"])
                        save_json(DOOR_CACHE_PATH, {
                            "version": door.version,
                            "pin_hash": door.pin_hash,
                        })
                    pending_results = apply_commands(response.get("commands"))
                    last_sync = time.ticks_ms()
                except Exception:
                    pass
        except Exception:
            pass

        poll_door()
        time.sleep_ms(30)
        feed()


if __name__ == "__main__":
    run()
