import 'dart:io';

import 'package:espere_app/services/widget_service.dart';
import 'package:espere_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The home-screen widget is drawn by Android code: what it shares with the app must stay the same.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const main = 'android/app/src/main';
  const code = '$main/kotlin/com/example/espere_app';

  test('the widget knows every app colour, in the same order', () {
    final line = File('$code/widget/Look.kt').readAsLinesSync().singleWhere((l) => l.contains('val ACCENTS'));
    final native = RegExp('#([0-9A-F]{6})').allMatches(line).map((m) => Color(int.parse('FF${m[1]}', radix: 16)));
    expect(native.toList(), [for (final o in AppAccent.options) o.color]);
  });

  test('a refresh names the widget class in full, so it also reaches the Play build', () async {
    final asked = <Object?>[];
    const channel = MethodChannel('home_widget');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add((call.arguments as Map)['qualifiedAndroidName']);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await WidgetService.refresh();
    expect(asked, ['com.example.espere_app.QuickAddWidgetProvider']);
    expect(File('$code/QuickAddWidgetProvider.kt').existsSync(), isTrue);
  });

  test('there is one widget only', () {
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
    expect('android.appwidget.provider'.allMatches(manifest), hasLength(1));
    expect(manifest, contains('QuickAddWidgetProvider'));
  });
}
