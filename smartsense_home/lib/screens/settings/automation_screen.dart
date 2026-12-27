import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/permissions.dart';
import '../../core/theme/app_colors.dart';
import '../../models/automation_config.dart';
import '../../providers/app_providers.dart';
import '../../widgets/common.dart';

class AutomationScreen extends ConsumerStatefulWidget {
  const AutomationScreen({super.key});

  @override
  ConsumerState<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends ConsumerState<AutomationScreen> {
  AutomationConfig? _draft;
  int? _loadedVersion;
  bool _busy = false;
  String? _message;

  @override
  Widget build(BuildContext context) {
    final remote = ref.watch(automationConfigProvider);
    final reported = ref.watch(liveTelemetryProvider).value?.telemetry?.automation;
    final canEdit = ref.watch(activeHomeProvider)?.role.canConfigureAutomation == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Automation')),
      body: remote.when(
        loading: () => const LoadingView(label: 'Loading automation'),
        error: (error, _) => ErrorState(message: messageFromObject(error)),
        data: (config) {
          final source = config ?? AutomationConfig.unsaved;
          if (_draft == null || _loadedVersion != source.version) {
            _draft = source;
            _loadedVersion = source.version;
          }
          final draft = _draft!;
          final formKey = _loadedVersion;
          final applied = reported?.configVersion != null && reported!.configVersion == draft.version;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!source.saved)
                const InfoBanner(message: 'No automation document has been saved yet. The values below are the form defaults, not a controller report.'),
              if (source.saved && !applied)
                InfoBanner(
                  message: reported?.configVersion == null
                      ? 'Saved as version ${draft.version}. The controller has not reported that it applied this version.'
                      : 'Saved as version ${draft.version}. The controller last reported version ${reported!.configVersion}.',
                ),
              if (source.saved && applied)
                const InfoBanner(
                  message: 'The controller has reported the saved configuration version.',
                  tone: StatusTone.good,
                ),
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  children: [
                    KeyValueRow(label: 'Reported mode', value: reported?.modeLabel ?? 'Unknown'),
                    KeyValueRow(label: 'Temperature rule', value: reported?.temperature.status ?? 'Unknown'),
                    KeyValueRow(label: 'Light rule', value: reported?.light.status ?? 'Unknown'),
                    KeyValueRow(label: 'Motion rule', value: reported?.motion.status ?? 'Unknown'),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'manual', label: Text('Manual')),
                  ButtonSegment(value: 'automatic', label: Text('Automatic')),
                ],
                selected: {draft.mode},
                onSelectionChanged: !canEdit
                    ? null
                    : (value) => setState(() => _draft = draft.copyWith(mode: value.first)),
              ),
              const SizedBox(height: 16),
              const SectionHeader('Temperature', subtitle: 'The fan uses fused temperature on the Pico W, with a gap between the off and on thresholds.'),
              KeyedSubtree(
                key: ValueKey(formKey),
                child: Column(
                  children: [
              SwitchListTile(
                title: const Text('Enable temperature rule'),
                value: draft.temperature.enabled,
                onChanged: !canEdit ? null : (value) => setState(() => _draft = draft.copyWith(temperature: draft.temperature.copyWith(enabled: value))),
              ),
              _number('Turn fan on at °C', draft.temperature.onAboveC, canEdit, (value) {
                setState(() => _draft = draft.copyWith(temperature: draft.temperature.copyWith(onAboveC: value)));
              }),
              _number('Turn fan off below °C', draft.temperature.offBelowC, canEdit, (value) {
                setState(() => _draft = draft.copyWith(temperature: draft.temperature.copyWith(offBelowC: value)));
              }),
              _number('Minimum seconds between switches', draft.temperature.minSwitchSeconds.toDouble(), canEdit, (value) {
                setState(() => _draft = draft.copyWith(temperature: draft.temperature.copyWith(minSwitchSeconds: value.round())));
              }),
              _number('Minimum speed %', draft.temperature.minSpeed.toDouble(), canEdit, (value) {
                setState(() => _draft = draft.copyWith(temperature: draft.temperature.copyWith(minSpeed: value.round())));
              }),
              _number('Maximum speed %', draft.temperature.maxSpeed.toDouble(), canEdit, (value) {
                setState(() => _draft = draft.copyWith(temperature: draft.temperature.copyWith(maxSpeed: value.round())));
              }),
              _number('Degrees to reach maximum speed', draft.temperature.speedSpanC, canEdit, (value) {
                setState(() => _draft = draft.copyWith(temperature: draft.temperature.copyWith(speedSpanC: value)));
              }),
              const SectionHeader('Light', subtitle: 'Brightness follows fused lux on the controller.'),
              SwitchListTile(
                title: const Text('Enable light rule'),
                value: draft.light.enabled,
                onChanged: !canEdit ? null : (value) => setState(() => _draft = draft.copyWith(light: draft.light.copyWith(enabled: value))),
              ),
              _number('Target lux', draft.light.targetLux, canEdit, (value) {
                setState(() => _draft = draft.copyWith(light: draft.light.copyWith(targetLux: value)));
              }),
              _number('Minimum brightness %', draft.light.minBrightness.toDouble(), canEdit, (value) {
                setState(() => _draft = draft.copyWith(light: draft.light.copyWith(minBrightness: value.round())));
              }),
              _number('Maximum brightness %', draft.light.maxBrightness.toDouble(), canEdit, (value) {
                setState(() => _draft = draft.copyWith(light: draft.light.copyWith(maxBrightness: value.round())));
              }),
              const SectionHeader('Motion', subtitle: 'PIR starts a timer. It does not prove that someone is still in the room.'),
              SwitchListTile(
                title: const Text('Enable occupancy lighting'),
                value: draft.motion.enabled,
                onChanged: !canEdit ? null : (value) => setState(() => _draft = draft.copyWith(motion: draft.motion.copyWith(enabled: value))),
              ),
              _number('Occupancy brightness %', draft.motion.onBrightness.toDouble(), canEdit, (value) {
                setState(() => _draft = draft.copyWith(motion: draft.motion.copyWith(onBrightness: value.round())));
              }),
              _number('Inactivity seconds', draft.motion.inactivitySeconds.toDouble(), canEdit, (value) {
                setState(() => _draft = draft.copyWith(motion: draft.motion.copyWith(inactivitySeconds: value.round())));
              }),
                  ],
                ),
              ),
              if (_message != null) ...[
                const SizedBox(height: 8),
                Text(
                  _message!,
                  style: TextStyle(color: _message!.startsWith('Saved') ? AppColors.success : AppColors.danger),
                ),
              ],
              const SizedBox(height: 12),
              if (canEdit)
                BusyButton(
                  label: 'Save to the controller configuration',
                  busy: _busy,
                  onPressed: () async {
                    final home = ref.read(activeHomeProvider);
                    if (home == null) return;
                    setState(() {
                      _busy = true;
                      _message = null;
                    });
                    try {
                      if (draft.temperature.onAboveC < draft.temperature.offBelowC + 0.5) {
                        throw const AppException('The upper temperature threshold must be at least 0.5 °C above the lower threshold.');
                      }
                      if (draft.temperature.minSpeed > draft.temperature.maxSpeed) {
                        throw const AppException('Minimum fan speed cannot exceed maximum fan speed.');
                      }
                      if (draft.light.minBrightness > draft.light.maxBrightness) {
                        throw const AppException('Minimum brightness cannot exceed maximum brightness.');
                      }
                      final version = await ref.read(automationServiceProvider).save(home.homeId, draft);
                      if (mounted) {
                        setState(() => _message = 'Saved as version $version. It is active on the Pico W only after the controller reports that version.');
                      }
                    } catch (error) {
                      if (mounted) setState(() => _message = messageFromObject(error));
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _number(String label, double value, bool enabled, ValueChanged<double> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextFormField(
        initialValue: value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1),
        enabled: enabled,
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        decoration: InputDecoration(labelText: label),
        onChanged: (text) {
          final parsed = double.tryParse(text);
          if (parsed != null) onChanged(parsed);
        },
      ),
    );
  }
}
