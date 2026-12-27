import 'package:supabase_flutter/supabase_flutter.dart';

import '../supabase_options.dart';

class BootstrapState {
  const BootstrapState._({required this.isReady, this.message});

  const BootstrapState.ready() : this._(isReady: true);

  const BootstrapState.notConfigured(String message) : this._(isReady: false, message: message);

  const BootstrapState.failed(String message) : this._(isReady: false, message: message);

  final bool isReady;
  final String? message;
}

class SupabaseBootstrap {
  const SupabaseBootstrap._();

  static Future<BootstrapState> initialize() async {
    if (!SupabaseOptions.isConfigured) {
      return const BootstrapState.notConfigured(
        'Supabase is not configured. Add the project URL and anon key, run supabase/schema.sql, then rebuild the app.',
      );
    }
    try {
      await Supabase.initialize(
        url: SupabaseOptions.url,
        publishableKey: SupabaseOptions.anonKey,
      );
      return const BootstrapState.ready();
    } catch (error) {
      return BootstrapState.failed('Supabase could not be initialized. $error');
    }
  }
}
