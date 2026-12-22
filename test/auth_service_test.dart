import 'package:espere_app/services/auth_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Secure storage that can't be read or written (e.g. the Keystore key was lost on restore).
class BrokenStorage extends FlutterSecureStorage {
  const BrokenStorage();

  Never _fail() => throw PlatformException(code: 'Exception', message: 'Keystore unavailable');

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _fail();

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _fail();

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _fail();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mirror = <String?>[];

  setUp(() {
    mirror.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.example.espere_app/secure_token'),
      (call) async {
        mirror.add(call.method == 'set' ? (call.arguments as Map)['token'] as String : null);
        return true;
      },
    );
  });

  void fresh(Map<String, Object> prefs, Map<String, String> secure) {
    SharedPreferences.setMockInitialValues(prefs);
    FlutterSecureStorage.setMockInitialValues(secure);
    AuthService.secureStorage = const FlutterSecureStorage();
  }

  test('a token from an older version moves to secure storage, still signed in', () async {
    fresh({'auth_token': 'old-token'}, {});
    await AuthService.migrate();
    expect(await AuthService.getToken(), 'old-token');
    expect(await const FlutterSecureStorage().read(key: 'auth_token'), 'old-token');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth_token'), isNull, reason: 'the plain copy is deleted once moved');
    expect(prefs.getBool('logged_in'), isTrue);
    expect(mirror, ['old-token'], reason: 'the home-screen widget gets its encrypted copy');
  });

  test('getToken moves the old token too, if migrate did not run first', () async {
    fresh({'auth_token': 'old-token'}, {});
    expect(await AuthService.getToken(), 'old-token');
    expect((await SharedPreferences.getInstance()).getString('auth_token'), isNull);
  });

  test('sign in and log out go through secure storage only', () async {
    fresh({}, {});
    await AuthService.setToken('new-token');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('auth_token'), isNull, reason: 'never in plain prefs');
    expect(await const FlutterSecureStorage().read(key: 'auth_token'), 'new-token');
    expect(await AuthService.isAuthenticated(), isTrue);

    await AuthService.clearToken();
    expect(await AuthService.getToken(), isNull);
    expect(await const FlutterSecureStorage().read(key: 'auth_token'), isNull);
    expect(prefs.getBool('logged_in'), isFalse);
    expect(mirror, ['new-token', null]);
  });

  test('if secure storage fails, nothing crashes and the old token is kept', () async {
    SharedPreferences.setMockInitialValues({'auth_token': 'old-token'});
    AuthService.secureStorage = const BrokenStorage();
    await AuthService.migrate();
    expect(await AuthService.getToken(), 'old-token', reason: 'still signed in with the old copy');
    expect((await SharedPreferences.getInstance()).getString('auth_token'), 'old-token',
        reason: 'not deleted, since it could not be moved');
  });

  test('if secure storage fails with no old token, it reads as signed out', () async {
    SharedPreferences.setMockInitialValues({});
    AuthService.secureStorage = const BrokenStorage();
    expect(await AuthService.getToken(), isNull);
    await AuthService.setToken('t'); // no throw
    await AuthService.clearToken(); // no throw
  });
}
