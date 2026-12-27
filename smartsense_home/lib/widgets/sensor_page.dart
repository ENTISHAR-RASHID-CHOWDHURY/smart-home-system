import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../core/theme/app_colors.dart';
import '../models/history_sample.dart';
import '../models/sensor_status.dart';
import '../models/telemetry.dart';
import '../providers/app_providers.dart';
import 'common.dart';
import 'history_chart.dart';

class SensorPage extends ConsumerWidget {
  const SensorPage({required this.child, super.key});

  final Widget Function(DeviceTelemetry report, bool live) child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(liveTelemetryProvider);
    ref.watch(clockProvider);
    return live.when(
      loading: () => const LoadingView(label: 'Waiting for sensor data'),
      error: (error, _) => ErrorState(message: messageFromObject(error), onRetry: () => ref.invalidate(liveTelemetryProvider)),
      data: (snapshot) {
        final report = snapshot.telemetry;
        if (report == null) {
          return const EmptyState(
            title: 'No sensor report',
            message: 'Individual readings appear here after the Pico W publishes them.',
            icon: Icons.sensors_off,
          );
        }
        final online = snapshot.deviceOnline(DateTime.now());
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!online)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: InfoBanner(message: 'Showing the last controller report. The Pico W is not confirmed online.'),
              ),
            child(report, online),
          ],
        );
      },
    );
  }
}

Widget sensorTile(String name, String value, SensorStatus status, String detail) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(detail, style: const TextStyle(color: AppColors.textMuted)),
              ],
            ),
          ),
          StatusPill(sensorStatusLabel(status), tone: toneForSensor(status)),
        ],
      ),
    ),
  );
}

SensorStatus fusionTone(FusionChannel channel) {
  return channel.hasResult ? SensorStatus.online : SensorStatus.unknown;
}

String rawAdcLabel(int? raw) => raw == null ? 'No raw ADC in this report' : 'Raw ADC $raw';

ChartSeries historySeries(String label, Color color, List<HistorySample> samples, String key) {
  return ChartSeries(
    label: label,
    color: color,
    points: [
      for (final sample in samples)
        if (sample[key] != null) ChartPoint(sample.time, sample[key]!),
    ],
  );
}
