"""Host-side checks for fusion and local automation. Run with CPython."""

import door_access
import demo_door
import fusion
import control_logic


def expect(condition, message):
    if not condition:
        raise SystemExit(message)


def test_fusion_weighted_and_missing_sensor():
    sensors = {
        "ds18b20": {"temperature": 30.0, "status": "online"},
        "tmp36": {"temperature": 20.0, "status": "error"},
        "dht11": {"temperature": 28.0, "humidity": 40.0, "status": "online"},
        "bh1750": {"illuminance": 100.0, "status": "online"},
        "ldr": {"illuminance": None, "status": "uncalibrated"},
        "sht40": {"humidity": 60.0, "status": "online"},
    }
    weights = {
        "temperature": {"ds18b20": 0.5, "tmp36": 0.2, "dht11": 0.3},
        "light": {"bh1750": 0.7, "ldr": 0.3},
        "humidity": {"dht11": 0.6, "sht40": 0.4},
    }
    result = fusion.fuse_environment(sensors, weights)
    temperature = result["temperature"]
    expect(temperature["inputs_used"] == ["ds18b20", "dht11"], "offline temperature sensor leaked into fusion")
    expect(abs(temperature["arithmetic_mean"] - 29.0) < 0.01, "arithmetic mean")
    expect(abs(temperature["fused"] - 29.25) < 0.01, "renormalized weighted mean")
    expect(temperature["fused"] == temperature["weighted_mean"], "final fused value is the weighted mean")
    expect(result["light"]["fused"] == 100.0, "uncalibrated LDR must be excluded")
    expect(result["light"]["inputs_used"] == ["bh1750"], "ldr inputs")
    expect(abs(result["humidity"]["fused"] - 48.0) < 0.01, "humidity weighted mean")


def test_fusion_empty():
    result = fusion.fuse_environment({}, {})
    expect(result["temperature"]["fused"] is None, "missing sensors must not produce a number")
    expect(result["temperature"]["arithmetic_mean"] is None, "missing mean")


def test_fan_hysteresis_and_hold():
    rule = {
        "enabled": True,
        "onAboveC": 30,
        "offBelowC": 28,
        "minSwitchSeconds": 30,
        "minSpeed": 40,
        "maxSpeed": 100,
        "speedSpanC": 4,
    }
    on, speed, switched, status = control_logic.fan_decision(29, False, 0, rule, 100, None)
    expect((on, speed, status) == (False, 0, "holding"), "band must hold an off fan")
    on, speed, switched, status = control_logic.fan_decision(30, False, 0, rule, 100, None)
    expect(on and speed == 40 and status == "running" and switched == 100, "fan starts at minimum speed")
    on, speed, switched, status = control_logic.fan_decision(34, True, 40, rule, 110, 100)
    expect(on and speed == 100 and switched == 100, "speed may change without resetting the switch timer")
    on, speed, switched, status = control_logic.fan_decision(27, True, 80, rule, 110, 100)
    expect(on and speed == 80 and status == "holding", "hold-off must block chatter")
    on, speed, switched, status = control_logic.fan_decision(27, True, 80, rule, 140, 100)
    expect((on, speed, switched) == (False, 0, 140), "fan turns off after the hold-off")
    on, speed, switched, status = control_logic.fan_decision(None, True, 80, rule, 200, 140)
    expect((on, speed) == (True, 80) and status == "sensor_unavailable", "missing temperature must not invent a change")
    on, speed, switched, status = control_logic.fan_decision(40, False, 0, {"enabled": False}, 200, None)
    expect((on, speed, status) == (False, 0, "disabled"), "disabled rule")


def test_light_and_motion():
    rule = {"enabled": True, "targetLux": 100, "minBrightness": 0, "maxBrightness": 80}
    brightness, status = control_logic.light_brightness(150, rule)
    expect(brightness == 0 and status == "running", "bright room uses minimum brightness")
    brightness, status = control_logic.light_brightness(0, rule)
    expect(brightness == 80, "dark room uses maximum brightness")
    brightness, status = control_logic.light_brightness(None, rule)
    expect(brightness is None and status == "sensor_unavailable", "missing lux holds the light")

    motion_rule = {"enabled": True, "onBrightness": 70, "inactivitySeconds": 60}
    level, last, status = control_logic.motion_override(10, True, motion_rule, 50, None)
    expect(level == 70 and last == 50 and status == "running", "movement turns occupancy lighting on")
    level, last, status = control_logic.motion_override(10, False, motion_rule, 80, 50)
    expect(level == 70 and status == "running", "inactivity window stays on")
    level, last, status = control_logic.motion_override(10, False, motion_rule, 120, 50)
    expect(level == 10 and status == "holding", "lighting returns after inactivity")
    level, last, status = control_logic.motion_override(10, None, motion_rule, 120, 50)
    expect(level == 10 and status == "sensor_unavailable", "missing PIR does not count as motion")


def test_commands_respect_mode():
    command = {"type": "fan_set", "payload": {"state": "on", "speed": 60}}
    applied, detail, updates = control_logic.apply_command(command, "automatic")
    expect(not applied and updates is None, "automatic mode must reject direct control")
    applied, detail, updates = control_logic.apply_command(command, "manual")
    expect(applied and updates == {"fan_on": True, "fan_speed": 60}, detail)
    applied, detail, updates = control_logic.apply_command(
        {"type": "led_set", "payload": {"state": "off", "brightness": 0}},
        "manual",
    )
    expect(updates == {"led_on": False, "led_brightness": 0}, "led off")
    applied, detail, updates = control_logic.apply_command({"type": "door_open", "payload": {}}, "automatic")
    expect(applied and updates == {"door_open": True}, "door may open in automatic mode")
    applied, detail, updates = control_logic.apply_command({"type": "door_close", "payload": {}}, "automatic")
    expect(applied and updates == {"door_close": True}, "door may close in automatic mode")
    expect(control_logic.gas_alarm_active({"status": "online", "alert": True}), "gas alert must raise the alarm")
    expect(not control_logic.gas_alarm_active({"status": "online", "alert": False}), "clear gas must not alarm")


def test_door_pin_stays_on_the_controller():
    door = door_access.DoorAccess()
    door.keypad_status = "online"
    pin_hash = door_access.hash_pin("2468")
    door.apply_config({"version": 1, "pin_hash": pin_hash})
    expect(door.snapshot()["pin_set"] is True, "pin hash was not stored")
    expect("2468" not in str(door.snapshot()), "raw pin leaked into the door report")
    for key in "2468":
        door.press(key, 1000)
    expect(door.press("#", 1000) == "granted", "correct pin must unlock")
    expect(door.lock_state == "unlocked", "lock should open after the correct pin")
    door.tick(1000 + door_access.LOCK_MS)
    expect(door.lock_state == "locked", "lock should close after the open interval")
    for key in "0000":
        door.press(key, 8000)
    expect(door.press("#", 8000) == "denied", "wrong pin must stay locked")
    expect(door.lock_state == "locked", "wrong pin must not unlock")
    door.apply_config({"version": 2.0, "pin_hash": door_access.hash_pin("1357")})
    expect(door.version == 2, "a JSON whole-number version must still apply")
    for key in "1357":
        door.press(key, 9000)
    expect(door.press("#", 9000) == "granted", "updated pin must unlock")


def test_app_door_holds_until_close():
    class Config:
        SERVO_INSTALLED = False
        DOOR_OPEN_MS = 5000
        DOOR_SAFETY_MS = 60000

    door = demo_door.DemoDoor(Config())
    door.open(1000, "app")
    expect(door.state == "open", "app open must leave the door open")
    expect(door.tick(1000 + 5000) is None, "app open must not use the 5 second keypad timer")
    expect(door.state == "open", "guest entry needs the door to stay open")
    door.close()
    expect(door.state == "closed", "owner close must shut the door")
    door.open(2000, "app")
    expect(door.tick(2000 + 60000) == "closed", "forgotten app open must safety-close")
    door.open(3000, "button")
    expect(door.tick(3000 + 5000) == "closed", "button open still auto-closes")


if __name__ == "__main__":
    test_fusion_weighted_and_missing_sensor()
    test_fusion_empty()
    test_fan_hysteresis_and_hold()
    test_light_and_motion()
    test_commands_respect_mode()
    test_door_pin_stays_on_the_controller()
    test_app_door_holds_until_close()
    sigma = {
        "temperature": {"ds18b20": 0.3, "tmp36": 0.8, "dht11": 0.6},
        "light": {"bh1750": 8.0, "ldr": 20.0},
        "humidity": {"dht11": 5.0, "sht40": 2.0},
    }
    inverse = fusion.fuse_environment(
        {
            "ds18b20": {"temperature": 24.4, "status": "online"},
            "tmp36": {"temperature": 24.8, "status": "online"},
            "dht11": {"temperature": 25.0, "status": "online"},
        },
        {},
        sigma,
    )
    expect(inverse["temperature"]["fused"] is not None, "inverse-variance fusion must produce a value")
    expect("tmp36" in inverse["temperature"]["inputs_used"], "tmp36 must enter temperature fusion")
    print("fusion and automation checks passed")
