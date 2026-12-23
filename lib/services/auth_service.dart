/// Auth service: keeps the login token and the server address.
///
/// The token lives in flutter_secure_storage (Android Keystore), not in plain
/// SharedPreferences. Installs from before that kept it in SharedPreferences under
/// `auth_token`; [migrate] (run once at start, and again from [getToken] if needed) moves it
/// across and only then deletes the old copy, so nobody is logged out.
///
/// Next to it, two things native code needs without Flutter running:
/// - a plain `logged_in` yes/no in SharedPreferences (the reminders only need to know that),
/// - an encrypted copy for the Quick Add widget, which sends entries itself
///   (`SecureToken.kt`, written through the `secure_token` channel).
///
/// Secure storage can fail to read (for example after a restore to a new phone, where the
/// Keystore key is gone): that reads as "no token" and never crashes.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'vault/vault.dart';

class AuthService {
  AuthService._();

  static const tokenKey = 'auth_token';
  static const loggedInKey = 'logged_in';
  static const _baseUrlKey = 'base_url';
  static const _native = MethodChannel('com.example.espere_app/secure_token');

  static FlutterSecureStorage _secure = const FlutterSecureStorage();

  /// Tests swap in a fake store.
  @visibleForTesting
  static set secureStorage(FlutterSecureStorage s) {
    _secure = s;
    _cached = null;
    _migrated = false;
  }

  /// The token as last read or written, so the many API calls don't each hit the Keystore.
  static String? _cached;
  static bool _migrated = false;

  /// Moves a token saved by an older version from SharedPreferences into secure storage.
  /// The old copy is deleted only once the new one is written and reads back the same.
  static Future<void> migrate() async {
    if (_migrated) return;
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString(tokenKey);
    if (legacy == null || legacy.isEmpty) {
      if (legacy != null) await prefs.remove(tokenKey);
      _migrated = true;
      return;
    }
    try {
      await _secure.write(key: tokenKey, value: legacy);
      final back = await _secure.read(key: tokenKey);
      if (back != legacy) return; // try again next time; the old copy still works meanwhile
      await prefs.setBool(loggedInKey, true);
      await _mirror(legacy);
      await prefs.remove(tokenKey);
      _cached = legacy;
      _migrated = true;
    } catch (e) {
      debugPrint('[Auth] Moving the token to secure storage failed: $e');
    }
  }

  /// The login token, or null when signed out (or it can't be read).
  static Future<String?> getToken() async {
    final cached = _cached;
    if (cached != null) return cached;
    if (!_migrated) await migrate();
    String? token;
    try {
      token = await _secure.read(key: tokenKey);
    } catch (e) {
      debugPrint('[Auth] Reading the token failed: $e');
    }
    if (token == null || token.isEmpty) {
      // Not moved yet (secure storage failed earlier): the old copy still signs in.
      final legacy = (await SharedPreferences.getInstance()).getString(tokenKey);
      return legacy == null || legacy.isEmpty ? null : legacy;
    }
    _cached = token;
    return token;
  }

  /// Saves the token after signing in.
  static Future<void> setToken(String token) async {
    _cached = token;
    final prefs = await SharedPreferences.getInstance();
    try {
      await _secure.write(key: tokenKey, value: token);
      await prefs.remove(tokenKey);
    } catch (e) {
      // Kept in memory for this run; signing in again next time is better than a crash.
      debugPrint('[Auth] Saving the token failed: $e');
    }
    _migrated = true;
    await prefs.setBool(loggedInKey, true);
    await _mirror(token);
  }

  /// Removes the token (log out, account deleted).
  static Future<void> clearToken() async {
    _cached = null;
    await Vault.forget(); // the encryption key and the opened entries on this phone
    final prefs = await SharedPreferences.getInstance();
    try {
      await _secure.delete(key: tokenKey);
    } catch (e) {
      debugPrint('[Auth] Deleting the token failed: $e');
    }
    await prefs.remove(tokenKey);
    await prefs.setBool(loggedInKey, false);
    await _mirror(null);
  }

  /// Check if user is authenticated
  static Future<bool> isAuthenticated() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  /// The encrypted copy for the home-screen widget. Missing on tests and other platforms.
  static Future<void> _mirror(String? token) async {
    try {
      if (token == null) {
        await _native.invokeMethod('clear');
      } else {
        await _native.invokeMethod('set', {'token': token});
      }
    } catch (_) {}
  }

  /// Get base URL for API
  static Future<String> getBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_baseUrlKey) ?? 'https://montra.pythonanywhere.com';
  }

  /// Set base URL for API
  static Future<void> setBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_baseUrlKey, url);
  }
}
