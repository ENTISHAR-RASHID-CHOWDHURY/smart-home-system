import 'package:flutter_test/flutter_test.dart';
import 'package:smartsense_home/core/utils/formatters.dart';
import 'package:smartsense_home/core/utils/permissions.dart';
import 'package:smartsense_home/models/telemetry.dart';

void main() {
  test('parser keeps the controller fused value instead of averaging sensors', () {
    final telemetry = DeviceTelemetry.fromMap({
      'receivedAt': '2026-12-03T10:30:00Z',
      'sensors': {
        'ds18b20': {'temperature': 10, 'unit': 'C', 'status': 'online'},
        'tmp36': {'temperature': 20, 'unit': 'C', 'status': 'online'},
        'dht11': {'temperature': 30, 'humidity': 40, 'status': 'online'},
      },
      'fusion': {
        'temperature': {
          'arithmetic_mean': 20,
          'weighted_mean': 17.5,
          'fused': 17.5,
          'unit': 'C',
          'weights': {'ds18b20': 0.5, 'tmp36': 0.25, 'dht11': 0.25},
          'inputs_used': ['ds18b20', 'tmp36', 'dht11'],
        },
      },
    });

    expect(telemetry.temperatureFusion.fused, 17.5);
    expect(telemetry.temperatureFusion.arithmeticMean, 20);
    expect(telemetry.ds18b20.celsius, 10);
    expect(telemetry.temperatureFusion.fused, isNot(20));
  });

  test('offline and uncalibrated sensors do not keep a measurement', () {
    final telemetry = DeviceTelemetry.fromMap({
      'sensors': {
        'tmp36': {'temperature': 25, 'status': 'error', 'raw_adc': 100},
        'ldr': {'illuminance': 300, 'raw_adc': 2000, 'status': 'uncalibrated'},
        'mq2': {'raw_adc': 18000, 'concentration_ppm': null, 'alert': true, 'status': 'online'},
        'pir': {'status': 'not_installed'},
      },
    });

    expect(telemetry.tmp36.celsius, isNull);
    expect(telemetry.tmp36.rawAdc, 100);
    expect(telemetry.ldr.lux, isNull);
    expect(telemetry.ldr.status.name, 'uncalibrated');
    expect(telemetry.mq2.concentrationPpm, isNull);
    expect(telemetry.mq2.rawAdc, 18000);
    expect(telemetry.mq2.alert, isTrue);
    expect(telemetry.pir.status.name, 'notInstalled');
    expect(telemetry.pir.motion, isNull);
  });

  test('DHT11 temperature stays available when humidity is missing', () {
    final telemetry = DeviceTelemetry.fromMap({
      'sensors': {
        'dht11': {'temperature': 25.2, 'status': 'online'},
      },
    });
    expect(telemetry.dht11.celsius, 25.2);
    expect(telemetry.dht11.temperatureStatus.name, 'online');
    expect(telemetry.dht11.humidity, isNull);
  });

  test('online PIR keeps the reported motion flag', () {
    final telemetry = DeviceTelemetry.fromMap({
      'sensors': {
        'pir': {'status': 'online', 'motion': true},
      },
    });
    expect(telemetry.pir.status.name, 'online');
    expect(telemetry.pir.motion, isTrue);
  });

  test('freshness uses the server receive time', () {
    final now = DateTime.utc(2026, 12, 3, 12);
    final telemetry = DeviceTelemetry.fromMap({
      'receivedAt': now.subtract(const Duration(seconds: 20)).toIso8601String(),
    });
    final stale = DeviceTelemetry.fromMap({
      'receivedAt': now.subtract(const Duration(minutes: 2)).toIso8601String(),
    });

    expect(telemetry.isFresh(now), isTrue);
    expect(stale.isFresh(now), isFalse);
    final ahead = DeviceTelemetry.fromMap({
      'receivedAt': now.add(const Duration(seconds: 20)).toIso8601String(),
    });
    final farAhead = DeviceTelemetry.fromMap({
      'receivedAt': now.add(const Duration(minutes: 5)).toIso8601String(),
    });
    expect(ahead.isFresh(now), isTrue);
    expect(farAhead.isFresh(now), isFalse);
    expect(
      TelemetrySnapshot(telemetry: telemetry, confirmedByServer: false).deviceOnline(now),
      isFalse,
    );
  });

  test('door report keeps the lock state and drops a missing keypad', () {
    final telemetry = DeviceTelemetry.fromMap({
      'door': {
        'keypad': 'online',
        'lock': 'locked',
        'pin_set': true,
        'pin_version': 2,
        'last_result': 'denied',
      },
    });
    expect(telemetry.door.lockLabel, 'Locked');
    expect(telemetry.door.pinVersion, 2);
    expect(DeviceTelemetry.fromMap({}).door.keypad, 'unknown');
    final odd = DeviceTelemetry.fromMap({
      'deviceId': 12,
      'firmware': true,
      'door': {'keypad': 'online', 'lock': 'unlocked', 'pin_version': 3},
    });
    expect(odd.deviceId, isNull);
    expect(odd.firmware, isNull);
    expect(odd.door.lockLabel, 'Unlocked');
  });

  test('guest cannot control appliances and admin cannot change roles', () {
    expect(HomeRole.guest.canControlAppliances, isFalse);
    expect(HomeRole.member.canControlAppliances, isTrue);
    expect(HomeRole.admin.canConfigureAutomation, isTrue);
    expect(HomeRole.member.canConfigureAutomation, isFalse);
    expect(HomeRole.admin.canChangeRoles, isFalse);
    expect(HomeRole.owner.canInvite, isTrue);
    expect(HomeRole.owner.canSetDoorCode, isTrue);
    expect(HomeRole.admin.canSetDoorCode, isFalse);
    expect(HomeRole.guest.canOpenDoor, isFalse);
    expect(HomeRole.member.canOpenDoor, isFalse);
    expect(HomeRole.owner.canOpenDoor, isTrue);
    expect(HomeRole.admin.canRevoke(HomeRole.guest), isTrue);
    expect(HomeRole.admin.canRevoke(HomeRole.member), isFalse);
    expect(HomeRole.owner.canRevoke(HomeRole.owner), isFalse);
  });

  test('invitation parser accepts only the invitation URI', () {
    expect(
      invitationTokenFromPayload('smartsense://invite?t=abcdefghijklmnopqrstuvwxyz012345'),
      'abcdefghijklmnopqrstuvwxyz012345',
    );
    expect(invitationTokenFromPayload('https://example.com'), isNull);
    expect(invitationTokenFromPayload('smartsense://invite?t=short'), isNull);
  });
}
