import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../bootstrap/supabase_bootstrap.dart';
import '../core/constants/app_constants.dart';
import '../core/utils/permissions.dart';
import '../models/account_user.dart';
import '../models/automation_config.dart';
import '../models/history_sample.dart';
import '../models/home_models.dart';
import '../models/telemetry.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/automation_service.dart';
import '../services/backend_functions.dart';
import '../services/device_control_service.dart';
import '../services/door_service.dart';
import '../services/hardware/hardware_communication_service.dart';
import '../services/hardware/supabase_hardware_channel.dart';
import '../services/home_service.dart';
import '../services/invitation_service.dart';
import '../services/sensor_service.dart';

final bootstrapProvider = Provider<BootstrapState>((ref) {
  throw UnimplementedError('Bootstrap state must be provided at startup.');
});

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('Shared preferences must be provided at startup.');
});

final supabaseClientProvider = Provider<SupabaseClient>((ref) {
  if (!ref.watch(bootstrapProvider).isReady) {
    throw StateError('Supabase is not configured.');
  }
  return Supabase.instance.client;
});

final backendFunctionsProvider = Provider<BackendFunctions>((ref) {
  return BackendFunctions(ref.watch(supabaseClientProvider));
});

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService(ref.watch(supabaseClientProvider));
});

final hardwareProvider = Provider<HardwareCommunicationService>((ref) {
  return SupabaseHardwareChannel(ref.watch(supabaseClientProvider), ref.watch(backendFunctionsProvider));
});

final sensorServiceProvider = Provider<SensorService>((ref) {
  return SensorService(ref.watch(hardwareProvider));
});

final deviceControlServiceProvider = Provider<DeviceControlService>((ref) {
  return DeviceControlService(ref.watch(hardwareProvider));
});

final automationServiceProvider = Provider<AutomationService>((ref) {
  return AutomationService(ref.watch(supabaseClientProvider), ref.watch(backendFunctionsProvider));
});

final homeServiceProvider = Provider<HomeService>((ref) {
  return HomeService(ref.watch(supabaseClientProvider), ref.watch(backendFunctionsProvider));
});

final invitationServiceProvider = Provider<InvitationService>((ref) {
  return InvitationService(ref.watch(backendFunctionsProvider));
});

final analyticsServiceProvider = Provider<AnalyticsService>((ref) {
  return AnalyticsService(ref.watch(supabaseClientProvider));
});

final doorServiceProvider = Provider<DoorService>((ref) {
  return DoorService(ref.watch(backendFunctionsProvider));
});

final authStateProvider = StreamProvider<AccountUser?>((ref) {
  if (!ref.watch(bootstrapProvider).isReady) return Stream<AccountUser?>.value(null);
  return ref.watch(authServiceProvider).authStateChanges();
});

final profileSyncProvider = Provider<void>((ref) {
  if (!ref.watch(bootstrapProvider).isReady) return;

  Future<void> sync(AccountUser? user) async {
    if (user == null) return;
    try {
      await ref.read(authServiceProvider).ensureProfile(null);
    } catch (_) {
      // The signed-in session stays valid. Screens that read the profile show the failure.
    }
  }

  ref.listen(authStateProvider, (previous, next) => sync(next.value));
  sync(ref.read(authStateProvider).value);
});

final profileProvider = StreamProvider<UserProfile?>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null || !ref.watch(bootstrapProvider).isReady) {
    return Stream<UserProfile?>.value(null);
  }
  return ref.watch(authServiceProvider).watchProfile(user.uid);
});

final accessProvider = StreamProvider<UserAccess>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null || !ref.watch(bootstrapProvider).isReady) {
    return Stream<UserAccess>.value(UserAccess.empty);
  }
  return ref.watch(homeServiceProvider).watchAccess(user.uid);
});

class HomeSelection extends Notifier<String?> {
  @override
  String? build() => ref.read(sharedPreferencesProvider).getString(AppConstants.activeHomeIdKey);

  Future<void> select(String homeId) async {
    state = homeId;
    await ref.read(sharedPreferencesProvider).setString(AppConstants.activeHomeIdKey, homeId);
  }
}

final homeSelectionProvider = NotifierProvider<HomeSelection, String?>(HomeSelection.new);

class ProvisionHold extends Notifier<ProvisionCredentials?> {
  @override
  ProvisionCredentials? build() => null;

  void remember(ProvisionCredentials credentials) => state = credentials;
}

final provisionHoldProvider = NotifierProvider<ProvisionHold, ProvisionCredentials?>(ProvisionHold.new);

class ActiveHome {
  const ActiveHome({
    required this.homeId,
    required this.name,
    required this.summary,
    required this.deviceId,
  });

  final String homeId;
  final String name;
  final HomeSummary summary;
  final String? deviceId;

  HomeRole get role => summary.role;

  bool get canControlAppliances => summary.allowsApplianceControl;

  bool get canOpenDoor => summary.allowsDoorOpen;
}

final activeHomeProvider = Provider<ActiveHome?>((ref) {
  final access = ref.watch(accessProvider).value;
  if (access == null) return null;
  final homes = access.activeHomes;
  if (homes.isEmpty) return null;
  final selected = ref.watch(homeSelectionProvider);
  HomeSummary? match;
  for (final home in homes) {
    if (home.homeId == selected) {
      match = home;
      break;
    }
  }
  final home = match ?? homes.first;
  return ActiveHome(
    homeId: home.homeId,
    name: home.name,
    summary: home,
    deviceId: home.deviceId,
  );
});

final homeDetailsProvider = StreamProvider<HomeDetails?>((ref) {
  final home = ref.watch(activeHomeProvider);
  if (home == null) return Stream<HomeDetails?>.value(null);
  return ref.watch(homeServiceProvider).watchHome(home.homeId);
});

final deviceRecordProvider = StreamProvider<DeviceRecord?>((ref) {
  final home = ref.watch(activeHomeProvider);
  final deviceId = home?.deviceId;
  if (home == null || deviceId == null || deviceId.isEmpty) {
    return Stream<DeviceRecord?>.value(null);
  }
  return ref.watch(homeServiceProvider).watchDevice(home.homeId, deviceId);
});

final clockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream<DateTime>.periodic(const Duration(seconds: 5), (_) => DateTime.now());
});

final liveTelemetryProvider = StreamProvider<TelemetrySnapshot>((ref) {
  final home = ref.watch(activeHomeProvider);
  final deviceId = home?.deviceId;
  if (home == null || deviceId == null || deviceId.isEmpty) {
    return Stream<TelemetrySnapshot>.value(
      const TelemetrySnapshot(telemetry: null, confirmedByServer: true),
    );
  }
  return ref.watch(sensorServiceProvider).watchLive(homeId: home.homeId, deviceId: deviceId);
});

final automationConfigProvider = StreamProvider<AutomationConfig?>((ref) {
  final home = ref.watch(activeHomeProvider);
  if (home == null) return Stream<AutomationConfig?>.value(null);
  return ref.watch(automationServiceProvider).watch(home.homeId);
});

final membersProvider = StreamProvider<List<HomeMember>>((ref) {
  final home = ref.watch(activeHomeProvider);
  if (home == null) return Stream<List<HomeMember>>.value(const []);
  return ref.watch(homeServiceProvider).watchMembers(home.homeId);
});

final doorLogProvider = StreamProvider<List<DoorLogEntry>>((ref) {
  final home = ref.watch(activeHomeProvider);
  if (home == null) return Stream<List<DoorLogEntry>>.value(const []);
  return ref.watch(homeServiceProvider).watchDoorLog(home.homeId);
});

final invitationsProvider = StreamProvider<List<HomeInvitation>>((ref) {
  final home = ref.watch(activeHomeProvider);
  if (home == null) return Stream<List<HomeInvitation>>.value(const []);
  return ref.watch(homeServiceProvider).watchInvitations(home.homeId);
});

class HistoryRangeSelection extends Notifier<HistoryRange> {
  @override
  HistoryRange build() => HistoryRange.hour;

  void select(HistoryRange range) => state = range;
}

final historyRangeProvider = NotifierProvider<HistoryRangeSelection, HistoryRange>(
  HistoryRangeSelection.new,
);

final dayHistoryProvider = FutureProvider<List<HistorySample>>((ref) {
  final home = ref.watch(activeHomeProvider);
  if (home == null) return Future<List<HistorySample>>.value(const <HistorySample>[]);
  return ref.watch(analyticsServiceProvider).load(homeId: home.homeId, range: HistoryRange.day);
});

final historyProvider = FutureProvider<List<HistorySample>>((ref) {
  final home = ref.watch(activeHomeProvider);
  final range = ref.watch(historyRangeProvider);
  if (home == null) return Future.value(const <HistorySample>[]);
  return ref.watch(analyticsServiceProvider).load(homeId: home.homeId, range: range);
});

final invitationPreviewProvider = FutureProvider.autoDispose.family<InvitationPreview, String>((ref, token) {
  return ref.watch(invitationServiceProvider).preview(token);
});
