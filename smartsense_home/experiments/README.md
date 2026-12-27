# Fusion experiments

Record one row per sample while the SHT40 is the temperature reference.

```text
python fusion_metrics.py sample_readings.csv
```

The sample file uses the 25 December handout readings. It is a format check, not the final MAE/RMSE table. Collect a full run, including a sensor-failure pass, before filling the report.

# Demo checklist

1. All sensors read for one hour with no freeze. The firmware watchdog restarts a hung loop.
2. Fused temperature and light appear on the OLED and in the app.
3. Unplug one temperature sensor: OLED and app show FAULT, fusion and fan continue.
4. Warm the sensors: the fan starts. Cover the light sensors: the LEDs brighten.
5. Hand sanitizer near the MQ-2: buzzer and fan override, even with Wi-Fi off.
6. Owner taps Open door: the servo stays open. Owner taps Close door: the servo closes. The door log names the owner.
7. A guest does not use the app. The owner opens the door from Controls to let the guest in, then closes it.
8. A non-owner account cannot open or close the door.
9. If the owner leaves the door open, the controller closes it after 60 seconds.
10. Turn Wi-Fi off: automation and the gas alarm continue.
11. Run `fusion_metrics.py` on the collected CSV and put MAE/RMSE in the report.
