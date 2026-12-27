import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/permissions.dart';
import '../../providers/app_providers.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/common.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(activeHomeProvider);
    final profile = ref.watch(profileProvider).value;
    final role = home?.role;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          AppCard(
            child: Row(
              children: [
                const BrandLogo(size: 56),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(AppConstants.appName, style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 2),
                      Text(profile?.email ?? 'Not signed in', style: const TextStyle(color: AppColors.textMuted)),
                      if (role != null)
                        Text(role.label, style: const TextStyle(color: AppColors.accentSoft, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('Profile'),
            subtitle: Text(profile?.email ?? 'Account'),
            onTap: () => context.push('/profile'),
          ),
          ListTile(
            leading: const Icon(Icons.home_outlined),
            title: const Text('Home'),
            subtitle: Text(home == null ? 'No home selected' : '${home.name} · ${role?.label ?? ''}'),
            onTap: () => context.push('/home-settings'),
          ),
          ListTile(
            leading: const Icon(Icons.meeting_room_outlined),
            title: const Text('Door log'),
            subtitle: const Text('Opens and closes from the app, keypad, or controller'),
            onTap: () => context.push('/door-log'),
          ),
          ListTile(
            leading: const Icon(Icons.developer_board),
            title: const Text('Controller'),
            subtitle: const Text('Raspberry Pi Pico W and backend status'),
            onTap: () => context.push('/device'),
          ),
          if (role?.canSetDoorCode == true)
            ListTile(
              leading: const Icon(Icons.pin_outlined),
              title: const Text('Door code'),
              subtitle: const Text('4-digit code checked by the Pico W keypad'),
              onTap: () => context.push('/door'),
            ),
          ListTile(
            leading: const Icon(Icons.auto_mode),
            title: const Text('Automation'),
            subtitle: Text(role?.canConfigureAutomation == true ? 'Thresholds and operating mode' : 'View reported rules'),
            onTap: () => context.push('/automation'),
          ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Notifications'),
            onTap: () => context.push('/notifications'),
          ),
          const Divider(color: AppColors.line),
          ListTile(
            leading: const Icon(Icons.logout, color: AppColors.danger),
            title: const Text('Sign out'),
            onTap: () => ref.read(authServiceProvider).signOut(),
          ),
        ],
      ),
    );
  }
}
