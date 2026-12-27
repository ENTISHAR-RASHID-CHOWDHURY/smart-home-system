import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_exception.dart';
import '../../models/home_models.dart';
import '../../models/telemetry.dart';

import '../backend_functions.dart';
import 'hardware_communication_service.dart';

class SupabaseHardwareChannel implements HardwareCommunicationService {
  SupabaseHardwareChannel(this._client, this._functions);

  final SupabaseClient _client;
  final BackendFunctions _functions;

  @override
  Stream<TelemetrySnapshot> watchLive({
    required String homeId,
    required String deviceId,
  }) {
    return _client
        .from('device_state')
        .stream(primaryKey: ['home_id', 'device_id'])
        .eq('home_id', homeId)
        .map((rows) {
      final matches = rows.where((row) => row['device_id'] == deviceId);
      if (matches.isEmpty) {
        return const TelemetrySnapshot(telemetry: null, confirmedByServer: true);
      }
      final row = matches.first;
      try {
        final payload = row['payload'] is Map ? Map<String, dynamic>.from(row['payload'] as Map) : <String, dynamic>{};
        payload['receivedAt'] = row['received_at'] ?? payload['receivedAt'];
        payload['deviceId'] = deviceId;
        return TelemetrySnapshot(
          telemetry: DeviceTelemetry.fromMap(payload),
          confirmedByServer: true,
        );
      } catch (_) {
        return const TelemetrySnapshot(
          telemetry: null,
          confirmedByServer: true,
          backendError: 'The latest controller report could not be read.',
        );
      }
    });
  }

  @override
  Future<String> sendCommand({
    required String homeId,
    required String type,
    required Map<String, dynamic> payload,
  }) async {
    final result = await _functions.call('issue_command', {
      'p_home': homeId,
      'p_type': type,
      'p_payload': payload,
    });
    final commandId = result['commandId']?.toString();
    if (commandId == null || commandId.isEmpty) {
      throw const AppException('The backend did not accept the command.');
    }
    return commandId;
  }

  @override
  Stream<DeviceCommand?> watchCommand({
    required String homeId,
    required String commandId,
  }) {
    return _client.from('commands').stream(primaryKey: ['id']).eq('id', commandId).map((rows) {
      if (rows.isEmpty) return null;
      final row = rows.first;
      if (row['home_id']?.toString() != homeId) return null;
      return DeviceCommand(
        id: commandId,
        type: row['type'] is String ? row['type'] as String : '',
        status: row['status'] is String ? row['status'] as String : 'pending',
        detail: row['detail'] is String ? row['detail'] as String : null,
        createdAt: dateTimeFrom(row['created_at']),
        resolvedAt: dateTimeFrom(row['resolved_at']),
      );
    });
  }
}
