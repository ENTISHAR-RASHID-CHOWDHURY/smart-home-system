# Raspberry Pi Pico W firmware

This firmware is the only place where sensor fusion and automatic appliance control are calculated. The Flutter app displays the fusion object returned by the controller and sends appliance commands through Supabase. It does not invent readings when this board is offline.

## What the controller does

1. Read only the sensors enabled in `config.py`.
2. Reject implausible readings and mark that sensor `error` or `uncalibrated`.
3. Calculate arithmetic mean, weighted mean, and the final fused value.
4. Apply temperature, light, and motion rules locally.
5. POST a report to the Supabase `device_sync` function and apply any manual-mode commands in the response.
6. Keep the last confirmed automation file if the network request fails.

The final fused value is the weighted mean after weights are renormalized over sensors whose status is `online`. Disabled, uncalibrated, and failed sensors are left out of that calculation.

## Prepare the board

Use Raspberry Pi MicroPython for the Pico W, with the `onewire`, `ds18x20`, and `dht` modules that ship with that build.

```text
import mip
mip.install("urequests")
```

Copy every `.py` file in this folder to the board except `test_logic.py`. Copy `config.py.example` to `config.py` and fill in Wi-Fi and the values from the app's provisioning screen:

- `SYNC_URL`
- `HOME_ID`
- `DEVICE_ID`
- `DEVICE_KEY`
- `SUPABASE_ANON_KEY`

`config.py` contains the device key. Do not commit it or put it in a QR invitation.

Use the sync URL and anon key shown on the provisioning screen.

## Pins

| Function | GPIO | Notes |
| --- | --- | --- |
| I2C0 SDA | GP4 | OLED, BH1750, SHT40 |
| I2C0 SCL | GP5 | OLED, BH1750, SHT40 |
| Mode button | GP12 | Local door test, internal pull-up |
| PIR input | GP13 | Motion sensor. Keep `pir` enabled in `SENSORS` when it is wired |
| DS18B20 data | GP14 | 4.7 kΩ pull-up to 3.3 V |
| DHT11 data | GP15 | |
| Fan driver | GP16 | 25 kHz PWM |
| Door lock relay | GP17 | Optional keypad lock |
| LED driver | GP18 | PWM |
| Buzzer driver | GP20 | Logic output |
| SG90 servo | GP22 | 50 Hz. Power the servo from 5 V |
| TMP36 output | GP26 / ADC0 | (mV - 500) / 10 |
| LDR divider | GP27 / ADC1 | Calibrate before lux is published |
| MQ-2 analog | GP28 / ADC2 | Raw ADC is not a concentration |
| Keypad rows | GP6, GP7, GP8, GP9 | Optional 4x4 matrix rows |
| Keypad columns | GP2, GP3, GP10, GP11 | Optional columns. GP22 is reserved for the servo |

Set `KEYPAD_INSTALLED = True` in `config.py` only after the keypad and lock relay are wired. Enter the 4 digits, then `#`. `*` clears the entry. Five wrong codes lock the keypad for 60 seconds. The owner sets the code in the app. The controller stores only the hash and checks the code locally, including when Wi-Fi is down after the hash has been synced once. A correct code also opens the demo door.

The owner opens and closes the demo door from the app. Guests do not use the app. An app open stays open until the owner closes it, or until the 60 second safety close.

Do not connect mains voltage to the Pico. Drive a fan, lamp, or buzzer through a transistor, MOSFET, or relay module rated for the load, and follow the lab electrical safety rules. The firmware only changes GPIO and PWM.

## Calibration

`LDR_CALIBRATED` stays false until `LDR_A` and `LDR_B` are measured for the installed divider. Until then the report contains `raw_adc` and status `uncalibrated`, and the LDR is excluded from light fusion.

`MQ2_CALIBRATED` stays false unless a real curve is supplied. The app then shows the raw ADC and, if configured, a threshold alert. It does not label that count as ppm.

An enabled sensor whose analog pin is floating can still produce a number inside the accepted range. Enable a sensor only after it is wired.

## Automation behavior

Automatic mode uses the fused temperature and fused light values already calculated on the board.

- The fan turns on at or above `onAboveC` and turns off at or below `offBelowC`. Between those thresholds the previous fan state is kept.
- `minSwitchSeconds` blocks another on/off change. Speed can still change while the fan remains on.
- At the upper threshold the fan uses `minSpeed`. It reaches `maxSpeed` at `onAboveC + speedSpanC`.
- Brightness falls as fused lux rises toward `targetLux`, then stays at `minBrightness` once the room is bright enough.
- If a fused input is missing, that rule holds the current output and reports `sensor_unavailable`.
- PIR is movement, not presence. Occupancy brightness lasts until `inactivitySeconds` after the last movement.
- Manual mode ignores those rules and accepts fan, light, and buzzer commands.
- Automatic mode acknowledges appliance commands as failed so the app cannot mark them successful.

## Host checks

From this folder, on a computer:

```text
python test_logic.py
```

Those checks cover fusion math and automation decisions. They do not simulate a live home.
