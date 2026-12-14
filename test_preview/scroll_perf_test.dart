// Counts what rebuilds and repaints on each frame while Home scrolls (no goldens).
import 'dart:convert';

import 'package:espere_app/screens/dashboard_screen.dart';
import 'package:espere_app/services/home_layout.dart';
import 'package:espere_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' as w;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preview_harness.dart';

void main() {
  testWidgets('home scroll: builds and paints per frame', (t) async {
    SharedPreferences.setMockInitialValues({
      ...placesCache(),
      'home_layout': jsonEncode(HomeLayout.standard.copyWith(setUp: true).toJson()),
    });
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(780, 1688);
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: const Scaffold(body: SafeArea(child: DashboardScreen()))));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 120));
    }
    final builds = <String, int>{};
    final paints = <String, int>{};
    w.debugOnRebuildDirtyWidget = (e, _) => builds[e.widget.runtimeType.toString()] = (builds[e.widget.runtimeType.toString()] ?? 0) + 1;
    debugProfilePaintsEnabled = true;
    debugOnProfilePaint = (r) => paints[r.runtimeType.toString()] = (paints[r.runtimeType.toString()] ?? 0) + 1;
    final g = await t.startGesture(const Offset(195, 600));
    const frames = 30;
    for (var i = 0; i < frames; i++) {
      await g.moveBy(const Offset(0, -12));
      await t.pump(const Duration(milliseconds: 8));
    }
    await g.up();
    w.debugOnRebuildDirtyWidget = null;
    debugOnProfilePaint = null;
    debugProfilePaintsEnabled = false;
    List<MapEntry<String, int>> top(Map<String, int> m) => (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(25).toList();
    debugPrint('FRAMES $frames');
    debugPrint('BUILDS total ${builds.values.fold(0, (a, b) => a + b)}');
    for (final e in top(builds)) {
      debugPrint('  B ${e.key} ${e.value}');
    }
    debugPrint('PAINTS total ${paints.values.fold(0, (a, b) => a + b)}');
    for (final e in top(paints)) {
      debugPrint('  P ${e.key} ${e.value}');
    }
  });
}
