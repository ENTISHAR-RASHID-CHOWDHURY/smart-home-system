import 'telemetry.dart';

class TemperatureRule {
  const TemperatureRule({
    required this.enabled,
    required this.onAboveC,
    required this.offBelowC,
    required this.minSwitchSeconds,
    required this.minSpeed,
    required this.maxSpeed,
    required this.speedSpanC,
  });

  final bool enabled;
  final double onAboveC;
  final double offBelowC;
  final int minSwitchSeconds;
  final int minSpeed;
  final int maxSpeed;
  final double speedSpanC;

  static const defaults = TemperatureRule(
    enabled: true,
    onAboveC: 28,
    offBelowC: 26,
    minSwitchSeconds: 30,
    minSpeed: 40,
    maxSpeed: 100,
    speedSpanC: 4,
  );

  Map<String, dynamic> toMap() {
    return {
      'enabled': enabled,
      'onAboveC': onAboveC,
      'offBelowC': offBelowC,
      'minSwitchSeconds': minSwitchSeconds,
      'minSpeed': minSpeed,
      'maxSpeed': maxSpeed,
      'speedSpanC': speedSpanC,
    };
  }

  factory TemperatureRule.fromMap(Object? value) {
    final map = mapOf(value);
    return TemperatureRule(
      enabled: map['enabled'] == true,
      onAboveC: finiteDouble(map['onAboveC']) ?? defaults.onAboveC,
      offBelowC: finiteDouble(map['offBelowC']) ?? defaults.offBelowC,
      minSwitchSeconds: finiteInt(map['minSwitchSeconds']) ?? defaults.minSwitchSeconds,
      minSpeed: finiteInt(map['minSpeed'], min: 0, max: 100) ?? defaults.minSpeed,
      maxSpeed: finiteInt(map['maxSpeed'], min: 0, max: 100) ?? defaults.maxSpeed,
      speedSpanC: finiteDouble(map['speedSpanC']) ?? defaults.speedSpanC,
    );
  }

  TemperatureRule copyWith({
    bool? enabled,
    double? onAboveC,
    double? offBelowC,
    int? minSwitchSeconds,
    int? minSpeed,
    int? maxSpeed,
    double? speedSpanC,
  }) {
    return TemperatureRule(
      enabled: enabled ?? this.enabled,
      onAboveC: onAboveC ?? this.onAboveC,
      offBelowC: offBelowC ?? this.offBelowC,
      minSwitchSeconds: minSwitchSeconds ?? this.minSwitchSeconds,
      minSpeed: minSpeed ?? this.minSpeed,
      maxSpeed: maxSpeed ?? this.maxSpeed,
      speedSpanC: speedSpanC ?? this.speedSpanC,
    );
  }
}

class LightRule {
  const LightRule({
    required this.enabled,
    required this.targetLux,
    required this.minBrightness,
    required this.maxBrightness,
  });

  final bool enabled;
  final double targetLux;
  final int minBrightness;
  final int maxBrightness;

  static const defaults = LightRule(
    enabled: true,
    targetLux: 50,
    minBrightness: 0,
    maxBrightness: 80,
  );

  Map<String, dynamic> toMap() {
    return {
      'enabled': enabled,
      'targetLux': targetLux,
      'minBrightness': minBrightness,
      'maxBrightness': maxBrightness,
    };
  }

  factory LightRule.fromMap(Object? value) {
    final map = mapOf(value);
    return LightRule(
      enabled: map['enabled'] == true,
      targetLux: finiteDouble(map['targetLux']) ?? defaults.targetLux,
      minBrightness: finiteInt(map['minBrightness'], min: 0, max: 100) ?? defaults.minBrightness,
      maxBrightness: finiteInt(map['maxBrightness'], min: 0, max: 100) ?? defaults.maxBrightness,
    );
  }

  LightRule copyWith({
    bool? enabled,
    double? targetLux,
    int? minBrightness,
    int? maxBrightness,
  }) {
    return LightRule(
      enabled: enabled ?? this.enabled,
      targetLux: targetLux ?? this.targetLux,
      minBrightness: minBrightness ?? this.minBrightness,
      maxBrightness: maxBrightness ?? this.maxBrightness,
    );
  }
}

class MotionRule {
  const MotionRule({
    required this.enabled,
    required this.onBrightness,
    required this.inactivitySeconds,
  });

  final bool enabled;
  final int onBrightness;
  final int inactivitySeconds;

  static const defaults = MotionRule(
    enabled: true,
    onBrightness: 70,
    inactivitySeconds: 60,
  );

  Map<String, dynamic> toMap() {
    return {
      'enabled': enabled,
      'onBrightness': onBrightness,
      'inactivitySeconds': inactivitySeconds,
    };
  }

  factory MotionRule.fromMap(Object? value) {
    final map = mapOf(value);
    return MotionRule(
      enabled: map['enabled'] == true,
      onBrightness: finiteInt(map['onBrightness'], min: 0, max: 100) ?? defaults.onBrightness,
      inactivitySeconds: finiteInt(map['inactivitySeconds']) ?? defaults.inactivitySeconds,
    );
  }

  MotionRule copyWith({
    bool? enabled,
    int? onBrightness,
    int? inactivitySeconds,
  }) {
    return MotionRule(
      enabled: enabled ?? this.enabled,
      onBrightness: onBrightness ?? this.onBrightness,
      inactivitySeconds: inactivitySeconds ?? this.inactivitySeconds,
    );
  }
}

class AutomationConfig {
  const AutomationConfig({
    required this.version,
    required this.mode,
    required this.temperature,
    required this.light,
    required this.motion,
    required this.saved,
  });

  final int version;
  final String mode;
  final TemperatureRule temperature;
  final LightRule light;
  final MotionRule motion;
  final bool saved;

  bool get isAutomatic => mode == 'automatic';

  static const unsaved = AutomationConfig(
    version: 0,
    mode: 'manual',
    temperature: TemperatureRule.defaults,
    light: LightRule.defaults,
    motion: MotionRule.defaults,
    saved: false,
  );

  Map<String, dynamic> toMap() {
    return {
      'mode': mode,
      'temperature': temperature.toMap(),
      'light': light.toMap(),
      'motion': motion.toMap(),
    };
  }

  factory AutomationConfig.fromMap(Map<String, dynamic> map) {
    final mode = map['mode'] == 'automatic' ? 'automatic' : 'manual';
    return AutomationConfig(
      version: finiteInt(map['version']) ?? 0,
      mode: mode,
      temperature: TemperatureRule.fromMap(map['temperature']),
      light: LightRule.fromMap(map['light']),
      motion: MotionRule.fromMap(map['motion']),
      saved: true,
    );
  }

  AutomationConfig copyWith({
    String? mode,
    TemperatureRule? temperature,
    LightRule? light,
    MotionRule? motion,
  }) {
    return AutomationConfig(
      version: version,
      mode: mode ?? this.mode,
      temperature: temperature ?? this.temperature,
      light: light ?? this.light,
      motion: motion ?? this.motion,
      saved: saved,
    );
  }
}
