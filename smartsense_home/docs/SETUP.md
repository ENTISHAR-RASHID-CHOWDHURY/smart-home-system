# Setup

## 1. Phone toolchain

Install Flutter 3.50 or a newer stable SDK, Android Studio or the Android command-line tools, and an Android device or emulator. Java 17 is sufficient for the current Android Gradle plugin.

```text
flutter pub get
flutter test
flutter run
```

The first launch without Supabase values stops on the configuration screen. That screen is not a bypass.

## 2. Supabase project

1. Create a Supabase project.
2. Enable Email sign-in in Authentication.
3. Run `supabase/schema.sql` in the SQL editor. If the project was created earlier, also run `supabase/gap_fill.sql`, `supabase/owner_door.sql`, and `supabase/motion_history.sql`.
4. Put the project URL and anon key in `lib/supabase_options.dart`, or pass `SUPABASE_URL` and `SUPABASE_ANON_KEY` when building.

The anon key is a public client key. Row Level Security and the SQL functions enforce access. Do not put the service-role key in the app.

## 3. Create the owner account

Run the app, register with an email and password, and create a home. Save the device id, sync URL, and device key from the provisioning screen. The key is not shown again unless the owner rotates it.

## 4. Pico W

Follow `firmware/pico_w/README.md`. Copy the Python files to the board, install `urequests`, and fill `config.py` from the provisioning screen. Enable only the sensors that are wired. Leave LDR and MQ-2 calibration off until the constants have been measured.

Power the fan, lamp, and buzzer through a driver module. Do not connect mains voltage to the Pico.

## 5. Confirm the path

- The Home tab stays empty until a report arrives, then shows fused values and each sensor's reading and fault status.
- Disconnecting the board changes the Pico W status to offline after the stale timeout. The last report remains labeled as the last report.
- A fan command in manual mode stays pending until the controller acknowledges or fails it.
- Automatic mode disables direct appliance commands and keeps running on the board if the phone is closed.
- The owner opens and closes the demo door from Controls. The door log records who opened or closed it.

## 6. Course checks that are already in the repo

```text
flutter test
python firmware/pico_w/test_logic.py
```

Those commands do not substitute for a board. They check the parser, role gates, fusion math, and automation decisions.
