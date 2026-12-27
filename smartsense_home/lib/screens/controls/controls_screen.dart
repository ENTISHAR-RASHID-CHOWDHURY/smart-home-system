import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/permissions.dart';
import '../../models/automation_config.dart';
import '../../models/home_models.dart';
import '../../models/telemetry.dart';
import '../../providers/app_providers.dart';
import '../../widgets/common.dart';

class ControlsScreen extends ConsumerWidget {
  const ControlsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(activeHomeProvider);
    final live = ref.watch(liveTelemetryProvider);
    final configured = ref.watch(automationConfigProvider);
    if (home == null) {
      return const Scaffold(body: EmptyState(title: 'No home', message: 'Create a home first.'));
    }
    ref.watch(clockProvider);
    final configReady = configured.hasValue;
    final automatic = configured.value?.isAutomatic == true;
    final canControl = home.canControlAppliances;
    final canOpenDoor = home.canOpenDoor;
    final canConfigure = home.role.canConfigureAutomation;
    return Scaffold(
      appBar: AppBar(title: const Text('Controls')),
      body: live.when(
        loading: () => const LoadingView(label: 'Loading appliance status'),
        error: (error, _) => ErrorState(
          message: messageFromObject(error),
          onRetry: () => ref.invalidate(liveTelemetryProvider),
        ),
        data: (snapshot) {
          final report = snapshot.telemetry;
          final online = snapshot.deviceOnline(DateTime.now());
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _ModeSwitch(canEdit: canConfigure, config: configured.value, loading: configured.isLoading),
              const SizedBox(height: 12),
              if (!canControl)
                const InfoBanner(
                  message: 'This account can monitor the home. Appliance commands stay blocked unless the owner grants control.',
                  tone: StatusTone.bad,
                ),
              if (configured.hasError)
                InfoBanner(message: messageFromObject(configured.error!), tone: StatusTone.bad),
              if (canControl && automatic)
                const InfoBanner(
                  message: 'Automatic mode is configured. Direct commands stay disabled until the home is switched to manual mode. The Pico W enforces the same rule.',
                ),
              if (canControl && !automatic && !online)
                const InfoBanner(
                  message: 'The controller is not confirmed online. A command can still be sent, and it succeeds only after the Pico W acknowledges it.',
                ),
              const SizedBox(height: 12),
              _LevelControl(
                title: 'Fan',
                icon: Icons.mode_fan_off_outlined,
                enabled: canControl && configReady && !automatic,
                reported: report?.fan ?? SwitchState.unknown,
                levelLabel: 'Speed',
                onSubmit: (on, level) => ref.read(deviceControlServiceProvider).setFan(
                      homeId: home.homeId,
                      on: on,
                      speed: level,
                    ),
              ),
              const SizedBox(height: 12),
              _LevelControl(
                title: 'Light',
                icon: Icons.lightbulb_outline,
                enabled: canControl && configReady && !automatic,
                reported: report?.led ?? SwitchState.unknown,
                levelLabel: 'Brightness',
                onSubmit: (on, level) => ref.read(deviceControlServiceProvider).setLed(
                      homeId: home.homeId,
                      on: on,
                      brightness: level,
                    ),
              ),
              const SizedBox(height: 12),
              _BuzzerControl(
                enabled: canControl && configReady && !automatic,
                reported: report?.buzzer ?? SwitchState.unknown,
                onSubmit: (on) => ref.read(deviceControlServiceProvider).setBuzzer(homeId: home.homeId, on: on),
              ),
              const SizedBox(height: 12),
              _DoorControl(
                enabled: canOpenDoor,
                reported: report?.door.servoLabel ?? 'Unknown',
                onOpen: () => ref.read(deviceControlServiceProvider).openDoor(homeId: home.homeId),
                onClose: () => ref.read(deviceControlServiceProvider).closeDoor(homeId: home.homeId),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LevelControl extends ConsumerStatefulWidget {
  const _LevelControl({
    required this.title,
    required this.icon,
    required this.enabled,
    required this.reported,
    required this.levelLabel,
    required this.onSubmit,
  });

  final String title;
  final IconData icon;
  final bool enabled;
  final SwitchState reported;
  final String levelLabel;
  final Future<String> Function(bool on, int level) onSubmit;

  @override
  ConsumerState<_LevelControl> createState() => _LevelControlState();
}

class _LevelControlState extends ConsumerState<_LevelControl> {
  double? _draft;
  bool _pending = false;
  String? _message;
  bool _messageIsError = false;
  StreamSubscription<DeviceCommand?>? _watch;
  Timer? _timeout;

  @override
  void dispose() {
    _timeout?.cancel();
    _watch?.cancel();
    super.dispose();
  }

  void _finish(String message, {required bool isError, bool clearDraft = false}) {
    _timeout?.cancel();
    if (!mounted) return;
    setState(() {
      _pending = false;
      _message = message;
      _messageIsError = isError;
      if (clearDraft) _draft = null;
    });
  }

  void _watchCommand(String homeId, String commandId) {
    _timeout?.cancel();
    _watch?.cancel();
    _timeout = Timer(const Duration(seconds: 100), () {
      if (!_pending) return;
      _finish('The controller did not acknowledge the command within 100 seconds.', isError: true);
    });
    _watch = ref.read(deviceControlServiceProvider).watchCommand(homeId: homeId, commandId: commandId).listen(
      (command) {
        if (!mounted || command == null || !_pending) return;
        if (command.status == 'acknowledged') {
          _finish(
            'The controller confirmed this ${widget.title.toLowerCase()} command.',
            isError: false,
            clearDraft: true,
          );
        } else if (command.status == 'failed' || command.status == 'expired' || command.status == 'rejected') {
          _finish(command.detail ?? 'The controller did not apply the command.', isError: true);
        }
      },
      onError: (Object error, StackTrace _) {
        if (!_pending) return;
        _finish(messageFromObject(error), isError: true);
      },
    );
  }

  Future<void> _send(bool on, int level) async {
    final home = ref.read(activeHomeProvider);
    if (home == null) return;
    setState(() {
      _pending = true;
      _message = 'Waiting for the controller to acknowledge the command.';
      _messageIsError = false;
    });
    try {
      final commandId = await widget.onSubmit(on, level);
      if (!mounted) return;
      _watchCommand(home.homeId, commandId);
    } catch (error) {
      _finish(messageFromObject(error), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reportedLevel = widget.reported.level;
    final fallback = (reportedLevel != null && reportedLevel > 0) ? reportedLevel.toDouble() : 40.0;
    final slider = _draft ?? fallback;
    final on = widget.reported.isOn == true;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(widget.icon, color: AppColors.accentSoft),
              const SizedBox(width: 8),
              Expanded(child: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              Switch(
                value: on,
                onChanged: !widget.enabled || _pending
                    ? null
                    : (value) => _send(value, value ? slider.round().clamp(1, 100).toInt() : 0),
              ),
            ],
          ),
          Text('${widget.levelLabel} ${slider.round()}%', style: const TextStyle(color: AppColors.textMuted)),
          Slider(
            value: slider.clamp(0, 100).toDouble(),
            max: 100,
            divisions: 20,
            label: '${slider.round()}%',
            onChanged: !widget.enabled || _pending ? null : (value) => setState(() => _draft = value),
            onChangeEnd: !widget.enabled || _pending
                ? null
                : (value) {
                    if (on || widget.reported.isOn == true) {
                      _send(true, value.round().clamp(1, 100).toInt());
                    } else {
                      setState(() => _draft = value);
                    }
                  },
          ),
          KeyValueRow(
            label: 'Reported',
            value: widget.reported.state == null
                ? 'No status yet'
                : '${widget.reported.label}${widget.reported.level == null ? '' : ' · ${widget.reported.level}%'}',
          ),
          if (_pending) const LinearProgressIndicator(),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _message!,
                style: TextStyle(color: _messageIsError ? AppColors.danger : AppColors.textMuted),
              ),
            ),
        ],
      ),
    );
  }
}

class _DoorControl extends ConsumerStatefulWidget {
  const _DoorControl({
    required this.enabled,
    required this.reported,
    required this.onOpen,
    required this.onClose,
  });

  final bool enabled;
  final String reported;
  final Future<String> Function() onOpen;
  final Future<String> Function() onClose;

  @override
  ConsumerState<_DoorControl> createState() => _DoorControlState();
}

class _DoorControlState extends ConsumerState<_DoorControl> {
  bool _pending = false;
  bool _closing = false;
  String? _message;
  bool _messageIsError = false;
  StreamSubscription<DeviceCommand?>? _watch;
  Timer? _timeout;

  @override
  void dispose() {
    _timeout?.cancel();
    _watch?.cancel();
    super.dispose();
  }

  void _finish(String message, {required bool isError}) {
    _timeout?.cancel();
    if (!mounted) return;
    setState(() {
      _pending = false;
      _closing = false;
      _message = message;
      _messageIsError = isError;
    });
  }

  Future<void> _send({required bool open}) async {
    final home = ref.read(activeHomeProvider);
    if (home == null) return;
    setState(() {
      _pending = true;
      _closing = !open;
      _message = open
          ? 'Waiting for the controller to open the door.'
          : 'Waiting for the controller to close the door.';
      _messageIsError = false;
    });
    try {
      final commandId = open ? await widget.onOpen() : await widget.onClose();
      if (!mounted) return;
      _timeout?.cancel();
      await _watch?.cancel();
      _timeout = Timer(const Duration(seconds: 15), () {
        if (!_pending) return;
        _finish('The controller did not acknowledge the door command within 15 seconds.', isError: true);
      });
      _watch = ref.read(deviceControlServiceProvider).watchCommand(homeId: home.homeId, commandId: commandId).listen(
        (command) {
          if (!mounted || command == null || !_pending) return;
          if (command.status == 'acknowledged') {
            _finish(
              open
                  ? 'The door is open. Close it from this screen when the guest is inside.'
                  : 'The controller closed the door.',
              isError: false,
            );
          } else if (command.status == 'failed' || command.status == 'expired' || command.status == 'rejected') {
            _finish(command.detail ?? 'The controller did not apply the door command.', isError: true);
          }
        },
        onError: (Object error, StackTrace _) {
          if (!_pending) return;
          _finish(messageFromObject(error), isError: true);
        },
      );
    } catch (error) {
      _finish(messageFromObject(error), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.door_front_door_outlined, color: AppColors.accentSoft),
              const SizedBox(width: 8),
              const Expanded(child: Text('Door', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Guests do not use this app. Open the door to let someone in, then close it. If it stays open, the controller closes it after 60 seconds.',
          ),
          const SizedBox(height: 8),
          KeyValueRow(label: 'Reported', value: widget.reported),
          const SizedBox(height: 8),
          BusyButton(
            label: 'Open door',
            busy: _pending && !_closing,
            onPressed: widget.enabled && !_pending ? () => _send(open: true) : null,
          ),
          const SizedBox(height: 8),
          BusyButton(
            label: 'Close door',
            busy: _pending && _closing,
            outlined: true,
            onPressed: widget.enabled && !_pending ? () => _send(open: false) : null,
          ),
          if (!widget.enabled)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Only the owner can open or close the door.'),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_message!, style: TextStyle(color: _messageIsError ? AppColors.danger : AppColors.textMuted)),
            ),
        ],
      ),
    );
  }
}

class _BuzzerControl extends ConsumerStatefulWidget {
  const _BuzzerControl({required this.enabled, required this.reported, required this.onSubmit});

  final bool enabled;
  final SwitchState reported;
  final Future<String> Function(bool on) onSubmit;

  @override
  ConsumerState<_BuzzerControl> createState() => _BuzzerControlState();
}

class _BuzzerControlState extends ConsumerState<_BuzzerControl> {
  bool _pending = false;
  String? _message;
  bool _messageIsError = false;
  StreamSubscription<DeviceCommand?>? _watch;
  Timer? _timeout;

  @override
  void dispose() {
    _timeout?.cancel();
    _watch?.cancel();
    super.dispose();
  }

  void _finish(String message, {required bool isError}) {
    _timeout?.cancel();
    if (!mounted) return;
    setState(() {
      _pending = false;
      _message = message;
      _messageIsError = isError;
    });
  }

  Future<void> _send(bool on) async {
    final home = ref.read(activeHomeProvider);
    if (home == null) return;
    setState(() {
      _pending = true;
      _message = 'Waiting for the controller to acknowledge the buzzer command.';
      _messageIsError = false;
    });
    try {
      final commandId = await widget.onSubmit(on);
      if (!mounted) return;
      _timeout?.cancel();
      await _watch?.cancel();
      _timeout = Timer(const Duration(seconds: 100), () {
        if (!_pending) return;
        _finish('The controller did not acknowledge the buzzer command within 100 seconds.', isError: true);
      });
      _watch = ref.read(deviceControlServiceProvider).watchCommand(homeId: home.homeId, commandId: commandId).listen(
        (command) {
          if (!mounted || command == null || !_pending) return;
          if (command.status == 'acknowledged') {
            _finish('The controller confirmed the buzzer command.', isError: false);
          } else if (command.status == 'failed' || command.status == 'expired' || command.status == 'rejected') {
            _finish(command.detail ?? 'The controller did not apply the buzzer command.', isError: true);
          }
        },
        onError: (Object error, StackTrace _) {
          if (!_pending) return;
          _finish(messageFromObject(error), isError: true);
        },
      );
    } catch (error) {
      _finish(messageFromObject(error), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.campaign_outlined, color: AppColors.accentSoft),
              const SizedBox(width: 8),
              const Expanded(child: Text('Buzzer', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              Switch(
                value: widget.reported.isOn == true,
                onChanged: !widget.enabled || _pending ? null : _send,
              ),
            ],
          ),
          KeyValueRow(label: 'Reported', value: widget.reported.label),
          if (_pending) const LinearProgressIndicator(),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_message!, style: TextStyle(color: _messageIsError ? AppColors.danger : AppColors.textMuted)),
            ),
        ],
      ),
    );
  }
}

class _ModeSwitch extends ConsumerStatefulWidget {
  const _ModeSwitch({required this.canEdit, required this.config, required this.loading});

  final bool canEdit;
  final AutomationConfig? config;
  final bool loading;

  @override
  ConsumerState<_ModeSwitch> createState() => _ModeSwitchState();
}

class _ModeSwitchState extends ConsumerState<_ModeSwitch> {
  bool _busy = false;
  String? _message;
  bool _error = false;

  Future<void> _setMode(String mode) async {
    final home = ref.read(activeHomeProvider);
    final current = widget.config ?? AutomationConfig.unsaved;
    if (home == null || !widget.canEdit || current.mode == mode) return;
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      final version = await ref.read(automationServiceProvider).save(home.homeId, current.copyWith(mode: mode));
      if (mounted) {
        setState(() => _message = 'Saved $mode mode as version $version.');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = messageFromObject(error);
          _error = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.config?.mode ?? 'manual';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Operating mode', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'manual', label: Text('Manual')),
              ButtonSegment(value: 'automatic', label: Text('Automatic')),
            ],
            selected: {mode == 'automatic' ? 'automatic' : 'manual'},
            onSelectionChanged: !widget.canEdit || _busy || widget.loading
                ? null
                : (value) => _setMode(value.first),
          ),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_message!, style: TextStyle(color: _error ? AppColors.danger : AppColors.textMuted)),
            ),
        ],
      ),
    );
  }
}
