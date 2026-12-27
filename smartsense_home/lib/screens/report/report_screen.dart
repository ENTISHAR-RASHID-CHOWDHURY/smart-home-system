import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../models/sensor_status.dart';
import '../../models/telemetry.dart';
import '../../widgets/common.dart';
import '../../widgets/sensor_page.dart';

class ReportScreen extends ConsumerWidget {
  const ReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Report')),
      body: SensorPage(
        child: (report, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This report comes from the Raspberry Pi Pico W. Fusion values, weights, and gas readings are shown as the controller published them.',
              ),
              const SizedBox(height: 8),
              Text('Report time ${formatTimestamp(report.receivedAt)}', style: const TextStyle(color: AppColors.textMuted)),
              const SizedBox(height: 16),
              const SectionHeader('Fusion'),
              _fusionCard('Temperature', '°C', report.temperatureFusion, {
                'DS18B20': report.ds18b20.celsius,
                'TMP36': report.tmp36.celsius,
                'DHT11': report.dht11.celsius,
              }),
              const SizedBox(height: 12),
              _fusionCard('Light', 'lux', report.lightFusion, {
                'BH1750': report.bh1750.lux,
                'LDR': report.ldr.lux,
              }),
              const SizedBox(height: 12),
              _fusionCard('Humidity', '%', report.humidityFusion, {
                'DHT11': report.dht11.humidity,
                'SHT40': report.sht40.humidity,
              }),
              const SizedBox(height: 16),
              const SectionHeader('Gas'),
              sensorTile(
                'MQ-2 raw',
                report.mq2.rawAdc == null ? sensorStatusLabel(report.mq2.status) : '${report.mq2.rawAdc}',
                report.mq2.status,
                'Analog count, not a concentration',
              ),
              sensorTile(
                'MQ-2 alert',
                report.mq2.alert == null ? 'Not configured' : (report.mq2.alert! ? 'Alert' : 'Below threshold'),
                report.mq2.alert == null ? SensorStatus.unknown : report.mq2.status,
                'Threshold status from the controller',
              ),
              sensorTile(
                'MQ-2 ppm',
                report.mq2.concentrationPpm == null ? 'Unavailable' : formatNumber(report.mq2.concentrationPpm, digits: 1),
                report.mq2.concentrationPpm == null ? SensorStatus.uncalibrated : SensorStatus.online,
                'Shown only when the controller sends a calibrated estimate',
              ),
            ],
          );
        },
      ),
    );
  }
}

Widget _fusionCard(String title, String unit, FusionChannel channel, Map<String, double?> inputs) {
  return AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 8),
        for (final entry in inputs.entries)
          KeyValueRow(label: entry.key, value: entry.value == null ? 'Unavailable' : '${formatNumber(entry.value)} $unit'),
        KeyValueRow(label: 'Arithmetic mean', value: _fusionValue(channel.arithmeticMean, unit)),
        KeyValueRow(label: 'Weighted mean', value: _fusionValue(channel.weightedMean, unit)),
        KeyValueRow(label: 'Final fused value', value: _fusionValue(channel.fused, unit)),
        KeyValueRow(
          label: 'Weights',
          value: channel.weights.isEmpty
              ? 'None reported'
              : channel.weights.entries.map((entry) => '${entry.key} ${entry.value.toStringAsFixed(2)}').join(', '),
        ),
        KeyValueRow(
          label: 'Inputs used',
          value: channel.inputsUsed.isEmpty ? 'None' : channel.inputsUsed.join(', '),
        ),
        const SizedBox(height: 8),
        _bars(inputs, channel.fused),
      ],
    ),
  );
}

String _fusionValue(double? value, String unit) {
  if (value == null) return 'Unavailable';
  return '${formatNumber(value)} $unit';
}

Widget _bars(Map<String, double?> inputs, double? fused) {
  final rows = <MapEntry<String, double>>[
    for (final entry in inputs.entries)
      if (entry.value != null) MapEntry(entry.key, entry.value!),
    if (fused != null) MapEntry('Fused', fused),
  ];
  if (rows.isEmpty) return const Text('No values to compare.');
  final maxValue = rows.map((entry) => entry.value.abs()).reduce((a, b) => a > b ? a : b);
  final scale = maxValue == 0 ? 1.0 : maxValue;
  return Column(
    children: [
      for (final row in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              SizedBox(width: 72, child: Text(row.key, style: const TextStyle(fontSize: 12))),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    minHeight: 8,
                    value: (row.value.abs() / scale).clamp(0, 1).toDouble(),
                    backgroundColor: AppColors.elevated,
                    color: row.key == 'Fused' ? AppColors.textPrimary : AppColors.accent,
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
