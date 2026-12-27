import '../core/utils/permissions.dart';
import 'telemetry.dart';

class NotificationPrefs {
  const NotificationPrefs({
    required this.gasAlerts,
    required this.motionAlerts,
    required this.offlineAlerts,
    required this.automationAlerts,
  });

  final bool gasAlerts;
  final bool motionAlerts;
  final bool offlineAlerts;
  final bool automationAlerts;

  static const defaults = NotificationPrefs(
    gasAlerts: true,
    motionAlerts: false,
    offlineAlerts: true,
    automationAlerts: false,
  );

  Map<String, dynamic> toMap() {
    return {
      'gasAlerts': gasAlerts,
      'motionAlerts': motionAlerts,
      'offlineAlerts': offlineAlerts,
      'automationAlerts': automationAlerts,
    };
  }

  factory NotificationPrefs.fromMap(Object? value) {
    final map = mapOf(value);
    bool flag(String key, bool fallback) => map[key] is bool ? map[key] as bool : fallback;
    return NotificationPrefs(
      gasAlerts: flag('gasAlerts', true),
      motionAlerts: flag('motionAlerts', false),
      offlineAlerts: flag('offlineAlerts', true),
      automationAlerts: flag('automationAlerts', false),
    );
  }

  NotificationPrefs copyWith({
    bool? gasAlerts,
    bool? motionAlerts,
    bool? offlineAlerts,
    bool? automationAlerts,
  }) {
    return NotificationPrefs(
      gasAlerts: gasAlerts ?? this.gasAlerts,
      motionAlerts: motionAlerts ?? this.motionAlerts,
      offlineAlerts: offlineAlerts ?? this.offlineAlerts,
      automationAlerts: automationAlerts ?? this.automationAlerts,
    );
  }
}

class UserProfile {
  const UserProfile({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.notificationPrefs,
  });

  final String uid;
  final String email;
  final String displayName;
  final NotificationPrefs notificationPrefs;

  factory UserProfile.fromMap(String uid, Map<String, dynamic> map) {
    return UserProfile(
      uid: uid,
      email: map['email'] is String ? map['email'] as String : '',
      displayName: map['displayName'] is String ? map['displayName'] as String : '',
      notificationPrefs: NotificationPrefs.fromMap(map['notificationPrefs']),
    );
  }
}

class HomeSummary {
  const HomeSummary({
    required this.homeId,
    required this.name,
    required this.role,
    required this.status,
    required this.deviceId,
    this.canControl = false,
    this.canOpenDoor = false,
    this.accessUntil,
  });

  final String homeId;
  final String name;
  final HomeRole role;
  final String status;
  final String? deviceId;
  final bool canControl;
  final bool canOpenDoor;
  final DateTime? accessUntil;

  bool get allowsApplianceControl => role.canControlAppliances || (role == HomeRole.guest && canControl);

  bool get allowsDoorOpen => role.canOpenDoor;

  factory HomeSummary.fromMap(Map<String, dynamic> map) {
    return HomeSummary(
      homeId: map['homeId'] is String ? map['homeId'] as String : '',
      name: map['name'] is String ? map['name'] as String : 'Home',
      role: parseHomeRole(map['role']),
      status: map['status'] is String ? map['status'] as String : 'revoked',
      deviceId: map['deviceId'] is String ? map['deviceId'] as String : null,
    );
  }
}

class UserAccess {
  const UserAccess(this.homes);

  final List<HomeSummary> homes;

  static const empty = UserAccess(<HomeSummary>[]);

  List<HomeSummary> get activeHomes {
    final now = DateTime.now();
    return homes.where((home) {
      if (home.status != 'active' || home.homeId.isEmpty) return false;
      final until = home.accessUntil;
      return until == null || until.isAfter(now);
    }).toList();
  }
}

class HomeDetails {
  const HomeDetails({
    required this.id,
    required this.name,
    required this.info,
    required this.ownerId,
    required this.deviceId,
  });

  final String id;
  final String name;
  final String info;
  final String ownerId;
  final String? deviceId;

  factory HomeDetails.fromMap(String id, Map<String, dynamic> map) {
    return HomeDetails(
      id: id,
      name: map['name'] is String ? map['name'] as String : 'Home',
      info: map['info'] is String ? map['info'] as String : '',
      ownerId: map['ownerId'] is String ? map['ownerId'] as String : '',
      deviceId: map['deviceId'] is String ? map['deviceId'] as String : null,
    );
  }
}

class DeviceRecord {
  const DeviceRecord({
    required this.deviceId,
    required this.name,
    required this.syncUrl,
    required this.firmware,
    required this.lastSeen,
    required this.wifiConnected,
    required this.rssi,
  });

  final String deviceId;
  final String name;
  final String? syncUrl;
  final String? firmware;
  final DateTime? lastSeen;
  final bool? wifiConnected;
  final int? rssi;

  factory DeviceRecord.fromMap(String id, Map<String, dynamic> map) {
    final wifi = mapOf(map['wifi']);
    return DeviceRecord(
      deviceId: id,
      name: map['name'] is String ? map['name'] as String : 'Raspberry Pi Pico W',
      syncUrl: map['syncUrl'] is String ? map['syncUrl'] as String : null,
      firmware: map['firmware'] is String ? map['firmware'] as String : null,
      lastSeen: dateTimeFrom(map['lastSeen']),
      wifiConnected: wifi['connected'] is bool ? wifi['connected'] as bool : null,
      rssi: finiteInt(wifi['rssi'], min: -120, max: 0),
    );
  }
}

class HomeMember {
  const HomeMember({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.role,
    required this.status,
    required this.joinedAt,
    this.canControl = false,
    this.canOpenDoor = false,
    this.accessUntil,
  });

  final String uid;
  final String email;
  final String displayName;
  final HomeRole role;
  final String status;
  final DateTime? joinedAt;
  final bool canControl;
  final bool canOpenDoor;
  final DateTime? accessUntil;

  factory HomeMember.fromMap(String id, Map<String, dynamic> map) {
    return HomeMember(
      uid: id,
      email: map['email'] is String ? map['email'] as String : '',
      displayName: map['displayName'] is String ? map['displayName'] as String : 'User',
      role: parseHomeRole(map['role']),
      status: map['status'] is String ? map['status'] as String : 'revoked',
      joinedAt: dateTimeFrom(map['joinedAt']),
    );
  }
}

class HomeInvitation {
  const HomeInvitation({
    required this.id,
    required this.role,
    required this.status,
    required this.createdByName,
    required this.expiresAt,
    required this.createdAt,
  });

  final String id;
  final HomeRole role;
  final String status;
  final String createdByName;
  final DateTime? expiresAt;
  final DateTime? createdAt;

  bool get expiredByClock {
    final expiry = expiresAt;
    return status == 'pending' && expiry != null && expiry.isBefore(DateTime.now());
  }

  String get displayStatus => expiredByClock ? 'expired' : status;

  factory HomeInvitation.fromMap(String id, Map<String, dynamic> map) {
    return HomeInvitation(
      id: id,
      role: parseHomeRole(map['role']),
      status: map['status'] is String ? map['status'] as String : 'invalid',
      createdByName: map['createdByName'] is String ? map['createdByName'] as String : 'Owner',
      expiresAt: dateTimeFrom(map['expiresAt']),
      createdAt: dateTimeFrom(map['createdAt']),
    );
  }
}

class InvitationPreview {
  const InvitationPreview({
    required this.homeName,
    required this.role,
    required this.invitedBy,
    required this.expiresAt,
    required this.status,
  });

  final String homeName;
  final HomeRole role;
  final String invitedBy;
  final DateTime? expiresAt;
  final String status;

  factory InvitationPreview.fromMap(Map<String, dynamic> map) {
    return InvitationPreview(
      homeName: map['homeName'] is String ? map['homeName'] as String : 'Smart home',
      role: parseHomeRole(map['role']),
      invitedBy: map['invitedBy'] is String ? map['invitedBy'] as String : 'Owner',
      expiresAt: dateTimeFrom(map['expiresAt']),
      status: map['status'] is String ? map['status'] as String : 'pending',
    );
  }
}

class IssuedInvitation {
  const IssuedInvitation({
    required this.invitationId,
    required this.qrPayload,
    required this.role,
    required this.homeName,
    required this.expiresAt,
  });

  final String invitationId;
  final String qrPayload;
  final HomeRole role;
  final String homeName;
  final DateTime? expiresAt;

  factory IssuedInvitation.fromMap(Map<String, dynamic> map) {
    return IssuedInvitation(
      invitationId: map['invitationId']?.toString() ?? '',
      qrPayload: map['qrPayload'] is String ? map['qrPayload'] as String : '',
      role: parseHomeRole(map['role']),
      homeName: map['homeName'] is String ? map['homeName'] as String : 'Smart home',
      expiresAt: dateTimeFrom(map['expiresAt']),
    );
  }
}

class DoorLogEntry {
  const DoorLogEntry({
    required this.id,
    required this.action,
    required this.source,
    required this.actorName,
    required this.createdAt,
  });

  final String id;
  final String action;
  final String source;
  final String actorName;
  final DateTime? createdAt;
}

class DeviceCommand {
  const DeviceCommand({
    required this.id,
    required this.type,
    required this.status,
    required this.detail,
    required this.createdAt,
    required this.resolvedAt,
  });

  final String id;
  final String type;
  final String status;
  final String? detail;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  factory DeviceCommand.fromMap(String id, Map<String, dynamic> map) {
    return DeviceCommand(
      id: id,
      type: map['type'] is String ? map['type'] as String : '',
      status: map['status'] is String ? map['status'] as String : 'pending',
      detail: map['detail'] is String ? map['detail'] as String : null,
      createdAt: dateTimeFrom(map['createdAt']),
      resolvedAt: dateTimeFrom(map['resolvedAt']),
    );
  }
}

class ProvisionCredentials {
  const ProvisionCredentials({
    required this.homeId,
    required this.homeName,
    required this.deviceId,
    required this.deviceKey,
    required this.syncUrl,
  });

  final String homeId;
  final String homeName;
  final String deviceId;
  final String deviceKey;
  final String syncUrl;

  factory ProvisionCredentials.fromMap(Map<String, dynamic> map) {
    return ProvisionCredentials(
      homeId: map['homeId']?.toString() ?? '',
      homeName: map['homeName'] is String ? map['homeName'] as String : 'Smart home',
      deviceId: map['deviceId']?.toString() ?? '',
      deviceKey: map['deviceKey'] is String ? map['deviceKey'] as String : '',
      syncUrl: map['syncUrl'] is String ? map['syncUrl'] as String : '',
    );
  }
}
