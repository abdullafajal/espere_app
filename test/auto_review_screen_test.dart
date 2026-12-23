import 'dart:convert';

import 'package:espere_app/screens/auto_track_review_screen.dart';
import 'package:espere_app/screens/home_screen.dart';
import 'package:espere_app/screens/quick_add_screen.dart';
import 'package:espere_app/services/app_navigation.dart';
import 'package:espere_app/services/auto_capture_store.dart';
import 'package:espere_app/services/auto_dedup_engine.dart';
import 'package:espere_app/services/auto_expense_service.dart';
import 'package:espere_app/services/cache_service.dart';
import 'package:espere_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../test_preview/preview_harness.dart';

Map<String, dynamic> _txn(int id, String amount, String note, {int minsAgo = 5}) => {
      'id': id,
      'amount': amount,
      'type': 'expense',
      'category': {'id': 1, 'name': 'Food', 'icon': 'food', 'category_type': 'expense'},
      'date': DateTime.now().subtract(Duration(minutes: minsAgo)).toUtc().toIso8601String(),
      'payment_method': 'upi',
      'notes': note,
    };

void main() {
  late AutoCaptureStore store;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
    silencePlugins();
    sqfliteFfiInit();
  });

  tearDown(() async {
    AutoExpenseService.debugUse(null);
    await store.db.close();
  });

  Future<void> wait(WidgetTester t, [int ms = 1600]) async {
    for (var i = 0; i < ms ~/ 50; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> start(WidgetTester t, Widget screen, List<Map<String, dynamic>> txns, List<int> auto,
      {bool first = false}) async {
    SharedPreferences.setMockInitialValues({
      ...baseCache(),
      'cache_transactions': jsonEncode({'transactions': txns, 'currency_symbol': '₹'}),
    });
    store = await AutoCaptureStore.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
    for (final id in auto) {
      await store.putEntry(AutoEntryRow(txnId: id, source: 'Google Pay', addedAt: DateTime.now().millisecondsSinceEpoch));
    }
    AutoExpenseService.debugUse(store);
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(780, 1688);
    addTearDown(t.view.reset);
    if (first) {
      await t.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: screen));
      return wait(t);
    }
    await t.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: Builder(builder: (context) => Scaffold(
      body: Center(child: TextButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => screen)),
        child: const Text('open'),
      )),
    ))));
    await t.tap(find.text('open'));
    await wait(t);
  }

  Future<Map<int, bool>> checked() async => {for (final e in await store.entries()) e.txnId: e.checked};
  Future<List<int>> ids() async =>
      [for (final x in (await CacheService.getCachedTransactions())!['transactions'] as List) x['id'] as int];

  final three = [_txn(1, '60', 'LITE CAFE'), _txn(2, '249', 'Metro', minsAgo: 200), _txn(3, '899', 'Airtel', minsAgo: 400)];

  testWidgets('swipe right checks it, left keeps it for later', (t) async {
    await start(t, const AutoTrackReviewScreen(), three, [1, 2, 3]);
    await t.fling(find.text('LITE CAFE'), const Offset(-250, 0), 1200);
    await wait(t);
    expect(await checked(), {1: false, 2: false, 3: false});
    await t.fling(find.text('Metro'), const Offset(250, 0), 1200);
    await wait(t);
    expect(await checked(), {1: false, 2: true, 3: false});
    // A small nudge springs back and does nothing.
    await t.drag(find.text('Airtel'), const Offset(60, 0));
    await wait(t);
    expect((await checked())[3], false);
  });

  testWidgets('"All 3 are right" checks them all and ends on the stamp', (t) async {
    await start(t, const AutoTrackReviewScreen(), three, [1, 2, 3]);
    await t.tap(find.text('All 3 are right'));
    await wait(t, 2400);
    expect((await checked()).values, everyElement(isTrue));
    expect(find.text('ALL CHECKED'), findsOneWidget);
    expect(find.text('3 payments, ₹1,208'), findsOneWidget);
  });

  testWidgets('Edit then Save comes back and checks it; closing changes nothing', (t) async {
    await start(t, const AutoTrackReviewScreen(), three, [1, 2]);
    await t.tap(find.text('Edit'));
    await wait(t);
    expect(find.byType(QuickAddScreen), findsOneWidget);
    expect(find.textContaining('ADDED FOR YOU'), findsWidgets);
    await t.tap(find.byIcon(Icons.close_rounded).first);
    await wait(t);
    expect(find.byType(QuickAddScreen), findsNothing);
    expect((await checked())[1], false);

    await t.tap(find.text('Edit'));
    await wait(t);
    await t.tap(find.text('5').last);
    await t.pump();
    await t.tap(find.textContaining('Save −'));
    await wait(t, 4000);
    expect(find.byType(QuickAddScreen), findsNothing);
    expect(await checked(), {1: true, 2: false});
    final txns = (await CacheService.getCachedTransactions())!['transactions'] as List;
    expect(double.parse('${txns.firstWhere((x) => x['id'] == 1)['amount']}'), 605);
    expect(find.text('Metro'), findsOneWidget);
  });

  testWidgets('added twice: Keep one takes the automatic one out', (t) async {
    await start(t, const AutoTrackReviewScreen(), [_txn(1, '20', 'PAPPU'), _txn(9, '20', 'Chai')], [1]);
    expect(find.text('ADDED TWICE?'), findsOneWidget);
    await t.tap(find.text('Keep one'));
    await wait(t, 6000);
    expect(await ids(), [9]);
  });

  testWidgets('added twice: Keep both leaves both', (t) async {
    await start(t, const AutoTrackReviewScreen(), [_txn(1, '20', 'PAPPU'), _txn(9, '20', 'Chai')], [1]);
    await t.tap(find.text('Keep both'));
    await wait(t, 3000);
    expect(await ids(), unorderedEquals([1, 9]));
    expect(await checked(), {1: true});
  });

  Future<void> typeSixty(WidgetTester t) async {
    await t.tap(find.text('6').last);
    await t.pump();
    await t.tap(find.text('0').last);
    await t.pump();
    await t.tap(find.textContaining('Save −'));
    await wait(t);
    expect(find.text('Already added'), findsOneWidget);
  }

  testWidgets('adding the same payment by hand: keep one adds nothing', (t) async {
    await start(t, const QuickAddScreen(), three, [1]);
    await typeSixty(t);
    await t.tap(find.text('Same payment, keep one'));
    await wait(t, 6000);
    expect(await ids(), hasLength(3));
    expect(await checked(), {1: true});
    expect(find.byType(QuickAddScreen), findsNothing);
  });

  testWidgets('adding the same payment by hand: a different one is added, once', (t) async {
    await start(t, const QuickAddScreen(), three, [1]);
    await typeSixty(t);
    await t.tap(find.text('Different payment, add it too'));
    await wait(t, 6000);
    expect(await ids(), hasLength(4));
    expect((await AutoExpenseService.entries()).toCheck.single.twin, isNull, reason: 'not asked again');
  });

  testWidgets('a payment not added yet: Add it adds it, once', (t) async {
    await start(t, const AutoTrackReviewScreen(), three, []);
    await store.putReview('r1', {
      ...AutoTxn(localId: 0, amount: 500, type: 'expense', time: DateTime.now(), paymentMethod: 'bank',
          sourceApp: 'Bank SMS', payee: 'Ravi', categoryId: 1).toJson(),
      'review_id': 'r1',
    }, 1);
    Navigator.of(t.element(find.byType(AutoTrackReviewScreen))).pop();
    await wait(t);
    await t.tap(find.text('open'));
    await wait(t);
    expect(find.text('NOT ADDED YET'), findsOneWidget);
    await t.tap(find.text('Add it'));
    await wait(t, 3000);
    expect(await ids(), hasLength(4));
    expect(await store.reviews(), isEmpty);
  });

  testWidgets('tap on "₹60 added": opens that entry, also when the app was closed', (t) async {
    AppNavigation.openEntry(1); // asked before Home exists (cold start)
    await start(t, const HomeScreen(), three, [1], first: true);
    await wait(t);
    expect(find.byType(QuickAddScreen), findsOneWidget);
    expect(find.textContaining('ADDED FOR YOU'), findsWidgets);
    await t.tap(find.byIcon(Icons.close_rounded).last);
    await wait(t);
    expect(find.byType(QuickAddScreen), findsNothing);

    AppNavigation.openEntry(2); // the app was open
    await wait(t);
    expect(t.widget<QuickAddScreen>(find.byType(QuickAddScreen)).editId, 2);
    // Home's own timers (loading limits) run out.
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  });
}
