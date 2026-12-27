import '../core/constants/app_constants.dart';
import 'sensor_status.dart';

double? finiteDouble(Object? value) {
  if (value is num) {
    final number = value.toDouble();
    if (number.isFinite) return number;
  }
  return null;
}

int? finiteInt(Object? value, {int? min, int? max}) {
  if (value is! num || !value.isFinite) return null;
  final number = value.round();
  if (min != null && number < min) return null;
  if (max != null && number > max) return null;
  return number;
}

DateTime? dateTimeFrom(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  try {
    final dynamic dynamicValue = value;
    final Object? converted = dynamicValue.toDate();
    if (converted is DateTime) return converted;
  } catch (_) {
    return null;
  }
  return null;
}

Map<String, dynamic> mapOf(Object? value) {
  if (value is Map) {
    return value.map((key, entry) => MapEntry(key.toString(), entry));
  }
  return const <String, dynamic>{};
}

String? textOf(Object? value) => value is String ? value : null;

class TemperatureReading {
  const TemperatureReading({
    required this.celsius,
    required this.status,
    this.rawAdc,
  });

  final double? celsius;
  final SensorStatus status;
  final int? rawAdc;

  SensorStatus get effective => effectiveStatus(status, celsius != null);

  factory TemperatureReading.fromMap(Object? value) {
    final map = mapOf(value);
    final celsius = finiteDouble(map['temperature']);
    final status = parseSensorStatus(map['status']);
    return TemperatureReading(
      celsius: status == SensorStatus.online ? celsius : null,
      status: effectiveStatus(status, celsius != null),
      rawAdc: finiteInt(map['raw_adc'], min: 0, max: 65535),
    );
  }

  static const unavailable = TemperatureReading(celsius: null, status: SensorStatus.unknown);
}

class ClimateReading {
  const ClimateReading({
    required this.celsius,
    required this.humidity,
    required this.status,
  });

  final double? celsius;
  final double? humidity;
  final SensorStatus status;

  SensorStatus get temperatureStatus => effectiveStatus(status, celsius != null);
  SensorStatus get humidityStatus => effectiveStatus(status, humidity != null);

  factory ClimateReading.fromMap(Object? value, {required bool requireBoth}) {
    final map = mapOf(value);
    final celsius = finiteDouble(map['temperature']);
    final humidity = finiteDouble(map['humidity']);
    final status = parseSensorStatus(map['status']);
    final online = status == SensorStatus.online;
    final valid = requireBoth
        ? celsius != null || humidity != null
        : humidity != null || celsius != null;
    return ClimateReading(
      celsius: online ? celsius : null,
      humidity: online ? humidity : null,
      status: effectiveStatus(status, valid),
    );
  }

  static const unavailable = ClimateReading(celsius: null, humidity: null, status: SensorStatus.unknown);
}

class LightReading {
  const LightReading({
    required this.lux,
    required this.status,
    this.rawAdc,
  });

  final double? lux;
  final SensorStatus status;
  final int? rawAdc;

  SensorStatus get effective => effectiveStatus(status, lux != null || status == SensorStatus.uncalibrated);

  factory LightReading.fromMap(Object? value) {
    final map = mapOf(value);
    final status = parseSensorStatus(map['status']);
    final lux = finiteDouble(map['illuminance']);
    return LightReading(
      lux: status == SensorStatus.online ? lux : null,
      status: status == SensorStatus.uncalibrated ? status : effectiveStatus(status, lux != null),
      rawAdc: finiteInt(map['raw_adc'], min: 0, max: 65535),
    );
  }

  static const unavailable = LightReading(lux: null, status: SensorStatus.unknown);
}

class PirReading {
  const PirReading({required this.motion, required this.status});

  final bool? motion;
  final SensorStatus status;

  factory PirReading.fromMap(Object? value) {
    final map = mapOf(value);
    final status = parseSensorStatus(map['status']);
    final motion = map['motion'] is bool ? map['motion'] as bool : null;
    return PirReading(
      motion: status == SensorStatus.online ? motion : null,
      status: effectiveStatus(status, motion != null),
    );
  }

  static const unavailable = PirReading(motion: null, status: SensorStatus.unknown);
}

class Mq2Reading {
  const Mq2Reading({
    required this.rawAdc,
    required this.alert,
    required this.concentrationPpm,
    required this.status,
  });

  final int? rawAdc;
  final bool? alert;
  final double? concentrationPpm;
  final SensorStatus status;

  bool get hasRaw => rawAdc != null;

  factory Mq2Reading.fromMap(Object? value) {
    final map = mapOf(value);
    final status = parseSensorStatus(map['status']);
    final online = status == SensorStatus.online;
    final rawAdc = finiteInt(map['raw_adc'], min: 0, max: 65535);
    final alert = map['alert'] is bool ? map['alert'] as bool : null;
    final ppm = finiteDouble(map['concentration_ppm']);
    return Mq2Reading(
      rawAdc: online ? rawAdc : null,
      alert: online ? alert : null,
      concentrationPpm: online ? ppm : null,
      status: effectiveStatus(status, rawAdc != null || ppm != null || alert != null),
    );
  }

  static const unavailable = Mq2Reading(
    rawAdc: null,
    alert: null,
    concentrationPpm: null,
    status: SensorStatus.unknown,
  );
}

class FusionChannel {
  const FusionChannel({
    required this.arithmeticMean,
    required this.weightedMean,
    required this.fused,
    required this.unit,
    required this.weights,
    required this.inputsUsed,
  });

  final double? arithmeticMean;
  final double? weightedMean;
  final double? fused;
  final String unit;
  final Map<String, double> weights;
  final List<String> inputsUsed;

  bool get hasResult => fused != null;

  factory FusionChannel.fromMap(Object? value, {required String unit}) {
    final map = mapOf(value);
    final weights = <String, double>{};
    final rawWeights = mapOf(map['weights']);
    for (final entry in rawWeights.entries) {
      final weight = finiteDouble(entry.value);
      if (weight != null) weights[entry.key] = weight;
    }
    final inputs = map['inputs_used'];
    return FusionChannel(
      arithmeticMean: finiteDouble(map['arithmetic_mean']),
      weightedMean: finiteDouble(map['weighted_mean']),
      fused: finiteDouble(map['fused']),
      unit: map['unit'] is String ? map['unit'] as String : unit,
      weights: weights,
      inputsUsed: inputs is List ? inputs.whereType<String>().toList() : const <String>[],
    );
  }

  static FusionChannel empty(String unit) {
    return FusionChannel(
      arithmeticMean: null,
      weightedMean: null,
      fused: null,
      unit: unit,
      weights: const {},
      inputsUsed: const [],
    );
  }
}

class SwitchState {
  const SwitchState({required this.state, this.level});

  final String? state;
  final int? level;

  bool? get isOn {
    if (state == 'on') return true;
    if (state == 'off') return false;
    return null;
  }

  String get label {
    if (state == 'on') return 'On';
    if (state == 'off') return 'Off';
    return 'Unknown';
  }

  factory SwitchState.fromMap(Object? value, String levelKey) {
    final map = mapOf(value);
    final state = map['state'] == 'on' || map['state'] == 'off' ? map['state'] as String : null;
    return SwitchState(state: state, level: finiteInt(map[levelKey], min: 0, max: 100));
  }

  static const unknown = SwitchState(state: null);
}

class RuleReport {
  const RuleReport({required this.enabled, required this.active, required this.status});

  final bool? enabled;
  final bool? active;
  final String status;

  factory RuleReport.fromMap(Object? value) {
    final map = mapOf(value);
    return RuleReport(
      enabled: map['enabled'] is bool ? map['enabled'] as bool : null,
      active: map['active'] is bool ? map['active'] as bool : null,
      status: map['status'] is String ? map['status'] as String : 'unknown',
    );
  }

  static const unknown = RuleReport(enabled: null, active: null, status: 'unknown');
}

class AutomationReport {
  const AutomationReport({
    required this.mode,
    required this.configVersion,
    required this.temperature,
    required this.light,
    required this.motion,
  });

  final String? mode;
  final int? configVersion;
  final RuleReport temperature;
  final RuleReport light;
  final RuleReport motion;

  String get modeLabel {
    if (mode == 'automatic') return 'Automatic';
    if (mode == 'manual') return 'Manual';
    return 'Unknown';
  }

  factory AutomationReport.fromMap(Object? value) {
    final map = mapOf(value);
    final rules = mapOf(map['rules']);
    final mode = map['mode'] == 'automatic' || map['mode'] == 'manual' ? map['mode'] as String : null;
    return AutomationReport(
      mode: mode,
      configVersion: finiteInt(map['config_version']),
      temperature: RuleReport.fromMap(rules['temperature']),
      light: RuleReport.fromMap(rules['light']),
      motion: RuleReport.fromMap(rules['motion']),
    );
  }

  static const unknown = AutomationReport(
    mode: null,
    configVersion: null,
    temperature: RuleReport.unknown,
    light: RuleReport.unknown,
    motion: RuleReport.unknown,
  );
}

class DoorReport {
  const DoorReport({
    required this.keypad,
    required this.lock,
    required this.pinSet,
    required this.pinVersion,
    required this.lastResult,
    required this.servo,
    required this.openedBy,
  });

  final String keypad;
  final String? lock;
  final bool? pinSet;
  final int? pinVersion;
  final String? lastResult;
  final String? servo;
  final String? openedBy;

  String get servoLabel {
    if (servo == 'open') return 'Open';
    if (servo == 'closed') return 'Closed';
    return 'Unknown';
  }

  String get lockLabel {
    if (keypad == 'not_installed') return 'Keypad not installed';
    if (lock == 'unlocked') return 'Unlocked';
    if (lock == 'locked') return 'Locked';
    return 'Unknown';
  }

  factory DoorReport.fromMap(Object? value) {
    final map = mapOf(value);
    return DoorReport(
      keypad: map['keypad'] is String ? map['keypad'] as String : 'unknown',
      lock: map['lock'] is String ? map['lock'] as String : null,
      pinSet: map['pin_set'] is bool ? map['pin_set'] as bool : null,
      pinVersion: finiteInt(map['pin_version']),
      lastResult: map['last_result'] is String ? map['last_result'] as String : null,
      servo: map['servo'] is String ? map['servo'] as String : null,
      openedBy: map['opened_by'] is String ? map['opened_by'] as String : null,
    );
  }

  static const unknown = DoorReport(
    keypad: 'unknown',
    lock: null,
    pinSet: null,
    pinVersion: null,
    lastResult: null,
    servo: null,
    openedBy: null,
  );
}

class DeviceTelemetry {
  const DeviceTelemetry({
    required this.deviceId,
    required this.deviceTimestamp,
    required this.receivedAt,
    required this.firmware,
    required this.wifiConnected,
    required this.rssi,
    required this.ds18b20,
    required this.tmp36,
    required this.dht11,
    required this.bh1750,
    required this.ldr,
    required this.sht40,
    required this.pir,
    required this.mq2,
    required this.temperatureFusion,
    required this.lightFusion,
    required this.humidityFusion,
    required this.fan,
    required this.led,
    required this.buzzer,
    required this.automation,
    required this.door,
  });

  final String? deviceId;
  final DateTime? deviceTimestamp;
  final DateTime? receivedAt;
  final String? firmware;
  final bool? wifiConnected;
  final int? rssi;
  final TemperatureReading ds18b20;
  final TemperatureReading tmp36;
  final ClimateReading dht11;
  final LightReading bh1750;
  final LightReading ldr;
  final ClimateReading sht40;
  final PirReading pir;
  final Mq2Reading mq2;
  final FusionChannel temperatureFusion;
  final FusionChannel lightFusion;
  final FusionChannel humidityFusion;
  final SwitchState fan;
  final SwitchState led;
  final SwitchState buzzer;
  final AutomationReport automation;
  final DoorReport door;

  bool isFresh(DateTime now, {Duration threshold = AppConstants.telemetryStaleAfter}) {
    final stamp = receivedAt;
    if (stamp == null) return false;
    final age = now.difference(stamp);
    // A phone clock a little behind the server must not mark a new report offline.
    if (age.isNegative) return age >= const Duration(minutes: -2);
    return age <= threshold;
  }

  factory DeviceTelemetry.fromMap(Map<String, dynamic> map) {
    final sensors = mapOf(map['sensors']);
    final fusion = mapOf(map['fusion']);
    final appliances = mapOf(map['appliances']);
    final wifi = mapOf(map['wifi']);
    return DeviceTelemetry(
      deviceId: textOf(map['deviceId']) ?? textOf(map['device_id']),
      deviceTimestamp: dateTimeFrom(map['deviceTimestamp'] ?? map['timestamp']),
      receivedAt: dateTimeFrom(map['receivedAt']),
      firmware: textOf(map['firmware']),
      wifiConnected: wifi['connected'] is bool ? wifi['connected'] as bool : null,
      rssi: finiteInt(wifi['rssi'], min: -120, max: 0),
      ds18b20: TemperatureReading.fromMap(sensors['ds18b20']),
      tmp36: TemperatureReading.fromMap(sensors['tmp36'] ?? sensors['lm35']),
      dht11: ClimateReading.fromMap(sensors['dht11'], requireBoth: true),
      bh1750: LightReading.fromMap(sensors['bh1750']),
      ldr: LightReading.fromMap(sensors['ldr']),
      sht40: ClimateReading.fromMap(sensors['sht40'] ?? sensors['sht31'], requireBoth: false),
      pir: PirReading.fromMap(sensors['pir']),
      mq2: Mq2Reading.fromMap(sensors['mq2']),
      temperatureFusion: FusionChannel.fromMap(fusion['temperature'], unit: 'C'),
      lightFusion: FusionChannel.fromMap(fusion['light'], unit: 'lux'),
      humidityFusion: FusionChannel.fromMap(fusion['humidity'], unit: '%'),
      fan: SwitchState.fromMap(appliances['fan'], 'speed'),
      led: SwitchState.fromMap(appliances['led'], 'brightness'),
      buzzer: SwitchState.fromMap(appliances['buzzer'], 'unused'),
      automation: AutomationReport.fromMap(map['automation']),
      door: DoorReport.fromMap(map['door']),
    );
  }
}

class TelemetrySnapshot {
  const TelemetrySnapshot({
    required this.telemetry,
    required this.confirmedByServer,
    this.backendError,
  });

  final DeviceTelemetry? telemetry;
  final bool confirmedByServer;
  final String? backendError;

  bool deviceOnline(DateTime now) {
    final report = telemetry;
    return confirmedByServer && report != null && report.isFresh(now);
  }
}
