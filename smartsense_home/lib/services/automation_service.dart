import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/automation_config.dart';
import 'backend_functions.dart';

class AutomationService {
  AutomationService(this._client, this._functions);

  final SupabaseClient _client;
  final BackendFunctions _functions;

  Stream<AutomationConfig?> watch(String homeId) {
    return _client.from('automation_configs').stream(primaryKey: ['home_id']).eq('home_id', homeId).map((rows) {
      if (rows.isEmpty) return null;
      final row = rows.first;
      return AutomationConfig.fromMap({
        'version': row['version'],
        'mode': row['mode'],
        'temperature': row['temperature'],
        'light': row['light'],
        'motion': row['motion'],
      });
    });
  }

  Future<int> save(String homeId, AutomationConfig config) async {
    final result = await _functions.call('update_automation', {
      'p_home': homeId,
      'p_config': config.toMap(),
    });
    final version = result['version'];
    if (version is num) return version.toInt();
    return config.version;
  }
}
