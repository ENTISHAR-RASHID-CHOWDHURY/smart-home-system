import '../../models/home_models.dart';
import '../../models/telemetry.dart';

/// Boundary between the app and the controller link.
///
/// The current implementation reads Supabase rows written by device_sync.
/// This interface has no simulated readings or devices.
abstract class HardwareCommunicationService {
  Stream<TelemetrySnapshot> watchLive({
    required String homeId,
    required String deviceId,
  });

  Future<String> sendCommand({
    required String homeId,
    required String type,
    required Map<String, dynamic> payload,
  });

  Stream<DeviceCommand?> watchCommand({
    required String homeId,
    required String commandId,
  });
}
