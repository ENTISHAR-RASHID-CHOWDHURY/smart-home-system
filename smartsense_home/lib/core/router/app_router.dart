import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/home_models.dart';
import '../../providers/app_providers.dart';
import '../../screens/analytics/analytics_screen.dart';
import '../../screens/auth/auth_screens.dart';
import '../../screens/controls/controls_screen.dart';
import '../../screens/home/dashboard_screen.dart';
import '../../screens/invitations/invitation_screens.dart';
import '../../screens/report/report_screen.dart';
import '../../screens/sensors/sensors_screen.dart';
import '../../screens/settings/account_screens.dart';
import '../../screens/settings/automation_screen.dart';
import '../../screens/settings/door_log_screen.dart';
import '../../screens/settings/door_screen.dart';
import '../../screens/settings/people_screen.dart';
import '../../screens/settings/settings_screen.dart';
import '../../screens/setup/setup_screens.dart';
import '../../screens/shell/main_shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) => _redirect(ref, state.matchedLocation),
    routes: [
      GoRoute(
        path: '/setup',
        builder: (context, state) => BackendSetupScreen(
          message: ref.read(bootstrapProvider).message ?? 'Supabase is not configured.',
        ),
      ),
      GoRoute(path: '/splash', builder: (context, state) => const SplashScreen()),
      GoRoute(path: '/access-error', builder: (context, state) => const AccessErrorScreen()),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(path: '/register', builder: (context, state) => const RegisterScreen()),
      GoRoute(path: '/forgot-password', builder: (context, state) => const ForgotPasswordScreen()),
      GoRoute(path: '/welcome', builder: (context, state) => const WelcomeScreen()),
      GoRoute(
        path: '/provision',
        builder: (context, state) => ProvisionScreen(
          credentials: state.extra is ProvisionCredentials ? state.extra as ProvisionCredentials : null,
        ),
      ),
      GoRoute(path: '/scan', builder: (context, state) => const ScanInvitationScreen()),
      GoRoute(
        path: '/invite',
        builder: (context, state) => ReviewInvitationScreen(token: state.uri.queryParameters['t'] ?? ''),
      ),
      GoRoute(path: '/profile', builder: (context, state) => const ProfileScreen()),
      GoRoute(path: '/home-settings', builder: (context, state) => const HomeSettingsScreen()),
      GoRoute(path: '/device', builder: (context, state) => const DeviceSettingsScreen()),
      GoRoute(path: '/automation', builder: (context, state) => const AutomationScreen()),
      GoRoute(path: '/door', builder: (context, state) => const DoorCodeScreen()),
      GoRoute(path: '/door-log', builder: (context, state) => const DoorLogScreen()),
      GoRoute(path: '/notifications', builder: (context, state) => const NotificationSettingsScreen()),
      GoRoute(path: '/users', builder: (context, state) => const PeopleScreen()),
      GoRoute(path: '/invite-new', builder: (context, state) => const CreateInvitationScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => MainShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/home', builder: (context, state) => const DashboardScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/sensors', builder: (context, state) => const SensorsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/report', builder: (context, state) => const ReportScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/controls', builder: (context, state) => const ControlsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/analytics', builder: (context, state) => const AnalyticsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/settings', builder: (context, state) => const SettingsScreen())]),
        ],
      ),
    ],
  );
});

class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    ref.listen(bootstrapProvider, (previous, next) => notifyListeners());
    ref.listen(authStateProvider, (previous, next) => notifyListeners());
    ref.listen(accessProvider, (previous, next) => notifyListeners());
  }
}

String? _redirect(Ref ref, String location) {
  final bootstrap = ref.read(bootstrapProvider);
  const authRoutes = {'/login', '/register', '/forgot-password'};
  const openWhenSignedIn = {'/welcome', '/provision'};
  const hiddenGuestRoutes = {'/scan', '/invite', '/invite-new', '/users'};
  if (!bootstrap.isReady) return location == '/setup' ? null : '/setup';

  final auth = ref.read(authStateProvider);
  final access = ref.read(accessProvider);
  final waitingForAuth = auth.isLoading && !auth.hasValue;
  final waitingForAccess = auth.value != null && access.isLoading && !access.hasValue;
  if (waitingForAuth || waitingForAccess) {
    return location == '/splash' ? null : '/splash';
  }
  if (auth.value == null) return authRoutes.contains(location) ? null : '/login';
  if (access.hasError) return location == '/access-error' ? null : '/access-error';

  final hasHome = access.value?.activeHomes.isNotEmpty == true;
  if (hiddenGuestRoutes.contains(location)) {
    return hasHome ? '/settings' : '/welcome';
  }
  if (!hasHome) {
    if (openWhenSignedIn.contains(location)) return null;
    return '/welcome';
  }
  if (authRoutes.contains(location) || location == '/splash' || location == '/setup' || location == '/welcome') {
    return '/home';
  }
  return null;
}
