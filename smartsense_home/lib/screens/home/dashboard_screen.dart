import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/permissions.dart';
import '../../models/sensor_status.dart';
import '../../models/telemetry.dart';
import '../../providers/app_providers.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/common.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(activeHomeProvider);
    final access = ref.watch(accessProvider).value;
    final live = ref.watch(liveTelemetryProvider);
    final details = ref.watch(homeDetailsProvider).value;
    final configured = ref.watch(automationConfigProvider).value;
    ref.watch(clockProvider);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            const BrandLogo(size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                details?.name ?? home?.name ?? AppConstants.appName,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if ((access?.activeHomes.length ?? 0) > 1)
            IconButton(
              tooltip: 'Switch home',
              onPressed: () => _switchHome(context, ref),
              icon: const Icon(Icons.swap_horiz),
            ),
        ],
      ),
      body: live.when(
        loading: () => const LoadingView(label: 'Waiting for the home'),
        error: (error, _) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            ErrorState(message: messageFromObject(error), onRetry: () => ref.invalidate(liveTelemetryProvider)),
          ],
        ),
        data: (snapshot) {
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(liveTelemetryProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _statusBanner(snapshot),
                if (snapshot.telemetry?.mq2.alert == true) ...[
                  const SizedBox(height: 12),
                  const InfoBanner(
                    message: 'Gas alert: the controller should sound the buzzer and run the fan at full speed.',
                    tone: StatusTone.bad,
                  ),
                ],
                const SizedBox(height: 12),
                if (home?.deviceId == null)
                  const EmptyState(
                    title: 'No controller linked',
                    message: 'This home has no Raspberry Pi Pico W record.',
                    icon: Icons.developer_board_off,
                  )
                else if (snapshot.telemetry == null)
                  const EmptyState(
                    title: 'No report yet',
                    message: 'The dashboard will show measurements after the Pico W sends its first report. Nothing is filled in before that.',
                    icon: Icons.sensors_off,
                  )
                else
                  _Measurements(snapshot: snapshot, configuredMode: configured?.mode),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _statusBanner(TelemetrySnapshot snapshot) {
    final now = DateTime.now();
    if (snapshot.backendError != null) {
      return InfoBanner(message: snapshot.backendError!, tone: StatusTone.bad);
    }
    if (!snapshot.confirmedByServer) {
      return const InfoBanner(
        message: 'The home database has not confirmed this view. Cached values, if any, are not treated as live.',
      );
    }
    final report = snapshot.telemetry;
    if (report == null) return const SizedBox.shrink();
    if (!report.isFresh(now)) {
      return InfoBanner(
        message: 'Raspberry Pi Pico W is offline. Figures below are the last report from ${formatAge(report.receivedAt, now)}, not current measurements.',
      );
    }
    return const SizedBox.shrink();
  }

  Future<void> _switchHome(BuildContext context, WidgetRef ref) async {
    final homes = ref.read(accessProvider).value?.activeHomes ?? const [];
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.card,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final home in homes)
                ListTile(
                  title: Text(home.name),
                  subtitle: Text(home.role.label),
                  onTap: () => Navigator.pop(context, home.homeId),
                ),
            ],
          ),
        );
      },
    );
    if (selected != null) {
      await ref.read(homeSelectionProvider.notifier).select(selected);
    }
  }
}

class _Measurements extends StatelessWidget {
  const _Measurements({required this.snapshot, required this.configuredMode});

  final TelemetrySnapshot snapshot;
  final String? configuredMode;

  @override
  Widget build(BuildContext context) {
    final report = snapshot.telemetry!;
    final now = DateTime.now();
    final live = snapshot.deviceOnline(now);
    final footnote = live ? null : 'Last report';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Environment'),
        Row(
          children: [
            Expanded(
              child: MetricCard(
                label: 'Fused temperature',
                value: formatNumber(report.temperatureFusion.fused),
                unit: '°C',
                icon: Icons.thermostat,
                emphasis: true,
                dimmed: !live,
                footnote: footnote,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MetricCard(
                label: 'Fused light',
                value: formatNumber(report.lightFusion.fused, digits: 0),
                unit: 'lux',
                icon: Icons.light_mode,
                emphasis: true,
                dimmed: !live,
                footnote: footnote,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: MetricCard(
                label: 'Humidity',
                value: formatNumber(report.humidityFusion.fused, digits: 0),
                unit: '%',
                icon: Icons.water_drop_outlined,
                dimmed: !live,
                footnote: report.humidityFusion.hasResult ? footnote : 'No fused humidity',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: _motionCard(report, live, footnote)),
          ],
        ),
        if (report.mq2.status != SensorStatus.notInstalled) ...[
          const SizedBox(height: 12),
          MetricCard(
            label: 'Gas',
            value: report.mq2.status == SensorStatus.online
                ? (report.mq2.alert == true ? 'Alert' : report.mq2.alert == false ? 'Clear' : 'Raw only')
                : sensorStatusLabel(report.mq2.status),
            unit: 'MQ-2',
            icon: Icons.air,
            dimmed: !live,
            footnote: footnote,
          ),
        ],
        const SizedBox(height: 18),
        const SectionHeader('Sensors', subtitle: 'Each reading and fault status from the latest controller report.'),
        AppCard(
          child: Column(
            children: [
              _sensorRow('DS18B20', report.ds18b20.celsius == null ? '—' : '${formatNumber(report.ds18b20.celsius)} °C', report.ds18b20.effective),
              _sensorRow('TMP36', report.tmp36.celsius == null ? '—' : '${formatNumber(report.tmp36.celsius)} °C', report.tmp36.effective),
              _sensorRow('DHT11', report.dht11.celsius == null ? '—' : '${formatNumber(report.dht11.celsius)} °C', report.dht11.temperatureStatus),
              _sensorRow('SHT40', report.sht40.humidity == null ? '—' : '${formatNumber(report.sht40.humidity, digits: 0)} %', report.sht40.humidityStatus),
              _sensorRow('BH1750', report.bh1750.lux == null ? '—' : '${formatNumber(report.bh1750.lux, digits: 0)} lux', report.bh1750.effective),
              _sensorRow(
                'LDR',
                report.ldr.status == SensorStatus.uncalibrated
                    ? 'Not calibrated'
                    : report.ldr.lux == null
                        ? '—'
                        : '${formatNumber(report.ldr.lux, digits: 0)} lux',
                report.ldr.effective,
              ),
              _sensorRow(
                'PIR',
                report.pir.motion == null ? sensorStatusLabel(report.pir.status) : (report.pir.motion! ? 'Motion' : 'Still'),
                report.pir.status,
              ),
              _sensorRow(
                'MQ-2',
                report.mq2.status == SensorStatus.online
                    ? (report.mq2.alert == true ? 'Alert' : report.mq2.alert == false ? 'Clear' : 'Raw ${report.mq2.rawAdc ?? '—'}')
                    : sensorStatusLabel(report.mq2.status),
                report.mq2.status,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader('Appliances'),
        AppCard(
          child: Column(
            children: [
              KeyValueRow(label: 'Fan', value: _level('speed', report.fan)),
              KeyValueRow(label: 'Light', value: _level('brightness', report.led)),
              KeyValueRow(label: 'Buzzer', value: report.buzzer.label),
              KeyValueRow(label: 'Demo door', value: report.door.servoLabel),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader('System'),
        AppCard(
          child: Column(
            children: [
              KeyValueRow(label: 'Pico W', value: live ? 'Online' : 'Offline'),
              KeyValueRow(label: 'Backend', value: snapshot.confirmedByServer ? 'Connected' : 'Not confirmed'),
              KeyValueRow(label: 'Last report', value: formatTimestamp(report.receivedAt)),
              KeyValueRow(label: 'Sensor time', value: formatTimestamp(report.deviceTimestamp)),
              KeyValueRow(label: 'Reported mode', value: report.automation.modeLabel),
              KeyValueRow(
                label: 'Configured mode',
                value: configuredMode == 'automatic'
                    ? 'Automatic'
                    : configuredMode == 'manual'
                        ? 'Manual'
                        : 'Not loaded',
              ),
              KeyValueRow(
                label: 'Wi-Fi',
                value: report.wifiConnected == null
                    ? 'Unknown'
                    : '${report.wifiConnected! ? 'Connected' : 'Disconnected'}${report.rssi == null ? '' : ' · ${report.rssi} dBm'}',
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Live means a server-confirmed report newer than ${AppConstants.telemetryStaleAfter.inSeconds} seconds.',
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
      ],
    );
  }

  Widget _motionCard(DeviceTelemetry report, bool live, String? footnote) {
    final pir = report.pir;
    final motion = pir.status == SensorStatus.online
        ? (pir.motion == true ? 'Motion' : 'Still')
        : sensorStatusLabel(pir.status);
    return MetricCard(
      label: 'Motion',
      value: motion,
      unit: 'PIR',
      icon: Icons.directions_walk,
      dimmed: !live,
      footnote: footnote,
    );
  }

  Widget _sensorRow(String name, String value, SensorStatus status) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(name)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(width: 8),
          StatusPill(sensorStatusLabel(status), tone: toneForSensor(status)),
        ],
      ),
    );
  }

  String _level(String name, SwitchState state) {
    if (state.state == null) return 'Unknown';
    final level = state.level;
    if (level == null) return state.label;
    return '${state.label} · $level% $name';
  }
}
