import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/errors/app_exception.dart';
import '../models/account_user.dart';
import '../models/home_models.dart';

class AuthService {
  AuthService(this._client);

  final SupabaseClient _client;

  Stream<AccountUser?> authStateChanges() async* {
    yield _map(_client.auth.currentUser);
    yield* _client.auth.onAuthStateChange.map((event) => _map(event.session?.user));
  }

  AccountUser? get currentUser => _map(_client.auth.currentUser);

  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'display_name': name.trim()},
      );
      if (response.user == null) {
        throw const AppException('The account was not created.');
      }
      if (response.session == null) {
        throw const AppException(
          'The account was created. Confirm the email Supabase sent, or turn off email confirmation in Supabase Auth settings, then sign in.',
        );
      }
      await ensureProfile(name.trim());
    } on AuthException catch (error) {
      throw AppException(messageFromAuth(error), code: error.code);
    }
  }

  Future<void> signIn({required String email, required String password}) async {
    try {
      await _client.auth.signInWithPassword(email: email.trim(), password: password);
    } on AuthException catch (error) {
      throw AppException(messageFromAuth(error), code: error.code);
    }
    try {
      await ensureProfile(null);
    } catch (_) {
      // The session is signed in. Profile creation is retried while the app stays open.
    }
  }

  Future<void> sendPasswordReset(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email.trim());
    } on AuthException catch (error) {
      throw AppException(messageFromAuth(error), code: error.code);
    }
  }

  Future<void> signOut() => _client.auth.signOut();

  Future<void> ensureProfile(String? preferredName) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    final existing = await _client.from('profiles').select('id').eq('id', user.id).maybeSingle();
    if (existing != null) return;
    final email = user.email ?? '';
    final metaName = user.userMetadata?['display_name'];
    final raw = (preferredName != null && preferredName.trim().length >= 2)
        ? preferredName.trim()
        : (metaName is String && metaName.trim().length >= 2 ? metaName.trim() : email.split('@').first);
    final name = raw.trim().length >= 2 ? raw.trim() : 'User';
    await _client.from('profiles').insert({
      'id': user.id,
      'email': email,
      'display_name': name.length > 79 ? name.substring(0, 79) : name,
    });
  }

  Future<void> updateDisplayName(String name) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AppException('Sign in required.');
    final trimmed = name.trim();
    if (trimmed.length < 2) {
      throw const AppException('Enter a name of at least 2 characters.');
    }
    await ensureProfile(trimmed);
    await _client.from('profiles').update({'display_name': trimmed}).eq('id', user.id);
    await _client.auth.updateUser(UserAttributes(data: {'display_name': trimmed}));
  }

  Future<void> updateNotificationPrefs(NotificationPrefs prefs) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AppException('Sign in required.');
    await ensureProfile(null);
    await _client.from('profiles').update({'notification_prefs': prefs.toMap()}).eq('id', user.id);
  }

  Stream<UserProfile?> watchProfile(String uid) {
    return _client.from('profiles').stream(primaryKey: ['id']).eq('id', uid).map((rows) {
      if (rows.isEmpty) return null;
      final row = rows.first;
      return UserProfile(
        uid: uid,
        email: row['email'] is String ? row['email'] as String : '',
        displayName: row['display_name'] is String ? row['display_name'] as String : '',
        notificationPrefs: NotificationPrefs.fromMap(row['notification_prefs']),
      );
    });
  }

  AccountUser? _map(User? user) {
    if (user == null) return null;
    final metaName = user.userMetadata?['display_name'];
    return AccountUser(
      uid: user.id,
      email: user.email ?? '',
      displayName: metaName is String ? metaName : '',
    );
  }
}
