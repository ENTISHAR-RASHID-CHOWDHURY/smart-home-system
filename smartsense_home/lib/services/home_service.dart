import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/utils/permissions.dart';
import '../models/home_models.dart';
import '../models/telemetry.dart';
import '../supabase_options.dart';
import 'backend_functions.dart';

class HomeService {
  HomeService(this._client, this._functions);

  final SupabaseClient _client;
  final BackendFunctions _functions;

  Stream<UserAccess> watchAccess(String uid) async* {
    yield await _loadAccess(uid);
    await for (final _ in _client.from('home_members').stream(primaryKey: ['home_id', 'user_id']).eq('user_id', uid)) {
      yield await _loadAccess(uid);
    }
  }

  Future<UserAccess> _loadAccess(String uid) async {
    List rows;
    try {
      rows = await _client
          .from('home_members')
          .select('role, status, home_id, can_control, can_open_door, access_until, homes(name, device_id)')
          .eq('user_id', uid);
    } catch (_) {
      rows = await _client
          .from('home_members')
          .select('role, status, home_id, homes(name, device_id)')
          .eq('user_id', uid);
    }
    final homes = <HomeSummary>[];
    for (final row in rows) {
      final home = row['homes'];
      final homeMap = home is Map ? home : const {};
      homes.add(HomeSummary(
        homeId: row['home_id']?.toString() ?? '',
        name: homeMap['name'] is String ? homeMap['name'] as String : 'Home',
        role: parseHomeRole(row['role']),
        status: row['status'] is String ? row['status'] as String : 'revoked',
        deviceId: homeMap['device_id'] is String ? homeMap['device_id'] as String : null,
        canControl: row['can_control'] == true,
        canOpenDoor: row['can_open_door'] == true,
        accessUntil: dateTimeFrom(row['access_until']),
      ));
    }
    return UserAccess(homes);
  }

  Stream<HomeDetails?> watchHome(String homeId) {
    return _client.from('homes').stream(primaryKey: ['id']).eq('id', homeId).map((rows) {
      if (rows.isEmpty) return null;
      final row = rows.first;
      return HomeDetails(
        id: homeId,
        name: row['name'] is String ? row['name'] as String : 'Home',
        info: row['info'] is String ? row['info'] as String : '',
        ownerId: row['owner_id']?.toString() ?? '',
        deviceId: row['device_id'] is String ? row['device_id'] as String : null,
      );
    });
  }

  Stream<DeviceRecord?> watchDevice(String homeId, String deviceId) {
    return _client
        .from('devices')
        .stream(primaryKey: ['home_id', 'device_id'])
        .eq('home_id', homeId)
        .map((rows) {
      final matches = rows.where((row) => row['device_id'] == deviceId);
      if (matches.isEmpty) return null;
      final row = matches.first;
      final wifi = row['wifi'] is Map ? Map<String, dynamic>.from(row['wifi'] as Map) : const <String, dynamic>{};
      return DeviceRecord(
        deviceId: deviceId,
        name: row['name'] is String ? row['name'] as String : 'Raspberry Pi Pico W',
        syncUrl: SupabaseOptions.deviceSyncUrl,
        firmware: row['firmware'] is String ? row['firmware'] as String : null,
        lastSeen: dateTimeFrom(row['last_seen']),
        wifiConnected: wifi['connected'] is bool ? wifi['connected'] as bool : null,
        rssi: finiteInt(wifi['rssi'], min: -120, max: 0),
      );
    });
  }

  Stream<List<HomeMember>> watchMembers(String homeId) {
    return _client.from('home_members').stream(primaryKey: ['home_id', 'user_id']).eq('home_id', homeId).map((rows) {
      final members = rows.map((row) {
        return HomeMember(
          uid: row['user_id']?.toString() ?? '',
          email: row['email'] is String ? row['email'] as String : '',
          displayName: row['display_name'] is String ? row['display_name'] as String : 'User',
          role: parseHomeRole(row['role']),
          status: row['status'] is String ? row['status'] as String : 'revoked',
          joinedAt: dateTimeFrom(row['joined_at']),
          canControl: row['can_control'] == true,
          canOpenDoor: row['can_open_door'] == true,
          accessUntil: dateTimeFrom(row['access_until']),
        );
      }).toList();
      members.sort((a, b) => a.displayName.compareTo(b.displayName));
      return members;
    });
  }

  Stream<List<HomeInvitation>> watchInvitations(String homeId) {
    return _client.from('invitations').stream(primaryKey: ['id']).eq('home_id', homeId).map((rows) {
      final invites = rows.map((row) {
        return HomeInvitation(
          id: row['id']?.toString() ?? '',
          role: parseHomeRole(row['role']),
          status: row['status'] is String ? row['status'] as String : 'invalid',
          createdByName: row['created_by_name'] is String ? row['created_by_name'] as String : 'Owner',
          expiresAt: dateTimeFrom(row['expires_at']),
          createdAt: dateTimeFrom(row['created_at']),
        );
      }).toList();
      invites.sort((a, b) => (b.createdAt ?? DateTime(1970)).compareTo(a.createdAt ?? DateTime(1970)));
      return invites;
    });
  }

  Stream<List<DoorLogEntry>> watchDoorLog(String homeId) async* {
    yield await _loadDoorLog(homeId);
    final updates = Stream<void>.multi((controller) {
      final timer = Stream<void>.periodic(const Duration(seconds: 5)).listen((_) {
        if (!controller.isClosed) controller.add(null);
      });
      final live = _client.from('door_log').stream(primaryKey: ['id']).eq('home_id', homeId).listen(
        (_) {
          if (!controller.isClosed) controller.add(null);
        },
        onError: (_) {},
      );
      controller.onCancel = () async {
        await timer.cancel();
        await live.cancel();
      };
    });
    await for (final _ in updates) {
      yield await _loadDoorLog(homeId);
    }
  }

  Future<List<DoorLogEntry>> _loadDoorLog(String homeId) async {
    final rows = await _client
        .from('door_log')
        .select('id, action, source, actor_name, created_at')
        .eq('home_id', homeId)
        .order('created_at', ascending: false)
        .limit(100);
    return rows.map((row) {
      return DoorLogEntry(
        id: row['id']?.toString() ?? '',
        action: row['action'] is String ? row['action'] as String : 'unknown',
        source: row['source'] is String ? row['source'] as String : 'controller',
        actorName: row['actor_name'] is String ? row['actor_name'] as String : 'Controller',
        createdAt: dateTimeFrom(row['created_at']),
      );
    }).toList();
  }

  Future<ProvisionCredentials> createHome({required String name, required String info}) async {
    final result = await _functions.call('create_home', {'p_name': name, 'p_info': info});
    return _credentials(result);
  }

  Future<void> updateHome({
    required String homeId,
    required String name,
    required String info,
  }) {
    return _functions.call('update_home', {'p_home': homeId, 'p_name': name, 'p_info': info});
  }

  Future<ProvisionCredentials> rotateDeviceKey(String homeId) async {
    final result = await _functions.call('rotate_device_key', {'p_home': homeId});
    return _credentials(result);
  }

  ProvisionCredentials _credentials(Map<String, dynamic> result) {
    final mapped = ProvisionCredentials.fromMap(result);
    return ProvisionCredentials(
      homeId: mapped.homeId,
      homeName: mapped.homeName,
      deviceId: mapped.deviceId,
      deviceKey: mapped.deviceKey,
      syncUrl: mapped.syncUrl.isEmpty ? SupabaseOptions.deviceSyncUrl : mapped.syncUrl,
    );
  }
}
