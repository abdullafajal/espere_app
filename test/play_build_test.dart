import 'dart:convert';

import 'package:espere_app/screens/login_screen.dart';
import 'package:espere_app/screens/profile_screen.dart';
import 'package:espere_app/screens/register_screen.dart';
import 'package:espere_app/theme/app_theme.dart';
import 'package:espere_app/utils/update_checker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const play = 'in.espere.app';
const website = 'com.example.espere_app';
const apk = 'https://espere.in/espere.apk';

/// What Google Play must not see (update dialog, APK links) and must see (policy links).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> opened;
  late bool browser;

  void install(String package, {String build = '95'}) => PackageInfo.setMockInitialValues(
      appName: 'Espere', packageName: package, version: '1.10.21', buildNumber: build, buildSignature: '');

  setUp(() {
    opened = [];
    browser = true;
    SharedPreferences.setMockInitialValues({});
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), (call) async {
      if (call.method == 'launch' && browser) opened.add((call.arguments as Map)['url'] as String);
      return browser;
    });
    for (final name in ['dev.fluttercommunity.plus/connectivity', 'plugins.it_nomads.com/flutter_secure_storage']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  });

  Future<void> settle(WidgetTester t, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Runs [body] on [screen] with a server that offers version 200.
  Future<void> onScreen(WidgetTester t, Widget screen, {bool required = false, required Future<void> Function() body}) =>
      http.runWithClient(() async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(600, 1600);
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: screen));
        await settle(t);
        await body();
        await settle(t, 60); // until any toast is gone
        await t.pumpWidget(const SizedBox());
      },
          () => MockClient((r) async => r.url.path == '/api/version/latest/'
              ? http.Response(
                  jsonEncode({
                    'version_name': '9.0',
                    'version_code': 200,
                    'is_required': required,
                    'release_notes': '',
                    'update_url': apk,
                  }),
                  200)
              : http.Response('{}', 404)));

  final checker = Builder(
    builder: (context) => TextButton(onPressed: () => UpdateChecker.check(context), child: const Text('check')),
  );

  for (final required in [false, true]) {
    testWidgets('Play install: no update dialog (is_required: $required)', (t) async {
      install(play, build: '1');
      await onScreen(t, Scaffold(body: checker), required: required, body: () async {
        await t.tap(find.text('check'));
        await settle(t);
        expect(find.text('Update Available'), findsNothing);
        expect(opened, isEmpty);
      });
    });

    testWidgets('Website install: update dialog opens the APK (is_required: $required)', (t) async {
      install(website);
      await onScreen(t, Scaffold(body: checker), required: required, body: () async {
        await t.tap(find.text('check'));
        await settle(t);
        expect(find.text('Update Available'), findsOneWidget);
        expect(find.text('Later'), required ? findsNothing : findsOneWidget);
        await t.tap(find.text('Update Now'));
        await settle(t);
        expect(opened, [apk]);
      });
    });
  }

  testWidgets('Website install that is up to date: no dialog', (t) async {
    install(website, build: '200');
    await onScreen(t, Scaffold(body: checker), required: true, body: () async {
      await t.tap(find.text('check'));
      await settle(t);
      expect(find.text('Update Available'), findsNothing);
    });
  });

  testWidgets('The login screen checks too: only a website install sees it', (t) async {
    install(play, build: '1');
    await onScreen(t, const LoginScreen(), required: true, body: () async {
      expect(find.text('Update Available'), findsNothing);
    });
    install(website);
    await onScreen(t, const LoginScreen(), required: true, body: () async {
      expect(find.text('Update Available'), findsOneWidget);
    });
  });

  for (final (name, screen) in [
    ('login', const LoginScreen() as Widget),
    ('register', const RegisterScreen()),
    ('Settings', const ProfileScreen()),
  ]) {
    testWidgets('Privacy Policy and Terms open from $name', (t) async {
      install(play);
      SharedPreferences.setMockInitialValues({
        'cache_user': jsonEncode({'id': 1, 'username': 'abdulla', 'email': 'a@example.com', 'currency_symbol': '₹'}),
      });
      await onScreen(t, screen, body: () async {
        for (final label in ['Privacy Policy', 'Terms']) {
          await t.scrollUntilVisible(find.text(label), 300, scrollable: find.byType(Scrollable).first);
          await settle(t, 3);
          await t.tap(find.text(label));
          await settle(t);
        }
        expect(opened, ['https://espere.in/privacy.html', 'https://espere.in/terms.html']);
      });
    });
  }

  testWidgets('No browser: says where the page is', (t) async {
    install(play);
    browser = false;
    await onScreen(t, const LoginScreen(), body: () async {
      await t.tap(find.text('Privacy Policy'));
      await settle(t);
      expect(find.textContaining('espere.in/privacy.html'), findsOneWidget);
    });
  });
}
