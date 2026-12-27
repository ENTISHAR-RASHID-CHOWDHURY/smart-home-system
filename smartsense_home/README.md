# SmartSense Home

Android application for CSE 331. It monitors a Raspberry Pi Pico W, shows the sensor-fusion results calculated on that controller, sends authorized appliance commands, stores history in Cloud Firestore, and grants access with expiring QR invitations.

The app does not contain a demo mode, simulated sensors, or stand-in accounts. Until Firebase is configured and the Pico W is reporting, each screen shows a loading, empty, offline, or error state.

## Repository layout

```text
lib/                  Flutter application
firebase/             Firestore rules, indexes, and Cloud Functions
firmware/pico_w/      MicroPython controller
docs/                 Architecture, database, backend, and hardware notes
test/                 Parser, permission, and freshness tests
```

## Run the app

Install Flutter 3.50 or newer and the Android SDK. From this folder:

```text
flutter pub get
flutterfire configure
flutter run
```

`flutterfire configure` replaces `lib/firebase_options.dart`. You can instead pass:

```text
flutter run --dart-define=FIREBASE_API_KEY=... --dart-define=FIREBASE_APP_ID=... --dart-define=FIREBASE_MESSAGING_SENDER_ID=... --dart-define=FIREBASE_PROJECT_ID=...
```

Place `google-services.json` in `android/app` before a release build. Enable Email/Password authentication, Cloud Firestore, Cloud Messaging, and Cloud Functions in the Firebase project. Functions deployment uses the Blaze plan.

```text
copy .firebaserc.example .firebaserc
cd firebase/functions
npm install
cd ../..
firebase deploy --only firestore:rules,firestore:indexes,functions
```

After the first sign-in, create a home. The provisioning screen shows the device id, sync URL, and device key once. Copy them into `firmware/pico_w/config.py`.

## Tests that do not need hardware

```text
flutter test
python firmware/pico_w/test_logic.py
node --check firebase/functions/index.js
```

The Flutter tests check that the phone keeps the fused number sent by the controller. The Python checks cover fusion and local automation decisions.

Read `docs/SETUP.md` for the full sequence and `docs/HARDWARE_COMMUNICATION.md` for the JSON contract.
