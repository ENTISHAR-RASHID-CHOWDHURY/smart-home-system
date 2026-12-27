import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/permissions.dart';
import '../../models/home_models.dart';
import '../../providers/app_providers.dart';
import '../../widgets/common.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _name = TextEditingController();
  bool _seeded = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    final user = ref.watch(authStateProvider).value;
    final home = ref.watch(activeHomeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: profile.when(
        loading: () => const LoadingView(label: 'Loading profile'),
        error: (error, _) => ErrorState(message: messageFromObject(error)),
        data: (data) {
          if (!_seeded && data != null) {
            _seeded = true;
            final name = data.displayName;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _name.text.isNotEmpty) return;
              _name.text = name;
            });
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AppCard(
                child: Column(
                  children: [
                    KeyValueRow(label: 'Email', value: data?.email ?? user?.email ?? '—'),
                    KeyValueRow(label: 'Role in this home', value: home?.role.label ?? '—'),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _name,
                      decoration: const InputDecoration(labelText: 'Display name'),
                    ),
                    if (_message != null) ...[
                      const SizedBox(height: 8),
                      Text(_message!),
                    ],
                    const SizedBox(height: 12),
                    BusyButton(
                      label: 'Save name',
                      busy: _busy,
                      onPressed: () async {
                        setState(() => _busy = true);
                        try {
                          await ref.read(authServiceProvider).updateDisplayName(_name.text);
                          if (mounted) setState(() => _message = 'Name saved.');
                        } catch (error) {
                          if (mounted) setState(() => _message = messageFromObject(error));
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class HomeSettingsScreen extends ConsumerStatefulWidget {
  const HomeSettingsScreen({super.key});

  @override
  ConsumerState<HomeSettingsScreen> createState() => _HomeSettingsScreenState();
}

class _HomeSettingsScreenState extends ConsumerState<HomeSettingsScreen> {
  final _name = TextEditingController();
  final _info = TextEditingController();
  bool _ready = false;
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _name.dispose();
    _info.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final details = ref.watch(homeDetailsProvider);
    final canEdit = ref.watch(activeHomeProvider)?.role.canEditHome == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Home')),
      body: details.when(
        loading: () => const LoadingView(label: 'Loading home'),
        error: (error, _) => ErrorState(message: messageFromObject(error)),
        data: (home) {
          if (home != null && !_ready) {
            _ready = true;
            final name = home.name;
            final info = home.info;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (_name.text.isEmpty) _name.text = name;
              if (_info.text.isEmpty) _info.text = info;
            });
          }
          if (home == null) {
            return const EmptyState(title: 'Home unavailable', message: 'The home record could not be read.');
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(controller: _name, enabled: canEdit, decoration: const InputDecoration(labelText: 'Home name')),
              const SizedBox(height: 12),
              TextField(
                controller: _info,
                enabled: canEdit,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Home information'),
              ),
              if (_message != null) Text(_message!),
              const SizedBox(height: 12),
              if (canEdit)
                BusyButton(
                  label: 'Save home',
                  busy: _busy,
                  onPressed: () async {
                    setState(() => _busy = true);
                    try {
                      await ref.read(homeServiceProvider).updateHome(
                            homeId: home.id,
                            name: _name.text.trim(),
                            info: _info.text.trim(),
                          );
                      if (mounted) setState(() => _message = 'Home information saved.');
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
}

class DeviceSettingsScreen extends ConsumerWidget {
  const DeviceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(activeHomeProvider);
    final device = ref.watch(deviceRecordProvider);
    final live = ref.watch(liveTelemetryProvider);
    final canRotate = home?.role.canRotateDeviceKey == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Controller')),
      body: device.when(
        loading: () => const LoadingView(label: 'Loading controller'),
        error: (error, _) => ErrorState(message: messageFromObject(error)),
        data: (record) {
          final snapshot = live.value;
          final report = snapshot?.telemetry;
          final online = snapshot?.deviceOnline(DateTime.now()) == true;
          if (home?.deviceId == null || record == null) {
            return const EmptyState(
              title: 'No controller',
              message: 'Create a home to provision a Raspberry Pi Pico W record.',
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AppCard(
                child: Column(
                  children: [
                    KeyValueRow(label: 'Device', value: record.name),
                    KeyValueRow(label: 'Device ID', value: record.deviceId),
                    KeyValueRow(label: 'Firmware', value: report?.firmware ?? record.firmware ?? 'Unknown'),
                    KeyValueRow(label: 'Pico W', value: online ? 'Online' : 'Offline'),
                    KeyValueRow(label: 'Backend', value: snapshot?.confirmedByServer == true ? 'Connected' : 'Not confirmed'),
                    KeyValueRow(label: 'Last communication', value: formatTimestamp(report?.receivedAt ?? record.lastSeen)),
                    KeyValueRow(
                      label: 'Wi-Fi',
                      value: report?.wifiConnected == null
                          ? 'Unknown'
                          : '${report!.wifiConnected! ? 'Connected' : 'Disconnected'}${report.rssi == null ? '' : ' · ${report.rssi} dBm'}',
                    ),
                    KeyValueRow(label: 'Sync URL', value: record.syncUrl ?? 'Not recorded'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'The phone does not connect to the Pico W socket directly. The controller posts to the sync URL with its device key, and this screen reads the resulting record.',
              ),
              if (canRotate) ...[
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Rotate device key?'),
                        content: const Text('The current Pico W key will stop working until the new key is copied into config.py.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Rotate')),
                        ],
                      ),
                    );
                    if (confirmed != true) return;
                    try {
                      final credentials = await ref.read(homeServiceProvider).rotateDeviceKey(home!.homeId);
                      ref.read(provisionHoldProvider.notifier).remember(credentials);
                      if (!context.mounted) return;
                      context.push('/provision', extra: credentials);
                    } catch (error) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageFromObject(error))));
                    }
                  },
                  child: const Text('Rotate device key'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends ConsumerState<NotificationSettingsScreen> {
  NotificationPrefs? _prefs;
  bool _busy = false;
  String? _message;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: profile.when(
        loading: () => const LoadingView(label: 'Loading preferences'),
        error: (error, _) => ErrorState(message: messageFromObject(error)),
        data: (data) {
          _prefs ??= data?.notificationPrefs ?? NotificationPrefs.defaults;
          final prefs = _prefs!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Preferences are saved to your account. This Supabase backend stores the choices. It does not send phone notifications.'),
              const SizedBox(height: 12),
              SwitchListTile(
                title: const Text('Gas alerts'),
                value: prefs.gasAlerts,
                onChanged: (value) => setState(() => _prefs = prefs.copyWith(gasAlerts: value)),
              ),
              SwitchListTile(
                title: const Text('Motion alerts'),
                value: prefs.motionAlerts,
                onChanged: (value) => setState(() => _prefs = prefs.copyWith(motionAlerts: value)),
              ),
              SwitchListTile(
                title: const Text('Controller offline'),
                value: prefs.offlineAlerts,
                onChanged: (value) => setState(() => _prefs = prefs.copyWith(offlineAlerts: value)),
              ),
              SwitchListTile(
                title: const Text('Automation notices'),
                value: prefs.automationAlerts,
                onChanged: (value) => setState(() => _prefs = prefs.copyWith(automationAlerts: value)),
              ),
              if (_message != null) Text(_message!),
              const SizedBox(height: 12),
              BusyButton(
                label: 'Save preferences',
                busy: _busy,
                onPressed: () async {
                  setState(() => _busy = true);
                  try {
                    await ref.read(authServiceProvider).updateNotificationPrefs(prefs);
                    if (mounted) {
                      setState(() => _message = 'Preferences saved.');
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
}
