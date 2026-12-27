import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/permissions.dart';
import '../../providers/app_providers.dart';
import '../../widgets/common.dart';

class DoorCodeScreen extends ConsumerStatefulWidget {
  const DoorCodeScreen({super.key});

  @override
  ConsumerState<DoorCodeScreen> createState() => _DoorCodeScreenState();
}

class _DoorCodeScreenState extends ConsumerState<DoorCodeScreen> {
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;
  bool _loading = true;
  bool _pinSet = false;
  int _version = 0;
  String? _loadedHomeId;

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _load(String homeId) async {
    try {
      final status = await ref.read(doorServiceProvider).status(homeId);
      if (!mounted) return;
      setState(() {
        _pinSet = status.isSet;
        _version = status.version;
        _loading = false;
        _message = null;
        _messageIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = messageFromObject(error);
        _messageIsError = true;
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    final home = ref.read(activeHomeProvider);
    final pin = _pin.text.trim();
    if (home == null) return;
    if (!RegExp(r'^[0-9]{4}$').hasMatch(pin)) {
      setState(() {
        _message = 'Enter a 4-digit door code.';
        _messageIsError = true;
      });
      return;
    }
    if (pin != _confirm.text.trim()) {
      setState(() {
        _message = 'The two door codes do not match.';
        _messageIsError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      final version = await ref.read(doorServiceProvider).setPin(home.homeId, pin);
      _pin.clear();
      _confirm.clear();
      if (!mounted) return;
      setState(() {
        _pinSet = true;
        _version = version;
        _message = 'Door code saved as version $version. The Pico W applies it on the next controller sync. The code itself is not stored in the app.';
        _messageIsError = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = messageFromObject(error);
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(activeHomeProvider);
    final door = ref.watch(liveTelemetryProvider).value?.telemetry?.door;
    final canEdit = home?.role.canSetDoorCode == true;
    if (canEdit && home != null && _loadedHomeId != home.homeId) {
      _loadedHomeId = home.homeId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _loading = true);
        _load(home.homeId);
      });
    } else if (!canEdit && _loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _loading) setState(() => _loading = false);
      });
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Door code')),
      body: _loading
          ? const LoadingView(label: 'Loading door code status')
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'The owner sets a 4-digit code here. The Pico W checks that code on the door keypad and opens the door. Guests do not use the app. The owner can also open and close the door from Controls.',
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    children: [
                      KeyValueRow(label: 'Code saved', value: _pinSet ? 'Yes, version $_version' : 'Not set'),
                      KeyValueRow(
                        label: 'Controller code',
                        value: door?.pinVersion == null
                            ? 'No controller report yet'
                            : door!.pinVersion == _version && _pinSet
                                ? 'Controller has version ${door.pinVersion}'
                                : 'Controller last reported version ${door.pinVersion}',
                      ),
                      KeyValueRow(label: 'Keypad', value: door?.keypad ?? 'Unknown'),
                      KeyValueRow(label: 'Lock', value: door?.lockLabel ?? 'Unknown'),
                      KeyValueRow(label: 'Demo door', value: door?.servoLabel ?? 'Unknown'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (!canEdit)
                  const InfoBanner(message: 'Only the owner can set the door code.', tone: StatusTone.bad)
                else ...[
                  TextField(
                    controller: _pin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'New 4-digit code'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _confirm,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'Confirm code'),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    InfoBanner(
                      message: _message!,
                      tone: _messageIsError ? StatusTone.bad : StatusTone.good,
                    ),
                  ],
                  const SizedBox(height: 12),
                  BusyButton(label: 'Save door code', busy: _busy, onPressed: _save),
                  if (_messageIsError) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: home == null
                          ? null
                          : () {
                              setState(() => _loading = true);
                              _load(home.homeId);
                            },
                      child: const Text('Reload door code status'),
                    ),
                  ],
                ],
              ],
            ),
    );
  }
}
