import 'dart:io';

import 'package:espere_app/services/widget_service.dart';
import 'package:espere_app/theme/app_theme.dart';
import 'package:espere_app/utils/icon_mapper.dart';
import 'package:espere_app/widgets/morph_text.dart';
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

  test('the widget draws the same icons as the app', () {
    final app = RegExp(r"^\s+'(\w+)': Icons", multiLine: true)
        .allMatches(File('lib/utils/icon_mapper.dart').readAsStringSync())
        .map((m) => m[1]!);
    final source = File('$code/widget/AppIcons.kt').readAsStringSync();
    final native = {
      for (final m in RegExp(r'"(\w+)" to 0x([0-9a-f]+)').allMatches(source)) m[1]!: int.parse(m[2]!, radix: 16),
    };
    expect(native, {for (final n in app) n: IconMapper.map(n).codePoint});
    // The others: also used by the app, so the font that ships with it holds them.
    const others = {
      'SCHEDULE': Icons.schedule_rounded,
      'MY_LOCATION': Icons.my_location_rounded,
      'PLACE': Icons.place_rounded,
      'EXPLORE': Icons.explore_rounded,
      'CHEVRON': Icons.chevron_right_rounded,
      'SWIPE': Icons.swipe_rounded,
      'CLOSE': Icons.close_rounded,
      'ADD': Icons.add_rounded,
      'EDIT_NOTE': Icons.edit_note_rounded,
      'CALENDAR': Icons.calendar_month_rounded,
      'BACKSPACE': Icons.backspace_outlined,
      'CHECK': Icons.check_rounded,
    };
    expect({
      for (final m in RegExp(r'const val (\w+) = 0x([0-9a-f]+)').allMatches(source)) m[1]!: int.parse(m[2]!, radix: 16),
    }, {for (final e in others.entries) e.key: e.value.codePoint});
  });

  test('there is one widget only', () {
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
    expect('android.appwidget.provider'.allMatches(manifest), hasLength(1));
    expect(manifest, contains('QuickAddWidgetProvider'));
  });

  test('the home screen rounds the card itself, like every other widget', () {
    for (final side in ['top', 'bottom', 'side']) {
      final layout = File('$main/res/layout/espere_widget_$side.xml').readAsStringSync();
      expect('@android:id/background'.allMatches(layout), hasLength(1));
      expect(layout, isNot(contains('android:clipToOutline')));
    }
  });

  test('the numbers on the widget change with the same times as an edit in the app', () {
    final app = File('lib/widgets/morph_text.dart').readAsStringSync();
    final native = File('$code/widget/WidgetDust.kt').readAsStringSync();
    for (final (dart, kotlin) in [('_out', 'OUT'), ('_in', 'IN')]) {
      final ms = RegExp('$dart = Duration\\(milliseconds: (\\d+)\\)').firstMatch(app)![1];
      expect(native, contains('val $kotlin = ${ms}L'));
    }
    expect(native, contains('"flutter.${EditAnimation.prefKey}"'));
  });

  test('the widget and the app read place names by the same rules', () {
    final app = File('lib/services/places.dart').readAsStringSync();
    final native = File('$code/autocapture/PlaceNames.kt').readAsStringSync().replaceAll(r'\\', r'\');
    for (final rule in [r'\b(road|rd|marg|', r'^(block|blk|tower|', r'^([a-z]{0,4}[']) {
      final from = app.indexOf(rule);
      final pattern = app.substring(from, app.indexOf("'", from));
      expect(native, contains(pattern));
    }
  });
}
