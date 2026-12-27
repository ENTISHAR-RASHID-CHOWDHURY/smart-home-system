"""Local automation decisions executed on the Raspberry Pi Pico W.

These functions keep running from the last confirmed configuration when
the network is unavailable. None means the caller must hold the current
actuator output instead of inventing a new one.
"""


def _clamp(value, low, high):
    return max(low, min(high, value))


def fan_decision(temp_c, currently_on, current_speed, rule, now_s, last_switch_s):
    if not rule or not rule.get("enabled"):
        return currently_on, current_speed, last_switch_s, "disabled"
    if temp_c is None:
        return currently_on, current_speed, last_switch_s, "sensor_unavailable"

    on_above = float(rule["onAboveC"])
    off_below = float(rule["offBelowC"])
    min_speed = int(rule["minSpeed"])
    max_speed = int(rule["maxSpeed"])
    span = float(rule["speedSpanC"])
    min_gap = int(rule.get("minSwitchSeconds") or 0)

    desired_on = currently_on
    desired_speed = current_speed
    status = "holding"

    if temp_c >= on_above:
        if span <= 0:
            speed = max_speed
        else:
            ratio = _clamp((float(temp_c) - on_above) / span, 0.0, 1.0)
            speed = int(round(min_speed + ratio * (max_speed - min_speed)))
        desired_on = True
        desired_speed = int(_clamp(speed, 0, 100))
        status = "running"
    elif temp_c <= off_below:
        desired_on = False
        desired_speed = 0
        status = "running"

    if desired_on != currently_on:
        if last_switch_s is not None and (now_s - last_switch_s) < min_gap:
            return currently_on, current_speed, last_switch_s, "holding"
        return desired_on, desired_speed, now_s, status
    return desired_on, desired_speed if desired_on else 0, last_switch_s, status


def light_brightness(lux, rule):
    if not rule or not rule.get("enabled"):
        return None, "disabled"
    if lux is None:
        return None, "sensor_unavailable"
    target = float(rule["targetLux"])
    min_b = int(rule["minBrightness"])
    max_b = int(rule["maxBrightness"])
    if target <= 0:
        return None, "sensor_unavailable"
    if lux >= target:
        return int(_clamp(min_b, 0, 100)), "running"
    ratio = _clamp((target - float(lux)) / target, 0.0, 1.0)
    brightness = int(round(min_b + ratio * (max_b - min_b)))
    return int(_clamp(brightness, 0, 100)), "running"


def motion_override(brightness, motion, rule, now_s, last_motion_s):
    """PIR reports movement, not continuous presence.

    While movement is true, and for inactivitySeconds after the last
    movement, occupancy brightness replaces the ambient-light brightness.
    """
    if not rule or not rule.get("enabled"):
        return brightness, last_motion_s, "disabled"
    if motion is None:
        return brightness, last_motion_s, "sensor_unavailable"
    inactivity = int(rule.get("inactivitySeconds") or 0)
    on_brightness = int(_clamp(int(rule.get("onBrightness") or 0), 0, 100))
    if motion:
        return on_brightness, now_s, "running"
    if last_motion_s is not None and (now_s - last_motion_s) < inactivity:
        return on_brightness, last_motion_s, "running"
    return brightness, last_motion_s, "holding"


def _whole_number(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, float) and value == int(value):
        return int(value)
    return None


def gas_alarm_active(mq2):
    return isinstance(mq2, dict) and mq2.get("status") == "online" and mq2.get("alert") is True


def apply_command(command, mode):
    """Return (applied, detail, updates).

    updates is a dict of actuator fields, or None when the command is rejected.
    Appliance commands are applied only in manual mode so local automation
    keeps ownership of the outputs while automatic mode is active.
    The demo door can open or close in either mode.
    """
    if not isinstance(command, dict):
        return False, "The command payload was empty.", None
    command_type = command.get("type")
    payload = command.get("payload") or {}
    if command_type == "door_open":
        return True, "Door open command applied.", {"door_open": True}
    if command_type == "door_close":
        return True, "Door close command applied.", {"door_close": True}
    if command_type not in ("fan_set", "led_set", "buzzer_set"):
        return False, "The controller does not recognize this command.", None
    if mode != "manual":
        return False, "Automatic mode is active on the controller. Switch to manual mode to control appliances.", None

    state = payload.get("state")
    if state not in ("on", "off"):
        return False, "The requested state was invalid.", None
    if command_type == "buzzer_set":
        return True, "Buzzer command applied.", {"buzzer_on": state == "on"}

    level_key = "speed" if command_type == "fan_set" else "brightness"
    level = _whole_number(payload.get(level_key))
    if level is None or level < 0 or level > 100:
        return False, "The requested level was invalid.", None
    if state == "on" and level == 0:
        return False, "An on command requires a level from 1 to 100.", None
    if state == "off":
        level = 0
    if command_type == "fan_set":
        return True, "Fan command applied.", {"fan_on": state == "on", "fan_speed": level}
    return True, "Light command applied.", {"led_on": state == "on", "led_brightness": level}
