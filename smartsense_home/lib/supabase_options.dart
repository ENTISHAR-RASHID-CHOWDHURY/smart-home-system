/// Supabase project settings for My Home.
///
/// Paste the project URL and the anon public key from
/// Supabase Dashboard > Project Settings > API.
/// The service role key must never be placed in the app or on the Pico.
class SupabaseOptions {
  const SupabaseOptions._();

  static const String _url = 'https://ylufcieiwdmcgxxgfgaa.supabase.co';
  static const String _anonKey = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InlsdWZjaWVpd2RtY2d4eGdmZ2FhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTgwMDk5ODQsImV4cCI6MjExMzU4NTk4NH0.QDgh6FX2ReOkCHaKqcsPBr7NEC1q9n3e5-w7WuROKTI';

  static const String url = String.fromEnvironment('SUPABASE_URL', defaultValue: _url);
  static const String anonKey = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: _anonKey);

  static bool get isConfigured => url.startsWith('https://') && anonKey.length > 20;

  static String get deviceSyncUrl {
    final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    return '$base/rest/v1/rpc/device_sync';
  }
}
