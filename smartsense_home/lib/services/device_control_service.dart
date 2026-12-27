import '../models/home_models.dart';
import 'hardware/hardware_communication_service.dart';

class DeviceControlService {
  DeviceControlService(this._hardware);

  final HardwareCommunicationService _hardware;

  Future<String> setFan({
    required String homeId,
    required bool on,
    required int speed,
  }) {
    final level = on ? speed.clamp(1, 100).toInt() : 0;
    return _hardware.sendCommand(
      homeId: homeId,
      type: 'fan_set',
      payload: {'state': on ? 'on' : 'off', 'speed': level},
    );
  }

  Future<String> setLed({
    required String homeId,
    required bool on,
    required int brightness,
  }) {
    final level = on ? brightness.clamp(1, 100).toInt() : 0;
    return _hardware.sendCommand(
      homeId: homeId,
      type: 'led_set',
      payload: {'state': on ? 'on' : 'off', 'brightness': level},
    );
  }

  Future<String> setBuzzer({required String homeId, required bool on}) {
    return _hardware.sendCommand(
      homeId: homeId,
      type: 'buzzer_set',
      payload: {'state': on ? 'on' : 'off'},
    );
  }

  Future<String> openDoor({required String homeId}) {
    return _hardware.sendCommand(
      homeId: homeId,
      type: 'door_open',
      payload: const {},
    );
  }

  Future<String> closeDoor({required String homeId}) {
    return _hardware.sendCommand(
      homeId: homeId,
      type: 'door_close',
      payload: const {},
    );
  }

  Stream<DeviceCommand?> watchCommand({
    required String homeId,
    required String commandId,
  }) {
    return _hardware.watchCommand(homeId: homeId, commandId: commandId);
  }
}
