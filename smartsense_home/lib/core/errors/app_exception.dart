import 'package:supabase_flutter/supabase_flutter.dart';

class AppException implements Exception {
  const AppException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

class BackendNotConfiguredException implements Exception {
  const BackendNotConfiguredException();

  String get message =>
      'Supabase is not configured. My Home cannot sign in or reach the home until the project URL and anon key are added.';
}

String messageFromAuth(AuthException error) {
  final detail = error.message.trim();
  final lower = detail.toLowerCase();
  if (lower.contains('invalid login') || lower.contains('invalid credentials')) {
    return 'Email or password is incorrect.';
  }
  if (lower.contains('already registered') || lower.contains('already been registered')) {
    return 'An account already exists for this email.';
  }
  if (lower.contains('password') && lower.contains('least')) {
    return 'Use a password of at least 8 characters.';
  }
  if (lower.contains('email not confirmed')) {
    return 'Confirm the email Supabase sent, or turn off email confirmation in the Supabase Auth settings.';
  }
  if (detail.isNotEmpty) return detail;
  return 'Authentication failed. Try again.';
}

String messageFromObject(Object error) {
  if (error is AppException) return error.message;
  if (error is AuthException) return messageFromAuth(error);
  if (error is PostgrestException) {
    final detail = error.message.trim();
    if (detail.isNotEmpty) return detail;
    return 'The database request failed.';
  }
  if (error is BackendNotConfiguredException) return error.message;
  return 'Something went wrong. Try again.';
}
