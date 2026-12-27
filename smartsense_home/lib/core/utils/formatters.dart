const _months = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String formatNumber(double? value, {int digits = 1}) {
  if (value == null) return '—';
  return value.toStringAsFixed(digits);
}

String formatTimestamp(DateTime? value) {
  if (value == null) return '—';
  final local = value.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  final second = local.second.toString().padLeft(2, '0');
  return '${_months[local.month - 1]} ${local.day}, $hour:$minute:$second';
}

String formatChartTime(DateTime value, {required bool includeDay}) {
  final local = value.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  if (!includeDay) return '$hour:$minute';
  return '${_months[local.month - 1]} ${local.day} $hour:$minute';
}

String formatAge(DateTime? value, DateTime now) {
  if (value == null) return 'No report yet';
  final delta = now.difference(value);
  if (delta.isNegative) return 'Just now';
  if (delta.inSeconds < 10) return 'Just now';
  if (delta.inMinutes < 1) return '${delta.inSeconds}s ago';
  if (delta.inHours < 1) return '${delta.inMinutes} min ago';
  if (delta.inDays < 1) return '${delta.inHours} h ago';
  return '${delta.inDays} d ago';
}

String? invitationTokenFromPayload(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'smartsense' || uri.host != 'invite') {
    return null;
  }
  final token = uri.queryParameters['t'];
  if (token == null || token.length < 20 || token.length > 200) return null;
  return token;
}
