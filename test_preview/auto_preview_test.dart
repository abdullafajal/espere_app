// ignore_for_file: invalid_use_of_visible_for_testing_member
/// Pictures of "Added for you": the Home pill, the review screen, the tag and the double sheet.
library;

import 'dart:convert';

import 'package:espere_app/screens/auto_track_review_screen.dart';
import 'package:espere_app/screens/dashboard_screen.dart';
import 'package:espere_app/screens/quick_add_screen.dart';
import 'package:espere_app/screens/transaction_list_screen.dart';
import 'package:espere_app/services/auto_capture_store.dart';
import 'package:espere_app/services/auto_dedup_engine.dart';
import 'package:espere_app/services/auto_expense_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'preview_harness.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
    silencePlugins();
  });

  // ─── Payments Espere added by itself ("Added for you") ───────────────────
  Future<void> withAuto(Future<void> Function(AutoCaptureStore s) body,
      {List<int> ids = const [101, 108, 102], List<int> checked = const []}) async {
    sqfliteFfiInit();
    final store = await AutoCaptureStore.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
    final at = DateTime.now().millisecondsSinceEpoch;
    for (final id in ids) {
      await store.putEntry(AutoEntryRow(txnId: id, source: 'Google Pay', addedAt: at, checked: checked.contains(id)));
    }
    AutoExpenseService.debugUse(store);
    AutoExpenseService.tagged.value = ids.toSet().difference(checked.toSet()); // set at app start
    try {
      await body(store);
    } finally {
      AutoExpenseService.debugUse(null);
      await store.db.close();
    }
  }

  testWidgets('auto_home', (t) => withAuto((_) => shot(t, 'auto_home', const DashboardScreen())));
  testWidgets('auto_home_done', (t) => withAuto(checked: [101, 108, 102], (_) => shot(t, 'auto_home_done', const DashboardScreen(), prefs: {...baseCache(), 'auto_track_enabled': true})));
  testWidgets('auto_activity', (t) => withAuto((_) => shot(t, 'auto_activity', const TransactionListScreen())));
  testWidgets('auto_check', (t) => withAuto((_) => shot(t, 'auto_check', const AutoTrackReviewScreen(), scaffold: false)));
  testWidgets('auto_small', (t) => withAuto((_) => shot(t, 'auto_small', const AutoTrackReviewScreen(), scaffold: false, size: const Size(320, 640), textScale: 1.3)));
  testWidgets('auto_checked', (t) => withAuto(checked: [101, 108, 102, 103], ids: [101, 102, 103, 108], (_) => shot(t, 'auto_checked', const AutoTrackReviewScreen(), scaffold: false, act: (t) async {
        await t.tap(find.text('Checked'));
        for (var k = 0; k < 8; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      })));
  testWidgets('auto_place', (t) => withAuto(ids: [101], (_) {
        final prefs = {...baseCache()};
        final c = jsonDecode(prefs['cache_transactions'] as String) as Map<String, dynamic>;
        for (final x in c['transactions'] as List) {
          if (x['id'] == 101) (x as Map<String, dynamic>).addAll({'latitude': 28.4595, 'longitude': 77.0266, 'place': 'Sector 29, Gurugram'});
        }
        prefs['cache_transactions'] = jsonEncode(c);
        final date = DateTime.parse((c['transactions'] as List).firstWhere((x) => x['id'] == 101)['date'] as String);
        prefs['cache_auto_place_late'] = ['${date.millisecondsSinceEpoch}'];
        return shot(t, 'auto_place', const AutoTrackReviewScreen(), scaffold: false, prefs: prefs);
      }));
  testWidgets('auto_done', (t) => withAuto(checked: [101], ids: [101], (_) => shot(t, 'auto_done', const AutoTrackReviewScreen(), scaffold: false)));
  testWidgets('auto_unsure', (t) => withAuto(ids: [], (s) async {
        await s.putReview('r1', {
          ...AutoTxn(localId: 0, amount: 500, type: 'expense', time: DateTime.now(), paymentMethod: 'bank', sourceApp: 'Bank SMS', payee: 'Ravi', categoryId: 5).toJson(),
          'review_id': 'r1',
        }, 1);
        await shot(t, 'auto_unsure', const AutoTrackReviewScreen(), scaffold: false);
      }));
  testWidgets('auto_edit', (t) => withAuto((_) => shot(t, 'auto_edit', const AutoTrackReviewScreen(), scaffold: false, act: (t) async {
        await t.tap(find.text('Edit'));
        for (var k = 0; k < 8; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      })));
  testWidgets('auto_double', (t) => withAuto(ids: [101], (s) async {
        final prefs = baseCache();
        final c = jsonDecode(prefs['cache_transactions']! as String) as Map<String, dynamic>;
        (c['transactions'] as List).firstWhere((x) => x['id'] == 101)['date'] =
            DateTime.now().subtract(const Duration(minutes: 4)).toUtc().toIso8601String();
        prefs['cache_transactions'] = jsonEncode(c);
        await shot(t, 'auto_double', const QuickAddScreen(), scaffold: false, prefs: prefs, act: (t) async {
          for (final k in ['6', '0']) {
            await t.tap(find.text(k).last);
            await t.pump(const Duration(milliseconds: 100));
          }
          await t.tap(find.textContaining('Save −'));
          for (var k = 0; k < 8; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        });
      }));
  testWidgets('auto_twin', (t) => withAuto(ids: [101], (s) async {
        final prefs = baseCache();
        final c = jsonDecode(prefs['cache_transactions']! as String) as Map<String, dynamic>;
        final list = c['transactions'] as List;
        final auto = list.firstWhere((x) => x['id'] == 101) as Map<String, dynamic>;
        list.add({...auto, 'id': 999, 'notes': 'Lunch'});
        prefs['cache_transactions'] = jsonEncode(c);
        await shot(t, 'auto_twin', const AutoTrackReviewScreen(), scaffold: false, prefs: prefs);
      }));
}
