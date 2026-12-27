import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/errors/app_exception.dart';

class BackendFunctions {
  BackendFunctions(this._client);

  final SupabaseClient _client;

  Future<Map<String, dynamic>> call(String name, Map<String, dynamic> data) async {
    try {
      final raw = await _client.rpc(name, params: data);
      final result = raw is String ? jsonDecode(raw) : raw;
      if (result is Map) {
        return result.map((key, value) => MapEntry(key.toString(), value));
      }
      return <String, dynamic>{};
    } on PostgrestException catch (error) {
      throw AppException(_message(error), code: error.code);
    } on FormatException {
      throw const AppException('The server returned an unreadable response.');
    }
  }

  String _message(PostgrestException error) {
    final detail = error.message.trim();
    if (detail.isNotEmpty && detail != 'unauthorized') return detail;
    if (error.code == 'PGRST202' || error.code == '404') {
      return 'The Supabase function is missing. Run supabase/schema.sql in the SQL editor, then try again.';
    }
    return 'The request could not be completed.';
  }
}
