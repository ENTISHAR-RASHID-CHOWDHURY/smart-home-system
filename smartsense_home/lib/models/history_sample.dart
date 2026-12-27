class HistorySample {
  const HistorySample({
    required this.time,
    required this.values,
    required this.hourlyAverage,
    this.sampleCount,
  });

  final DateTime time;
  final Map<String, double> values;
  final bool hourlyAverage;
  final int? sampleCount;

  double? operator [](String key) => values[key];
}

class HistoryKeys {
  const HistoryKeys._();

  static const tempFused = 'tempFused';
  static const tempMean = 'tempMean';
  static const tempWeighted = 'tempWeighted';
  static const ds18b20 = 'ds18b20';
  static const lm35 = 'lm35';
  static const tmp36 = 'tmp36';
  static const dhtTemp = 'dhtTemp';
  static const dhtHum = 'dhtHum';
  static const shtHum = 'shtHum';
  static const humFused = 'humFused';
  static const bh1750 = 'bh1750';
  static const ldr = 'ldr';
  static const lightFused = 'lightFused';
  static const lightMean = 'lightMean';
  static const lightWeighted = 'lightWeighted';
  static const fanSpeed = 'fanSpeed';
  static const ledBrightness = 'ledBrightness';
  static const fanDuty = 'fanDuty';
  static const ledDuty = 'ledDuty';
  static const pirMotion = 'pirMotion';
  static const mq2Raw = 'mq2Raw';
}

enum HistoryRange {
  hour('Last hour', Duration(hours: 1), false),
  day('Last 24 hours', Duration(hours: 24), false),
  week('Last 7 days', Duration(days: 7), true),
  month('Last 30 days', Duration(days: 30), true);

  const HistoryRange(this.label, this.duration, this.hourly);
  final String label;
  final Duration duration;
  final bool hourly;
}
