import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../models/home_models.dart';
import '../../providers/app_providers.dart';
import '../../supabase_options.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/common.dart';

class BackendSetupScreen extends StatelessWidget {
  const BackendSetupScreen({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
          children: [
            const BrandHeader(subtitle: 'The house stays locked until Supabase is connected.'),
            const SizedBox(height: 22),
            Text('Supabase configuration required', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Text(message, style: const TextStyle(color: AppColors.textMuted, height: 1.4)),
            const SizedBox(height: 16),
            const AppCard(
              child: Column(
                children: [
                  _SetupStep(number: '1', text: 'Create a Supabase project and enable Email sign-in.'),
                  _SetupStep(number: '2', text: 'Run supabase/schema.sql in the SQL editor.'),
                  _SetupStep(number: '3', text: 'Put the project URL and anon key in lib/supabase_options.dart, or pass SUPABASE_URL and SUPABASE_ANON_KEY when building.'),
                  _SetupStep(number: '4', text: 'Rebuild and install the app. The copy already on the phone will not pick up a new file by itself.'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SetupStep extends StatelessWidget {
  const _SetupStep({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(number, style: const TextStyle(color: AppColors.accentSoft, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(height: 1.35))),
        ],
      ),
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrandLogo(size: 96),
            SizedBox(height: 18),
            Text('My Home', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            SizedBox(height: 16),
            SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.4)),
          ],
        ),
      ),
    );
  }
}

class AccessErrorScreen extends ConsumerWidget {
  const AccessErrorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = ref.watch(accessProvider).error;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ErrorState(
                message: error == null ? 'Your home access could not be loaded.' : messageFromObject(error),
                onRetry: () => ref.invalidate(accessProvider),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => ref.read(authServiceProvider).signOut(),
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _info = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _info.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final credentials = await ref.read(homeServiceProvider).createHome(
            name: _name.text.trim(),
            info: _info.text.trim(),
          );
      await ref.read(homeSelectionProvider.notifier).select(credentials.homeId);
      ref.read(provisionHoldProvider.notifier).remember(credentials);
      if (!mounted) return;
      context.go('/provision', extra: credentials);
    } catch (error) {
      if (mounted) setState(() => _error = messageFromObject(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Set up a home'),
        actions: [
          TextButton(
            onPressed: () => ref.read(authServiceProvider).signOut(),
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const BrandHeader(logoSize: 72, subtitle: 'Create the home you own. Guests enter when you open the door.'),
          const SizedBox(height: 16),
          if (_error != null) ...[
            InfoBanner(message: _error!, tone: StatusTone.bad),
            const SizedBox(height: 12),
          ],
          AppCard(
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Home name'),
                    validator: (value) => (value == null || value.trim().length < 2) ? 'Enter a home name.' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _info,
                    decoration: const InputDecoration(labelText: 'Home information'),
                    maxLength: 300,
                  ),
                  const SizedBox(height: 8),
                  BusyButton(label: 'Create home', busy: _busy, onPressed: _create),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ProvisionScreen extends ConsumerWidget {
  const ProvisionScreen({required this.credentials, super.key});

  final ProvisionCredentials? credentials;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = credentials ?? ref.watch(provisionHoldProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Controller credentials')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (data == null || data.deviceKey.isEmpty)
            const EmptyState(
              title: 'Key unavailable',
              message: 'The device key is shown only when a home is created or the key is rotated. Generate a new key from device settings if this one was not saved.',
            )
          else ...[
            const InfoBanner(
              message: 'Copy this key into the Pico W config.py file now. It is not stored for display again, and it is not included in invitation QR codes.',
            ),
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                children: [
                  KeyValueRow(label: 'Home', value: data.homeName),
                  KeyValueRow(label: 'Home ID', value: data.homeId),
                  KeyValueRow(label: 'Device ID', value: data.deviceId),
                  KeyValueRow(label: 'Sync URL', value: data.syncUrl),
                  KeyValueRow(label: 'Supabase anon key', value: SupabaseOptions.anonKey),
                  const SizedBox(height: 8),
                  SelectableText(data.deviceKey, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: data.deviceKey));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Device key copied.')),
                      );
                    },
                    child: const Text('Copy device key'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Put the sync URL, home ID, device ID, device key, and Supabase anon key in the Pico W config.py file. The controller stays offline until those values match.',
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(onPressed: () => context.go('/home'), child: const Text('Continue to the home')),
        ],
      ),
    );
  }
}
