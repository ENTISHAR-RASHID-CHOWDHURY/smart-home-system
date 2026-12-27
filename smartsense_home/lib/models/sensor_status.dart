enum SensorStatus { online, offline, error, notInstalled, uncalibrated, unknown }

SensorStatus parseSensorStatus(Object? value) {
  switch (value) {
    case 'online':
      return SensorStatus.online;
    case 'offline':
      return SensorStatus.offline;
    case 'error':
      return SensorStatus.error;
    case 'not_installed':
      return SensorStatus.notInstalled;
    case 'uncalibrated':
      return SensorStatus.uncalibrated;
    default:
      return SensorStatus.unknown;
  }
}

String sensorStatusLabel(SensorStatus status) {
  switch (status) {
    case SensorStatus.online:
      return 'Online';
    case SensorStatus.offline:
      return 'Offline';
    case SensorStatus.error:
      return 'Error';
    case SensorStatus.notInstalled:
      return 'Not installed';
    case SensorStatus.uncalibrated:
      return 'Uncalibrated';
    case SensorStatus.unknown:
      return 'Unavailable';
  }
}

SensorStatus effectiveStatus(SensorStatus status, bool hasMeasurement) {
  if (status == SensorStatus.online && !hasMeasurement) return SensorStatus.error;
  return status;
}
