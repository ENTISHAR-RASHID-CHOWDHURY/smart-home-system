import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../models/history_sample.dart';
import '../../providers/app_providers.dart';
import '../../widgets/common.dart';
import '../../widgets/history_chart.dart';

class AnalyticsScreen extends ConsumerWidget {
  const AnalyticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = ref.watch(historyRangeProvider);
    final history = ref.watch(historyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Analytics')),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(historyProvider),
        child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final item in HistoryRange.values)
                ChoiceChip(
                  label: Text(item.label),
                  selected: item == range,
                  onSelected: (_) => ref.read(historyRangeProvider.notifier).select(item),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            range.hourly
                ? 'Longer ranges use hourly averages of stored controller reports.'
                : 'This range uses stored sensor reports. Empty charts mean no reports were saved.',
            style: const TextStyle(color: AppColors.textMuted),
          ),
          const SizedBox(height: 16),
          history.when(
            loading: () => const LoadingView(label: 'Loading history'),
            error: (error, _) => ErrorState(
              message: messageFromObject(error),
              onRetry: () => ref.invalidate(historyProvider),
            ),
            data: (samples) {
              if (samples.isEmpty) {
                return const EmptyState(
                  title: 'No history',
                  message: 'Reports appear here after the Pico W has been publishing measurements. Sample charts are not generated.',
                  icon: Icons.timeline,
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader('Temperature'),
                  AppCard(child: _chart(samples, '°C', range.hourly, [
                    _line('Fused', AppColors.textPrimary, samples, HistoryKeys.tempFused),
                    _line('DS18B20', AppColors.accent, samples, HistoryKeys.ds18b20),
                    _line('TMP36', const Color(0xFF7C5CFF), samples, HistoryKeys.tmp36),
                    _line('DHT11', AppColors.success, samples, HistoryKeys.dhtTemp),
                  ])),
                  const SizedBox(height: 16),
                  const SectionHeader('Temperature means'),
                  AppCard(child: _chart(samples, '°C', range.hourly, [
                    _line('Arithmetic mean', AppColors.warning, samples, HistoryKeys.tempMean),
                    _line('Weighted mean', AppColors.danger, samples, HistoryKeys.tempWeighted),
                    _line('Fused', AppColors.textPrimary, samples, HistoryKeys.tempFused),
                  ])),
                  const SizedBox(height: 16),
                  const SectionHeader('Humidity'),
                  AppCard(child: _chart(samples, '%', range.hourly, [
                    _line('Fused', AppColors.textPrimary, samples, HistoryKeys.humFused),
                    _line('DHT11', AppColors.accent, samples, HistoryKeys.dhtHum),
                    _line('SHT40', AppColors.success, samples, HistoryKeys.shtHum),
                  ])),
                  const SizedBox(height: 16),
                  const SectionHeader('Light'),
                  AppCard(child: _chart(samples, 'lux', range.hourly, [
                    _line('Fused', AppColors.textPrimary, samples, HistoryKeys.lightFused),
                    _line('BH1750', AppColors.accent, samples, HistoryKeys.bh1750),
                    _line('LDR', AppColors.warning, samples, HistoryKeys.ldr),
                  ])),
                  const SizedBox(height: 16),
                  const SectionHeader('Light means'),
                  AppCard(child: _chart(samples, 'lux', range.hourly, [
                    _line('Arithmetic mean', AppColors.warning, samples, HistoryKeys.lightMean),
                    _line('Weighted mean', AppColors.danger, samples, HistoryKeys.lightWeighted),
                    _line('Fused', AppColors.textPrimary, samples, HistoryKeys.lightFused),
                  ])),
                  const SizedBox(height: 16),
                  const SectionHeader('Gas', subtitle: 'MQ-2 raw ADC from stored reports.'),
                  AppCard(child: _chart(samples, '', range.hourly, [
                    _line('MQ-2', AppColors.danger, samples, HistoryKeys.mq2Raw),
                  ])),
                  const SizedBox(height: 16),
                  const SectionHeader('Motion', subtitle: '1 means movement, 0 means no movement.'),
                  AppCard(child: _chart(samples, '', range.hourly, [
                    _line('PIR', AppColors.accent, samples, HistoryKeys.pirMotion),
                  ])),
                  const SizedBox(height: 16),
                  const SectionHeader('Appliances'),
                  AppCard(child: _chart(samples, '%', range.hourly, [
                    _line('Fan speed', AppColors.accent, samples, HistoryKeys.fanSpeed),
                    _line('LED brightness', AppColors.warning, samples, HistoryKeys.ledBrightness),
                    _line('Fan on', AppColors.success, samples, HistoryKeys.fanDuty),
                    _line('LED on', AppColors.accentSoft, samples, HistoryKeys.ledDuty),
                  ])),
                ],
              );
            },
          ),
        ],
        ),
      ),
    );
  }

  Widget _chart(List<HistorySample> samples, String unit, bool hourly, List<ChartSeries> series) {
    return HistoryChart(
      series: series,
      unit: unit,
      hourly: hourly,
      emptyMessage: 'No stored values for this chart in the selected period.',
    );
  }

  ChartSeries _line(String label, Color color, List<HistorySample> samples, String key) {
    return ChartSeries(
      label: label,
      color: color,
      points: [
        for (final sample in samples)
          if (sample[key] != null) ChartPoint(sample.time, sample[key]!),
      ],
    );
  }
}
