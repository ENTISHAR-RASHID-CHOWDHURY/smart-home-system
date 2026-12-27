# Hardware communication

The Pico W sends one HTTPS POST to `deviceSync` about every 10 seconds. The request header `X-Device-Key` carries the provisioning key. Wi-Fi credentials and the key are not in the JSON body and are not placed in invitation QR codes.

```json
{
  "home_id": "HOME_ID",
  "device_id": "pico_home_01",
  "firmware": "1.0.0",
  "timestamp": "2026-12-03T10:30:00Z",
  "wifi": { "connected": true, "rssi": -48 },
  "sensors": {
    "ds18b20": { "temperature": 28.5, "unit": "C", "status": "online" },
    "lm35": { "temperature": 28.2, "unit": "C", "raw_adc": 5600, "status": "online" },
    "dht11": { "temperature": 28.7, "humidity": 65, "status": "online" },
    "bh1750": { "illuminance": 320, "unit": "lux", "status": "online" },
    "ldr": { "illuminance": null, "unit": "lux", "raw_adc": 2100, "status": "uncalibrated" },
    "sht31": { "temperature": null, "humidity": null, "status": "not_installed" },
    "pir": { "motion": null, "status": "not_installed" },
    "mq2": { "raw_adc": null, "alert": null, "concentration_ppm": null, "status": "not_installed" }
  },
  "fusion": {
    "temperature": {
      "arithmetic_mean": 28.47,
      "weighted_mean": 28.51,
      "fused": 28.51,
      "unit": "C",
      "weights": { "ds18b20": 0.5, "lm35": 0.2, "dht11": 0.3 },
      "inputs_used": ["ds18b20", "lm35", "dht11"]
    },
    "light": {
      "arithmetic_mean": 320,
      "weighted_mean": 320,
      "fused": 320,
      "unit": "lux",
      "weights": { "bh1750": 1 },
      "inputs_used": ["bh1750"]
    },
    "humidity": {
      "arithmetic_mean": 65,
      "weighted_mean": 65,
      "fused": 65,
      "unit": "%",
      "weights": { "dht11": 1 },
      "inputs_used": ["dht11"]
    }
  },
  "appliances": {
    "fan": { "state": "on", "speed": 60 },
    "led": { "state": "off", "brightness": 0 },
    "buzzer": { "state": "off" }
  },
  "automation": {
    "mode": "automatic",
    "config_version": 3,
    "rules": {
      "temperature": { "enabled": true, "active": true, "status": "running" },
      "light": { "enabled": true, "active": false, "status": "running" },
      "motion": { "enabled": false, "active": false, "status": "disabled" }
    }
  },
  "command_results": [
    { "command_id": "COMMAND_ID", "status": "acknowledged", "detail": "Fan command applied." }
  ]
}
```

`timestamp` is omitted until the controller has a clock. `receivedAt` on the stored document is the server time and is what the app uses to decide whether the controller is online. A report older than 45 seconds is offline.

Sensor status is `online`, `offline`, `error`, `not_installed`, or `uncalibrated`. A value attached to any status other than `online` is dropped before it is shown. Uncalibrated LDR readings keep `raw_adc` and are excluded from fusion. MQ-2 `raw_adc` is an analog count. `concentration_ppm` stays null until calibration constants are enabled on the board.

`fused` is the weighted mean after weights are renormalized over the online inputs. The arithmetic mean is included for comparison. The Cloud Function stores those numbers and does not calculate a new fused value.

The response is:

```json
{
  "ok": true,
  "server_time": "2026-12-03T10:30:02Z",
  "automation": {
    "version": 3,
    "mode": "automatic",
    "temperature": {},
    "light": {},
    "motion": {}
  },
  "commands": [
    { "id": "COMMAND_ID", "type": "fan_set", "payload": { "state": "on", "speed": 60 } }
  ]
}
```

Command types are `fan_set`, `led_set`, and `buzzer_set`. The phone creates them with `issueCommand`. The controller applies them only while the reported mode is manual, then returns `acknowledged` or `failed` on the next sync. Commands still pending after 90 seconds are marked failed.

The firmware caches the automation object. If the POST fails, it keeps controlling from that file and retries the same acknowledgements. It does not fill in sensor numbers during the outage.

Replacing HTTPS later means a new implementation of `HardwareCommunicationService` in the app and a new transport in `firmware/pico_w/sync.py`. Screens stay on the service interface.

Wiring, pin numbers, and the electrical warning are in `firmware/pico_w/README.md`.
