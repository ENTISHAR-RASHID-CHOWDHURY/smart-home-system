import '../models/telemetry.dart';
import 'hardware/hardware_communication_service.dart';

class SensorService {
  SensorService(this._hardware);

  final HardwareCommunicationService _hardware;

  Stream<TelemetrySnapshot> watchLive({
    required String homeId,
    required String deviceId,
  }) {
    return _hardware.watchLive(homeId: homeId, deviceId: deviceId);
  }
}
