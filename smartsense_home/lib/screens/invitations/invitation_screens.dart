import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/permissions.dart';
import '../../models/home_models.dart';
import '../../providers/app_providers.dart';
import '../../widgets/common.dart';

class CreateInvitationScreen extends ConsumerStatefulWidget {
  const CreateInvitationScreen({super.key});

  @override
  ConsumerState<CreateInvitationScreen> createState() => _CreateInvitationScreenState();
}

class _CreateInvitationScreenState extends ConsumerState<CreateInvitationScreen> {
  HomeRole _role = HomeRole.guest;
  int _minutes = 10;
  int _accessHours = 24;
  bool _canControl = false;
  bool _canOpenDoor = false;
  bool _busy = false;
  String? _error;
  IssuedInvitation? _issued;

  Future<void> _create() async {
    final home = ref.read(activeHomeProvider);
    if (home == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final issued = await ref.read(invitationServiceProvider).create(
            homeId: home.homeId,
            role: _role,
            expiresInMinutes: _role == HomeRole.guest ? 10 : _minutes,
            canControl: _role == HomeRole.guest && _canControl,
            canOpenDoor: _role == HomeRole.guest && _canOpenDoor,
            accessHours: _role == HomeRole.guest ? _accessHours : null,
          );
      if (mounted) setState(() => _issued = issued);
    } catch (error) {
      if (mounted) setState(() => _error = messageFromObject(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final issued = _issued;
    return Scaffold(
      appBar: AppBar(title: const Text('Invitation')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('The QR code contains a temporary invitation token. It does not contain a password, device key, or Wi-Fi password.'),
          const SizedBox(height: 16),
          if (_error != null) ...[
            InfoBanner(message: _error!, tone: StatusTone.bad),
            const SizedBox(height: 12),
          ],
          if (issued == null) ...[
            DropdownButtonFormField<HomeRole>(
              key: ValueKey(_role),
              initialValue: _role,
              decoration: const InputDecoration(labelText: 'Permission'),
              items: const [
                DropdownMenuItem(value: HomeRole.admin, child: Text('Admin')),
                DropdownMenuItem(value: HomeRole.member, child: Text('Member')),
                DropdownMenuItem(value: HomeRole.guest, child: Text('Guest')),
              ],
              onChanged: (value) => setState(() {
                _role = value ?? HomeRole.guest;
                if (_role == HomeRole.guest) _minutes = 10;
                if (_role != HomeRole.guest && _minutes == 10) _minutes = 1440;
              }),
            ),
            const SizedBox(height: 12),
            if (_role == HomeRole.guest) ...[
              const Text('Guest invitations expire after 10 minutes and can be used once.'),
              SwitchListTile(
                title: const Text('Allow fan and lights'),
                value: _canControl,
                onChanged: (value) => setState(() => _canControl = value),
              ),
              SwitchListTile(
                title: const Text('Allow opening the door'),
                value: _canOpenDoor,
                onChanged: (value) => setState(() => _canOpenDoor = value),
              ),
              DropdownButtonFormField<int>(
                key: ValueKey(_accessHours),
                initialValue: _accessHours,
                decoration: const InputDecoration(labelText: 'Access ends after'),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 hour')),
                  DropdownMenuItem(value: 24, child: Text('24 hours')),
                  DropdownMenuItem(value: 168, child: Text('7 days')),
                ],
                onChanged: (value) => setState(() => _accessHours = value ?? 24),
              ),
            ] else
              DropdownButtonFormField<int>(
                key: ValueKey(_minutes),
                initialValue: _minutes == 10 ? 1440 : _minutes,
                decoration: const InputDecoration(labelText: 'Expires'),
                items: const [
                  DropdownMenuItem(value: 60, child: Text('1 hour')),
                  DropdownMenuItem(value: 1440, child: Text('24 hours')),
                  DropdownMenuItem(value: 10080, child: Text('7 days')),
                ],
                onChanged: (value) => setState(() => _minutes = value ?? 1440),
              ),
            const SizedBox(height: 16),
            BusyButton(label: 'Generate invitation', busy: _busy, onPressed: _create),
          ] else ...[
            AppCard(
              child: Column(
                children: [
                  ColoredBox(
                    color: AppColors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: QrImageView(data: issued.qrPayload, size: 220),
                    ),
                  ),
                  const SizedBox(height: 12),
                  KeyValueRow(label: 'Home', value: issued.homeName),
                  KeyValueRow(label: 'Role', value: issued.role.label),
                  KeyValueRow(label: 'Expires', value: formatTimestamp(issued.expiresAt)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => SharePlus.instance.share(ShareParams(text: issued.qrPayload)),
              child: const Text('Share invitation'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: issued.qrPayload));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invitation copied.')));
              },
              child: const Text('Copy invitation link'),
            ),
          ],
        ],
      ),
    );
  }
}

class ScanInvitationScreen extends StatefulWidget {
  const ScanInvitationScreen({super.key});

  @override
  State<ScanInvitationScreen> createState() => _ScanInvitationScreenState();
}

class _ScanInvitationScreenState extends State<ScanInvitationScreen> {
  bool _handled = false;
  String? _error;

  Future<void> _handle(String? raw) async {
    if (_handled || raw == null) return;
    final token = invitationTokenFromPayload(raw);
    if (token == null) {
      setState(() => _error = 'This QR code is not a My Home invitation.');
      return;
    }
    _handled = true;
    await context.push('/invite?t=${Uri.encodeQueryComponent(token)}');
    if (!mounted) return;
    setState(() {
      _handled = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan invitation')),
      body: Column(
        children: [
          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: InfoBanner(message: _error!, tone: StatusTone.bad)),
          Expanded(
            child: MobileScanner(
              errorBuilder: (context, error) {
                return const EmptyState(
                  title: 'Camera unavailable',
                  message: 'Allow camera access, then open Scan invitation again.',
                  icon: Icons.photo_camera_outlined,
                );
              },
              onDetect: (capture) => _handle(capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue),
            ),
          ),
        ],
      ),
    );
  }
}

class ReviewInvitationScreen extends ConsumerWidget {
  const ReviewInvitationScreen({required this.token, super.key});

  final String token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (token.isEmpty) {
      return const Scaffold(body: EmptyState(title: 'Missing invitation', message: 'Scan a My Home invitation again.'));
    }
    final preview = ref.watch(invitationPreviewProvider(token));
    return Scaffold(
      appBar: AppBar(title: const Text('Review invitation')),
      body: preview.when(
        loading: () => const LoadingView(label: 'Checking the invitation'),
        error: (error, _) => ErrorState(
          message: messageFromObject(error),
          onRetry: () => ref.invalidate(invitationPreviewProvider(token)),
        ),
        data: (invite) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AppCard(
                child: Column(
                  children: [
                    KeyValueRow(label: 'Home', value: invite.homeName),
                    KeyValueRow(label: 'Role', value: invite.role.label),
                    KeyValueRow(label: 'Invited by', value: invite.invitedBy),
                    KeyValueRow(label: 'Expires', value: formatTimestamp(invite.expiresAt)),
                    KeyValueRow(label: 'Status', value: invite.status),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  try {
                    await ref.read(invitationServiceProvider).accept(token);
                    if (!context.mounted) return;
                    context.go('/home');
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(messageFromObject(error))));
                  }
                },
                child: const Text('Accept invitation'),
              ),
            ],
          );
        },
      ),
    );
  }
}
