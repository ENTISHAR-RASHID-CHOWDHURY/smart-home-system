import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../models/history_sample.dart';
import '../../models/sensor_status.dart';
import '../../providers/app_providers.dart';
import '../../widgets/common.dart';
import '../../widgets/history_chart.dart';
import '../../widgets/sensor_page.dart';

class SensorsScreen extends ConsumerWidget {
  const SensorsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Sensors'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Temperature'),
              Tab(text: 'Light'),
              Tab(text: 'Humidity'),
              Tab(text: 'Motion'),
              Tab(text: 'Gas'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _TemperatureTab(),
            _LightTab(),
            _HumidityTab(),
            _MotionTab(),
            _GasTab(),
          ],
        ),
      ),
    );
  }
}

class _TemperatureTab extends ConsumerWidget {
  const _TemperatureTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SensorPage(
      child: (report, live) {
        final history = ref.watch(dayHistoryProvider);
        return Column(
          children: [
            sensorTile('DS18B20', '${formatNumber(report.ds18b20.celsius)} °C', report.ds18b20.effective, 'Digital temperature'),
            sensorTile('TMP36', '${formatNumber(report.tmp36.celsius)} °C', report.tmp36.effective, rawAdcLabel(report.tmp36.rawAdc)),
            sensorTile('DHT11', '${formatNumber(report.dht11.celsius)} °C', report.dht11.temperatureStatus, 'Temperature channel'),
            sensorTile('Fused', '${formatNumber(report.temperatureFusion.fused)} °C', fusionTone(report.temperatureFusion), 'Reported by the Pico W'),
            const SizedBox(height: 16),
            const SectionHeader('Last 24 hours', subtitle: 'Stored reports. Gaps stay empty.'),
            history.when(
              loading: () => const LoadingView(label: 'Loading history'),
              error: (error, _) => ErrorState(message: messageFromObject(error)),
              data: (samples) => HistoryChart(
                unit: '°C',
                emptyMessage: 'No temperature history in the last 24 hours.',
                series: [
                  historySeries('DS18B20', AppColors.accent, samples, HistoryKeys.ds18b20),
                  historySeries('TMP36', const Color(0xFF7C5CFF), samples, HistoryKeys.tmp36),
                  historySeries('DHT11', AppColors.success, samples, HistoryKeys.dhtTemp),
                  historySeries('Fused', AppColors.textPrimary, samples, HistoryKeys.tempFused),
                ],
              ),
            ),
            if (!live) const SizedBox(height: 8),
            if (!live) const Text('The controller is not currently online.', style: TextStyle(color: AppColors.textMuted)),
          ],
        );
      },
    );
  }
}

class _LightTab extends ConsumerWidget {
  const _LightTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SensorPage(
      child: (report, _) {
        final history = ref.watch(dayHistoryProvider);
        return Column(
          children: [
            sensorTile('BH1750', '${formatNumber(report.bh1750.lux, digits: 0)} lux', report.bh1750.effective, 'Digital ambient light'),
            sensorTile(
              'LDR',
              report.ldr.status == SensorStatus.uncalibrated ? 'Not calibrated' : '${formatNumber(report.ldr.lux, digits: 0)} lux',
              report.ldr.effective,
              rawAdcLabel(report.ldr.rawAdc),
            ),
            sensorTile('Fused', '${formatNumber(report.lightFusion.fused, digits: 0)} lux', fusionTone(report.lightFusion), 'Reported by the Pico W'),
            const SizedBox(height: 16),
            const SectionHeader('Last 24 hours'),
            history.when(
              loading: () => const LoadingView(label: 'Loading history'),
              error: (error, _) => ErrorState(message: messageFromObject(error)),
              data: (samples) => HistoryChart(
                unit: 'lux',
                emptyMessage: 'No light history in the last 24 hours.',
                series: [
                  historySeries('BH1750', AppColors.accent, samples, HistoryKeys.bh1750),
                  historySeries('LDR', AppColors.warning, samples, HistoryKeys.ldr),
                  historySeries('Fused', AppColors.textPrimary, samples, HistoryKeys.lightFused),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HumidityTab extends ConsumerWidget {
  const _HumidityTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SensorPage(
      child: (report, _) {
        final history = ref.watch(dayHistoryProvider);
        return Column(
          children: [
            sensorTile('DHT11', '${formatNumber(report.dht11.humidity, digits: 0)} %', report.dht11.humidityStatus, 'Humidity channel'),
            sensorTile('SHT40', '${formatNumber(report.sht40.humidity, digits: 1)} %', report.sht40.humidityStatus, 'Reference humidity'),
            if (report.sht40.celsius != null)
              sensorTile('SHT40 temperature', '${formatNumber(report.sht40.celsius)} °C', report.sht40.temperatureStatus, 'Reference, not part of temperature fusion'),
            sensorTile('Fused', '${formatNumber(report.humidityFusion.fused, digits: 1)} %', fusionTone(report.humidityFusion), 'Reported by the Pico W'),
            const SizedBox(height: 16),
            const SectionHeader('Last 24 hours'),
            history.when(
              loading: () => const LoadingView(label: 'Loading history'),
              error: (error, _) => ErrorState(message: messageFromObject(error)),
              data: (samples) => HistoryChart(
                unit: '%',
                emptyMessage: 'No humidity history in the last 24 hours.',
                series: [
                  historySeries('DHT11', AppColors.accent, samples, HistoryKeys.dhtHum),
                  historySeries('SHT40', AppColors.success, samples, HistoryKeys.shtHum),
                  historySeries('Fused', AppColors.textPrimary, samples, HistoryKeys.humFused),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MotionTab extends ConsumerWidget {
  const _MotionTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SensorPage(
      child: (report, live) {
        final history = ref.watch(dayHistoryProvider);
        final motionLabel = report.pir.motion == null
            ? sensorStatusLabel(report.pir.status)
            : (report.pir.motion! ? 'Movement' : 'No movement');
        return Column(
          children: [
            sensorTile(
              'PIR',
              motionLabel,
              report.pir.status,
              'GP13 detects movement, not continuous presence',
            ),
            sensorTile(
              'Motion rule',
              report.automation.motion.status,
              report.automation.motion.enabled == true ? SensorStatus.online : SensorStatus.unknown,
              report.automation.motion.active == true
                  ? 'Occupancy lighting is active'
                  : 'Used by automatic lighting after movement',
            ),
            const SizedBox(height: 16),
            const SectionHeader('Last 24 hours', subtitle: '1 means movement, 0 means no movement.'),
            history.when(
              loading: () => const LoadingView(label: 'Loading history'),
              error: (error, _) => ErrorState(message: messageFromObject(error)),
              data: (samples) => HistoryChart(
                unit: '',
                emptyMessage: 'No motion history in the last 24 hours.',
                series: [
                  historySeries('PIR', AppColors.accent, samples, HistoryKeys.pirMotion),
                ],
              ),
            ),
            if (!live) const SizedBox(height: 8),
            if (!live) const Text('The controller is not currently online.', style: TextStyle(color: AppColors.textMuted)),
          ],
        );
      },
    );
  }
}

class _GasTab extends ConsumerWidget {
  const _GasTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SensorPage(
      child: (report, live) {
        final history = ref.watch(dayHistoryProvider);
        return Column(
          children: [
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
              report.mq2.concentrationPpm == null ? SensorStatus.uncalibrated : report.mq2.status,
              'Shown only when the controller sends a calibrated estimate',
            ),
            const SizedBox(height: 16),
            const SectionHeader('Last 24 hours', subtitle: 'Raw ADC from stored reports.'),
            history.when(
              loading: () => const LoadingView(label: 'Loading history'),
              error: (error, _) => ErrorState(message: messageFromObject(error)),
              data: (samples) => HistoryChart(
                unit: '',
                emptyMessage: 'No gas history in the last 24 hours.',
                series: [
                  historySeries('MQ-2', AppColors.danger, samples, HistoryKeys.mq2Raw),
                ],
              ),
            ),
            if (!live) const SizedBox(height: 8),
            if (!live) const Text('The controller is not currently online.', style: TextStyle(color: AppColors.textMuted)),
          ],
        );
      },
    );
  }
}
