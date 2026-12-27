# System architecture

```text
Sensors and actuators
        |
        v
Raspberry Pi Pico W
  calibration, fusion, local automation
        |
        | HTTPS JSON + device key
        v
Cloud Function deviceSync
        |
        v
Cloud Firestore
  live state, readings, rollups, commands
        |
        v
Flutter app
  Firebase Auth, listeners, callable functions
```

The phone never reads a sensor pin and never calculates a replacement fused value. Fusion and the fan, light, and motion decisions run on the Pico W so they continue from the last saved configuration when the network is down.

## App layers

| Layer | Responsibility |
| --- | --- |
| Screens and widgets | Layout, validation, and connection states |
| Riverpod providers | Which home, live report, history range, and account are active |
| Services | Auth, homes, invitations, automation, analytics, appliance commands |
| `HardwareCommunicationService` | The only hardware boundary: watch live state, send a command, watch its acknowledgement |
| `FirestoreHardwareChannel` | Current transport. Another protocol replaces this class only |

`FirestoreHardwareChannel` is not a stand-in device. A missing state document stays empty. A cached snapshot is not treated as a live controller. A command is successful only after its Firestore status becomes `acknowledged`.

## Navigation

Signed-out users can open sign-in, registration, and password reset. After sign-in, a person with no home can create one or scan an invitation. Everyone else uses the six tabs: Home, Sensors, Report, Controls, Analytics, and Settings. Profile, controller, automation, notifications, people, and QR flows open above those tabs.

## Authorization

Firestore rules allow active members to read their home and deny client writes to telemetry, commands, membership, invitations, and device secrets. Callable functions check the caller's role before creating commands, changing automation, inviting people, or rotating the device key. The Pico W authenticates with a separate device key and can write only through `deviceSync`.

Roles:

| Role | Monitor | Control appliances | Automation | Invitations | Roles and revocation |
| --- | --- | --- | --- | --- | --- |
| Owner | Yes | Yes, in manual mode | Yes | Yes | Yes, except the owner record |
| Admin | Yes | Yes, in manual mode | Yes | No | View people; revoke guests |
| Member | Yes | Yes, in manual mode | No | No | No |
| Guest | Yes | No | No | No | No |

Automatic mode rejects direct appliance commands in both the function and the firmware. The button state follows that rule, and the function still enforces it.

## Operating modes

Manual mode leaves the outputs under acknowledged commands. Automatic mode uses fused temperature and fused light on the board:

- Fan on at or above the upper threshold, off at or below the lower threshold, with a minimum time between switches.
- Fan speed rises from the configured minimum to maximum across `speedSpanC`.
- LED brightness increases as fused lux falls below the target.
- PIR motion, when installed, holds occupancy brightness until the inactivity time expires.

The app shows the saved configuration version and the version reported by the controller separately.

## History

`deviceSync` overwrites one live document on every report and, at most once every five minutes, adds a reading and updates an hourly rollup. The last hour and last 24 hours chart the readings. Seven and thirty days chart hourly averages of those stored numbers. An empty query stays an empty chart.
