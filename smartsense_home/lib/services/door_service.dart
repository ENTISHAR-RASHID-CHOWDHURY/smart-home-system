import 'backend_functions.dart';

class DoorPinStatus {
  const DoorPinStatus({required this.isSet, required this.version});

  final bool isSet;
  final int version;
}

class DoorService {
  DoorService(this._functions);

  final BackendFunctions _functions;

  Future<DoorPinStatus> status(String homeId) async {
    final result = await _functions.call('door_pin_status', {'p_home': homeId});
    return DoorPinStatus(
      isSet: result['set'] == true,
      version: result['version'] is num ? (result['version'] as num).toInt() : 0,
    );
  }

  Future<int> setPin(String homeId, String pin) async {
    final result = await _functions.call('set_door_pin', {'p_home': homeId, 'p_pin': pin});
    final version = result['version'];
    if (version is num) return version.toInt();
    return 0;
  }
}
