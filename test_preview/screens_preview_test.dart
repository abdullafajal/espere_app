import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:espere_app/widgets/budget_deck.dart';
import 'package:intl/intl.dart';
import 'package:espere_app/theme/app_theme.dart';

import 'package:espere_app/screens/dashboard_screen.dart';
import 'package:espere_app/screens/notifications_screen.dart';
import 'package:espere_app/screens/group_invite_screen.dart';
import 'package:espere_app/widgets/bottom_nav_bar.dart';
import 'package:espere_app/screens/quick_add_screen.dart';
import 'package:espere_app/screens/profile_screen.dart';
import 'package:espere_app/services/places.dart';
import 'package:espere_app/screens/transaction_list_screen.dart';
import 'package:espere_app/services/receipt_service.dart';
import 'package:espere_app/screens/budgets_screen.dart';
import 'package:espere_app/screens/reports_screen.dart';
import 'package:espere_app/screens/categories_screen.dart';
import 'package:espere_app/screens/split_groups_screen.dart';
import 'package:espere_app/screens/split_group_detail_screen.dart';
import 'package:espere_app/screens/friends_screen.dart';

import 'package:espere_app/services/home_layout.dart';
import 'package:espere_app/widgets/home_customise.dart';
import 'package:espere_app/widgets/home_tiles.dart';
import 'package:espere_app/widgets/spend_map.dart';
import 'package:espere_app/screens/blocked_people_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:espere_app/screens/login_screen.dart';
import 'package:espere_app/screens/register_screen.dart';
import 'preview_harness.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
    silencePlugins();
  });

  testWidgets('home', (t) => shot(t, 'home', const DashboardScreen()));
  testWidgets('home_week', (t) => shot(t, 'home_week', const DashboardScreen(), act: (t) async {
        await t.tap(find.bySemanticsLabel('Week'));
        await t.pumpAndSettle();
      }));
  testWidgets('home_week_tap', (t) => shot(t, 'home_week_tap', const DashboardScreen(), act: (t) async {
        await t.tap(find.bySemanticsLabel('Week'));
        await t.pumpAndSettle();
        await t.tap(find.bySemanticsLabel(RegExp(r'^\w+day \d+ \w+: ')).at(5));
        await t.pumpAndSettle();
      }));
  testWidgets('nav_small', (t) => shot(t, 'nav_small', MediaQuery(
        data: const MediaQueryData(size: Size(320, 200), textScaler: TextScaler.linear(1.3)),
        child: Column(children: [
          for (final i in [0, 2, 4])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: EspereBottomNav(currentIndex: i, onTap: (_) {}, onAdd: () {}),
            ),
        ]),
      ), size: const Size(320, 300)));
  testWidgets('notifications', (t) => shot(t, 'notifications', const NotificationsScreen(), scaffold: false));
  testWidgets('when_sheet', (t) async {
    AppAccent.debugIndex = 4;
    try {
      await shot(t, 'when_sheet', const QuickAddScreen(), scaffold: false, act: (t) async {
        await t.tap(find.text('Change'));
        for (var k = 0; k < 8; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      });
    } finally {
      AppAccent.debugIndex = 0;
    }
  });
  testWidgets('menu_open', (t) => shot(t, 'menu_open', const TransactionListScreen(), act: (t) async {
        await t.tap(find.byIcon(Icons.more_vert_rounded).first);
        await t.pumpAndSettle();
      }));
  testWidgets('notifications_delete', (t) => shot(t, 'notifications_delete', const NotificationsScreen(), scaffold: false,
          act: (t) async {
        await t.drag(find.text('Goa Trip: new expense'), const Offset(-300, 0));
        await t.pumpAndSettle();
      }));
  testWidgets('home_past_month', (t) => shot(t, 'home_past_month', const DashboardScreen(), act: (t) async {
        await t.tap(find.byIcon(Icons.expand_more_rounded).first);
        await t.pumpAndSettle();
        final last = DateTime(DateTime.now().year, DateTime.now().month - 1);
        await t.tap(find.text(last.year == DateTime.now().year
            ? DateFormat('MMMM').format(last)
            : DateFormat('MMM yyyy').format(last)));
        await t.pumpAndSettle();
      }));
  testWidgets('home_sky', (t) async {
    AppAccent.debugIndex = 2;
    try {
      await shot(t, 'home_sky', const DashboardScreen());
    } finally {
      AppAccent.debugIndex = 0;
    }
  });
  testWidgets('home_today', (t) => shot(t, 'home_today', const DashboardScreen(), act: (t) async {
        await t.tap(find.bySemanticsLabel('Today'));
        await t.pumpAndSettle();
      }));
  testWidgets('home_long', (t) => shot(t, 'home_long', const DashboardScreen(), size: const Size(390, 2400)));
  testWidgets('quick_add', (t) => shot(t, 'quick_add', const QuickAddScreen(), scaffold: false));
  testWidgets('quick_add_s25', (t) => shot(t, 'quick_add_s25', const QuickAddScreen(),
      scaffold: false, size: const Size(384, 832)));
  testWidgets('quick_add_zoomed', (t) => shot(t, 'quick_add_zoomed', const QuickAddScreen(),
      scaffold: false, size: const Size(360, 780), textScale: 1.1));
  testWidgets('quick_add_bigfont', (t) => shot(t, 'quick_add_bigfont', const QuickAddScreen(),
      scaffold: false, size: const Size(411, 860), textScale: 1.15));
  testWidgets('quick_add_budget', (t) => shot(t, 'quick_add_budget', const QuickAddScreen(), scaffold: false, act: (t) async {
        for (final k in ['4', '5', '0']) {
          await t.tap(find.text(k).last);
          await t.pump(const Duration(milliseconds: 50));
        }
      }));
  testWidgets('quick_add_short', (t) => shot(t, 'quick_add_short', const QuickAddScreen(),
      scaffold: false, size: const Size(355, 700)));
  testWidgets('quick_add_note', (t) => shot(t, 'quick_add_note', const QuickAddScreen(), scaffold: false, act: (t) async {
        for (final k in ['2', '5', '0']) {
          await t.tap(find.text(k).last);
          await t.pump(const Duration(milliseconds: 50));
        }
        await t.tap(find.text('Note'));
        await t.pump();
        t.view.viewInsets = FakeViewPadding(bottom: 300 * t.view.devicePixelRatio);
        await t.enterText(find.byType(TextField), 'Lunch with the team');
        for (var k = 0; k < 4; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }));
  testWidgets('quick_add_note_done', (t) => shot(t, 'quick_add_note_done', const QuickAddScreen(), scaffold: false, act: (t) async {
        await t.tap(find.text('Note'));
        await t.pump();
        await t.enterText(find.byType(TextField), 'Lunch with the team');
        await t.tap(find.text('Done'));
        for (var k = 0; k < 4; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Lunch with the team'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
      }));
  testWidgets('quick_add_place', (t) async {
    Places.debugHere = const PlaceFix(28.459, 77.026, 'Sector 10B, Gurugram, Haryana');
    try {
      await shot(t, 'quick_add_place', const QuickAddScreen(), scaffold: false, act: (t) async {
        await t.pump(const Duration(milliseconds: 100));
        await t.tap(find.text('Note'));
        await t.pump();
        await t.enterText(find.byType(TextField), 'Lunch with the team and the new joiners');
        await t.tap(find.text('Done'));
        await t.pump(const Duration(milliseconds: 200));
      });
    } finally {
      Places.debugHere = null;
    }
  });
  testWidgets('quick_add_place_typing', (t) async {
    Places.debugHere = const PlaceFix(28.459, 77.026, 'Sector 10B, Gurugram, Haryana');
    try {
      await shot(t, 'quick_add_place_typing', const QuickAddScreen(), scaffold: false, act: (t) async {
        await t.pump(const Duration(milliseconds: 100));
        await t.tap(find.text('Note'));
        await t.pump();
        await t.enterText(find.byType(TextField), 'Lunch with the team');
        await t.pump(const Duration(milliseconds: 200));
      });
    } finally {
      Places.debugHere = null;
    }
  });
  testWidgets('quick_add_finding', (t) async {
    Places.debugHere = const PlaceFix(28.459, 77.026, 'Sector 10B, Gurugram, Haryana');
    Places.debugWait = const Duration(seconds: 30);
    try {
      await shot(t, 'quick_add_finding', const QuickAddScreen(), scaffold: false, act: (t) async {
        await t.pump(const Duration(milliseconds: 950));
      });
      await t.pump(const Duration(seconds: 31));
    } finally {
      Places.debugHere = null;
      Places.debugWait = Duration.zero;
    }
  });
  testWidgets('flight_1', (t) => shot(t, 'flight_1', const DashboardScreen(), settle: false, act: (t) async {
        await t.tap(find.text('Add expense').first);
        for (var k = 0; k < 10; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (final k in ['2', '5', '0']) {
          await t.tap(find.text(k).last);
          await t.pump(const Duration(milliseconds: 50));
        }
        await t.tap(find.textContaining('Save −'));
        for (var k = 0; k < 7; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (var k = 0; k < 20; k++) {
          await t.pump(const Duration(milliseconds: 40));
        }
      }));
  testWidgets('flight_2', (t) => shot(t, 'flight_2', const DashboardScreen(), settle: false, act: (t) async {
        await t.tap(find.text('Add expense').first);
        for (var k = 0; k < 10; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (final k in ['2', '5', '0']) {
          await t.tap(find.text(k).last);
          await t.pump(const Duration(milliseconds: 50));
        }
        await t.tap(find.textContaining('Save −'));
        for (var k = 0; k < 7; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (var k = 0; k < 42; k++) {
          await t.pump(const Duration(milliseconds: 40));
        }
      }));
  testWidgets('flight_3', (t) => shot(t, 'flight_3', const DashboardScreen(), settle: false, act: (t) async {
        await t.tap(find.text('Add expense').first);
        for (var k = 0; k < 10; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (final k in ['2', '5', '0']) {
          await t.tap(find.text(k).last);
          await t.pump(const Duration(milliseconds: 50));
        }
        await t.tap(find.textContaining('Save −'));
        for (var k = 0; k < 7; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (var k = 0; k < 70; k++) {
          await t.pump(const Duration(milliseconds: 40));
        }
      }));
  testWidgets('quick_add_small_place', (t) async {
    Places.debugHere = const PlaceFix(28.459, 77.026, 'Sector 10B, Gurugram');
    try {
      await shot(t, 'quick_add_small_place', const QuickAddScreen(), scaffold: false, size: const Size(352, 740));
    } finally {
      Places.debugHere = null;
    }
  });
  testWidgets('edit_1', (t) => shot(t, 'edit_1', const DashboardScreen(), settle: false, act: (t) async {
        await t.scrollUntilVisible(find.text('LITE CAFE'), 300);
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(find.text('LITE CAFE'));
        for (var k = 0; k < 10; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.tap(find.byTooltip('Delete digit').evaluate().isEmpty ? find.bySemanticsLabel('Delete digit').first : find.byTooltip('Delete digit'));
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(find.text('9').last);
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(find.textContaining('Save −'));
        for (var k = 0; k < 7; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (var k = 0; k < 20; k++) {
          await t.pump(const Duration(milliseconds: 40));
        }
      }));
  testWidgets('edit_2', (t) => shot(t, 'edit_2', const DashboardScreen(), settle: false, act: (t) async {
        await t.scrollUntilVisible(find.text('LITE CAFE'), 300);
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(find.text('LITE CAFE'));
        for (var k = 0; k < 10; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.tap(find.byTooltip('Delete digit').evaluate().isEmpty ? find.bySemanticsLabel('Delete digit').first : find.byTooltip('Delete digit'));
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(find.text('9').last);
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(find.textContaining('Save −'));
        for (var k = 0; k < 7; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (var k = 0; k < 42; k++) {
          await t.pump(const Duration(milliseconds: 40));
        }
      }));
  testWidgets('edit_3', (t) => shot(t, 'edit_3', const DashboardScreen(), settle: false, act: (t) async {
        await t.scrollUntilVisible(find.text('LITE CAFE'), 300);
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(find.text('LITE CAFE'));
        for (var k = 0; k < 10; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.tap(find.byTooltip('Delete digit').evaluate().isEmpty ? find.bySemanticsLabel('Delete digit').first : find.byTooltip('Delete digit'));
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(find.text('9').last);
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(find.textContaining('Save −'));
        for (var k = 0; k < 7; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (var k = 0; k < 62; k++) {
          await t.pump(const Duration(milliseconds: 40));
        }
      }));
  testWidgets('home_drag', (t) => shot(t, 'home_drag', const DashboardScreen(), size: const Size(390, 1600), act: (t) async {
        await t.scrollUntilVisible(find.text('Edit Home'), 300);
        await t.tap(find.text('Edit Home'));
        for (var k = 0; k < 10; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        final from = t.getCenter(find.text('Recent').first);
        final g = await t.startGesture(from);
        for (var k = 0; k < 8; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        for (var k = 0; k < 20; k++) {
          await g.moveBy(const Offset(0, -20));
          await t.pump(const Duration(milliseconds: 30));
        }
        await g.up();
        for (var k = 0; k < 20; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        // Held while editing, the card is picked up and moved up past the cards above it.
        expect(t.getCenter(find.text('Recent').first).dy, lessThan(from.dy - 200));
      }));
  Future<void> open(WidgetTester t, String who, String item) async {
    await t.tap(find.byTooltip('Options for $who'));
    await t.pumpAndSettle();
    if (item.isEmpty) return;
    await t.tap(find.text(item));
    await t.pumpAndSettle();
  }

  testWidgets('safety_menu', (t) => shot(t, 'safety_menu', FriendsScreen(onBack: () {}), scaffold: false,
      act: (t) => open(t, 'Talib', '')));
  testWidgets('safety_block', (t) => shot(t, 'safety_block', FriendsScreen(onBack: () {}), scaffold: false,
      act: (t) => open(t, 'Talib', 'Block')));
  testWidgets('safety_report', (t) => shot(t, 'safety_report', FriendsScreen(onBack: () {}), scaffold: false,
          act: (t) async {
        await open(t, 'Talib', 'Report');
        await t.tap(find.text('Scam or fraud'));
        await t.pumpAndSettle();
      }));
  testWidgets('safety_report_small', (t) => shot(t, 'safety_report_small', FriendsScreen(onBack: () {}),
      scaffold: false, size: const Size(320, 568), textScale: 1.3, act: (t) => open(t, 'Talib', 'Report')));
  testWidgets('safety_blocked', (t) => http.runWithClient(
      () => shot(t, 'safety_blocked', const BlockedPeopleScreen(), scaffold: false),
      () => MockClient((_) async => http.Response(
          jsonEncode({'blocked': (friends['friends'] as List).take(2).toList()}), 200))));
  testWidgets('safety_settings', (t) => shot(t, 'safety_settings', const ProfileScreen(), scaffold: false,
      act: (t) => t.scrollUntilVisible(find.text('Delete account'), 300)));
  testWidgets('legal_settings', (t) => shot(t, 'legal_settings', const ProfileScreen(), scaffold: false,
      act: (t) => t.scrollUntilVisible(find.text('Log out'), 300)));
  testWidgets('legal_login', (t) => shot(t, 'legal_login', const LoginScreen(), scaffold: false));
  testWidgets('legal_register', (t) => shot(t, 'legal_register', const RegisterScreen(), scaffold: false,
      act: (t) => t.scrollUntilVisible(find.text('Terms'), 300, scrollable: find.byType(Scrollable).first)));
  testWidgets('delete_account', (t) => shot(t, 'delete_account', const ProfileScreen(), scaffold: false, act: (t) async {
        await t.scrollUntilVisible(find.text('Delete account'), 300);
        await t.tap(find.text('Delete account'));
        for (var k = 0; k < 6; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.enterText(find.byType(TextField).last, 'DELETE');
        await t.pump(const Duration(milliseconds: 300));
      }));
  testWidgets('quick_add_saved', (t) => shot(t, 'quick_add_saved', const QuickAddScreen(), scaffold: false, act: (t) async {
        for (final k in ['2', '5', '0']) {
          await t.tap(find.text(k).last);
          await t.pump(const Duration(milliseconds: 50));
        }
        await t.tap(find.textContaining('Save −'));
        for (var k = 0; k < 6; k++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }));
  testWidgets('activity', (t) => shot(t, 'activity', const TransactionListScreen()));
  testWidgets('activity_places', (t) => shot(t, 'activity_places', const TransactionListScreen(), prefs: placesCache(), size: const Size(390, 1500)));
  testWidgets('spend_map', (t) => shot(t, 'spend_map', const TransactionListScreen(), prefs: placesCache(), act: (t) async {
        await t.tap(find.bySemanticsLabel('Where you spent: open the map'));
        await t.pumpAndSettle();
      }));
  testWidgets('place_sheet', (t) => shot(t, 'place_sheet', const TransactionListScreen(), prefs: placesCache(), act: (t) async {
        await t.tap(find.bySemanticsLabel('Where you spent: open the map'));
        await t.pumpAndSettle();
        await t.tap(find.text('Cyber Hub, Gurugram').last);
        await t.pumpAndSettle();
      }));
  testWidgets('form_edit_place', (t) => shot(t, 'form_edit_place',
      MediaQuery(
        data: const MediaQueryData(size: Size(390, 844), padding: EdgeInsets.only(top: 40, bottom: 24)),
        child: const QuickAddScreen(editId: 201),
      ),
      prefs: placesCache(), scaffold: false));
  for (final (name, at) in [
    ('form_edit_place_here', const PlaceFix(28.495, 77.089, 'Cyber Hub, Gurugram')),
    ('form_edit_place_away', const PlaceFix(28.4137, 77.042, 'Sector 49, Gurugram')),
  ]) {
    testWidgets(name, (t) {
      Places.debugHere = at;
      addTearDown(() => Places.debugHere = null);
      return shot(t, name,
          MediaQuery(
            data: const MediaQueryData(size: Size(390, 844), padding: EdgeInsets.only(top: 40, bottom: 24)),
            child: const QuickAddScreen(editId: 201),
          ),
          prefs: placesCache(), scaffold: false);
    });
  }
  testWidgets('form_edit_place_short', (t) => shot(t, 'form_edit_place_short',
      MediaQuery(
        data: const MediaQueryData(size: Size(360, 680), padding: EdgeInsets.only(top: 28, bottom: 16)),
        child: const QuickAddScreen(editId: 201),
      ),
      size: const Size(360, 680), prefs: placesCache(), scaffold: false));
  for (final (name, open, typed) in [('form_edit_add_place', false, ''), ('place_change', true, ''), ('place_change_typed', true, 'Office')]) {
    testWidgets(name, (t) async {
      final unplaced = {...placesCache(), 'places_on': true};
      final c = jsonDecode(unplaced['cache_transactions'] as String) as Map<String, dynamic>;
      if (!name.startsWith('place_change')) ((c['transactions'] as List).firstWhere((x) => x['id'] == 201) as Map)
        ..['latitude'] = null
        ..['longitude'] = null
        ..['place'] = '';
      unplaced['cache_transactions'] = jsonEncode(c);
      await shot(t, name,
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 844), padding: EdgeInsets.only(top: 40, bottom: 24)),
          child: const QuickAddScreen(editId: 201),
        ),
        prefs: unplaced, scaffold: false, act: (t) async {
          if (!open) return;
          await t.tap(find.text('Cyber Hub').last);
          for (var k = 0; k < 8; k++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          if (typed.isEmpty) return;
          await t.enterText(find.byType(TextField), typed);
          await t.pump(const Duration(milliseconds: 100));
        });
      await t.pump(const Duration(seconds: 30));
    });
  }
  testWidgets('places_intro', (t) => shot(t, 'places_intro', Builder(
        builder: (context) => Center(child: TextButton(onPressed: () => showPlacesIntro(context), child: const Text('Open'))),
      ), act: (t) async {
        await t.tap(find.text('Open'));
        await t.pumpAndSettle();
      }));
  testWidgets('form_new', (t) => shot(t, 'form_new', const QuickAddScreen(prefill: TransactionPrefill(amount: 249, notes: 'Swiggy')), scaffold: false));
  testWidgets('form_edit', (t) => shot(t, 'form_edit',
      MediaQuery(
        data: const MediaQueryData(size: Size(390, 844), padding: EdgeInsets.only(top: 40, bottom: 24)),
        child: const QuickAddScreen(editId: 101),
      ),
      scaffold: false));
  testWidgets('budgets', (t) => shot(t, 'budgets', const BudgetsScreen()));
  testWidgets('budgets_swiped', (t) => shot(t, 'budgets_swiped', const BudgetsScreen(), act: (t) async {
        await t.drag(find.byType(BudgetDeck), const Offset(-220, 0));
      }));
  testWidgets('budgets_many', (t) {
    final now = DateTime.now();
    String d(int day) => DateTime(now.year, now.month, day.clamp(1, now.day), 12).toUtc().toIso8601String();
    // Like the reported screen: 111%, 86%, 69%, 61% and two at 0%.
    final spend = {0: 11156.0, 2: 3015.0, 3: 5847.0, 4: 3381.0};
    final limits = {0: '10000', 2: '3500', 3: '8500', 4: '5500', 5: '500', 6: '1500'};
    final txns = [
      for (final e in spend.entries) txn(900 + e.key, e.value.toStringAsFixed(0), 'expense', categories[e.key], 'x', d(e.key + 2)),
    ];
    final bs = [for (final e in limits.entries) budget(800 + e.key, categories[e.key], e.value, '0')];
    final prefs = Map<String, Object>.from(baseCache())
      ..['cache_transactions'] = jsonEncode({'transactions': txns, 'currency_symbol': '₹'})
      ..['cache_budgets'] = jsonEncode({'budgets': bs, 'overall': {'amount': '20000.00'}, 'currency_symbol': '₹'});
    return shot(t, 'budgets_many', const BudgetsScreen(), prefs: prefs, size: const Size(390, 1500));
  });
  testWidgets('home_near_limit', (t) => shot(t, 'home_near_limit', const DashboardScreen(), prefs: _nearLimitPrefs(), size: const Size(390, 2600)));
  // Edit Home: picking a tile shows the toolbar; picking a card, Short / Full and More.
  Future<void> startEdit(WidgetTester t) async {
    await _homeToEnd(t);
    await t.tap(find.text('Edit Home'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    _homeScroll(t).position.jumpTo(0);
    await t.pump(const Duration(milliseconds: 300));
  }
  testWidgets('home_edit', (t) => shot(t, 'home_edit', const DashboardScreen(), prefs: _nearLimitPrefs(),
      size: const Size(390, 2400), act: (t) async {
    await startEdit(t);
    await t.tap(find.bySemanticsLabel('Edit Daily average'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }));
  testWidgets('home_edit_main', (t) => shot(t, 'home_edit_main', const DashboardScreen(), prefs: _nearLimitPrefs(),
      size: const Size(390, 900), act: (t) async {
    await startEdit(t);
    await t.tap(find.bySemanticsLabel('Edit the main number'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }));
  testWidgets('home_editor', (t) => shot(t, 'home_editor', const DashboardScreen(), prefs: _nearLimitPrefs(),
      size: const Size(390, 1000), act: (t) async {
    await startEdit(t);
    await _homeToEnd(t);
    await t.tap(find.bySemanticsLabel('Edit Worth knowing'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.bySemanticsLabel('More options'));
    await t.pump();
      await t.pump(const Duration(milliseconds: 600));
  }));
  testWidgets('home_gallery', (t) => shot(t, 'home_gallery', const DashboardScreen(), prefs: _nearLimitPrefs(),
      size: const Size(390, 1000), act: (t) async {
    await startEdit(t);
    await _homeToEnd(t);
    await t.tap(find.text('Add a tile or card'));
    await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.text('Saving').last);
    await t.pump();
      await t.pump(const Duration(milliseconds: 600));
  }));
  // Home: Where you spent (Places) — the card as it comes (Map), its other looks, the tiles,
  // turned off, and the gallery's Places tab.
  Map<String, Object> placesHome(List<HomeItem> items, {bool on = true}) => {
        ...(on ? placesCache() : baseCache()),
        'home_layout': jsonEncode(
            HomeLayout(setUp: true, top: const HomeTopConfig(size: 'compact', views: [0]), items: items).toJson()),
      };
  testWidgets('home_places', (t) => shot(t, 'home_places', const DashboardScreen(), size: const Size(390, 1500),
      prefs: placesHome([
        HomeLayout.tile('topplace'),
        HomeLayout.tile('placecount'),
        HomeLayout.block('places', full: true),
      ])));
  testWidgets('home_recent_places', (t) => shot(t, 'home_recent_places', const DashboardScreen(), size: const Size(390, 1000),
      prefs: placesHome([HomeLayout.block('recent', full: true)])));
  for (final st in ['list', 'one']) {
    testWidgets('home_places_$st', (t) => shot(t, 'home_places_$st', const DashboardScreen(), size: const Size(390, 1100),
        prefs: placesHome([HomeItem.block(HomeLayout.card('places', style: st), big: true)])));
  }
  testWidgets('home_places_short', (t) => shot(t, 'home_places_short', const DashboardScreen(), size: const Size(390, 1000),
      prefs: placesHome([HomeLayout.block('places'), HomeLayout.tile('placecount', wide: true)])));
  testWidgets('home_places_off', (t) => shot(t, 'home_places_off', const DashboardScreen(), size: const Size(390, 1000),
      prefs: placesHome([HomeLayout.tile('topplace'), HomeLayout.tile('placecount'), HomeLayout.block('places', full: true)], on: false)));
  testWidgets('home_gallery_places', (t) => shot(t, 'home_gallery_places', const DashboardScreen(), prefs: placesCache(),
      size: const Size(390, 1000), act: (t) async {
    await startEdit(t);
    await _homeToEnd(t);
    await t.tap(find.text('Add a tile or card'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.text('Places').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
  }));
  // The setup: the invite, then its three steps.
  for (final step in [0, 1, 2]) {
    testWidgets('home_setup_$step', (t) => shot(t, 'home_setup_$step', const DashboardScreen(), prefs: _nearLimitPrefs(),
        size: const Size(390, 1000), act: (t) async {
      await t.tap(find.text('Set up Home'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      if (step > 0) {
        await t.tap(find.text('Save more'));
        await t.pump(const Duration(milliseconds: 200));
        await t.tap(find.text('Next'));
        await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      }
      if (step > 1) {
        await t.tap(find.text('Next'));
        await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      }
    }));
  }
  testWidgets('home_insights_list', (t) => shot(t, 'home_insights_list', const DashboardScreen(), size: const Size(390, 900), prefs: {
        ..._nearLimitPrefs(),
        'home_layout': jsonEncode(HomeLayout(setUp: true, items: [
          HomeItem.block(HomeLayout.card('insights', style: 'list', count: 4, show: {'habit': false}), big: true),
        ]).toJson()),
      }, act: (t) async {
        await _homeToEnd(t);
        await t.pump(const Duration(milliseconds: 600));
      }));
  // Each pack from the setup, and every tile wide.
  for (final p in HomeLayout.packs) {
    testWidgets('home_pack_${p.id}', (t) => shot(t, 'home_pack_${p.id}', const DashboardScreen(), size: const Size(390, 2000), prefs: {
          ..._nearLimitPrefs(),
          'home_layout': jsonEncode(p.layout.toJson()),
        }));
  }
  testWidgets('home_tiles_all', (t) => shot(t, 'home_tiles_all', const DashboardScreen(), size: const Size(390, 3600), prefs: {
        ..._nearLimitPrefs(),
        'home_layout': jsonEncode(HomeLayout(setUp: true, top: const HomeTopConfig(size: 'compact', views: [0]), items: [
          for (final s in HomeLayout.tiles) HomeLayout.tile(s.id, wide: HomeLayout.tiles.indexOf(s) % 3 == 0),
        ]).toJson()),
      }));
  // An old saved Home (cards only) and the compact top card.
  testWidgets('home_old_layout', (t) => shot(t, 'home_old_layout', const DashboardScreen(), size: const Size(390, 1600), prefs: {
        ..._nearLimitPrefs(),
        'home_layout': jsonEncode({
          'lens': 0,
          'cards': [
            {'id': 'pace', 'style': 'bars'},
            {'id': 'recent', 'style': 'compact', 'count': 3},
          ],
          'top': {'color': 'white', 'number': 'left'},
        }),
      }));
  testWidgets('home_site', (t) => shot(t, 'home_site', const DashboardScreen(), prefs: _nearLimitPrefs()));
  // Home scrolled to the end (Recent, Worth knowing), for the website.
  testWidgets('home_insights', (t) => shot(t, 'home_insights', const DashboardScreen(), prefs: _nearLimitPrefs(), act: (t) async {
        await _homeToEnd(t);
        await t.pump(const Duration(milliseconds: 600));
      }));
  testWidgets('home_watch_over', (t) {
    final now = DateTime.now();
    String d(int day) => DateTime(now.year, now.month, day.clamp(1, now.day), 12).toUtc().toIso8601String();
    // Like the reported screen: 111%, 86%, 69%, 61% and two at 0%.
    final spend = {0: 11156.0, 2: 3015.0, 3: 5847.0, 4: 3381.0};
    final limits = {0: '10000', 2: '3500', 3: '8500', 4: '5500', 5: '500', 6: '1500'};
    // Spread over the month in uneven pieces, so the money-left chart has a real shape.
    var id = 900;
    final txns = [
      for (final e in spend.entries)
        // Travel has the most entries, so it comes first among the budgets to watch.
        for (var k = 1, n = e.key == 2 ? 12 : 8; k <= n; k++)
          txn(id++, (e.value / n * (k.isEven ? 1.3 : 0.7)).toStringAsFixed(0), 'expense', categories[e.key], 'x',
              d((k * 3 + e.key) % 26 + 1)),
    ];
    final bs = [for (final e in limits.entries) budget(800 + e.key, categories[e.key], e.value, '0')];
    final prefs = Map<String, Object>.from(baseCache())
      ..['cache_transactions'] = jsonEncode({'transactions': txns, 'currency_symbol': '₹'})
      ..['cache_budgets'] = jsonEncode({'budgets': bs, 'overall': {'amount': '20000.00'}, 'currency_symbol': '₹'});
    return shot(t, 'home_watch_over', const DashboardScreen(), prefs: prefs, size: const Size(390, 2600));
  });
  // "Budgets" on Home with none set, and with every budget well within its limit.
  for (final none in [true, false]) {
    testWidgets(none ? 'home_no_budget' : 'home_budgets_ok', (t) {
      final bs = none ? const [] : [budget(801, categories[0], '90000', '0'), budget(802, categories[2], '50000', '0')];
      final prefs = Map<String, Object>.from(baseCache())
        ..['cache_budgets'] = jsonEncode({'budgets': bs, 'overall': {'amount': '0'}, 'currency_symbol': '₹'});
      return shot(t, none ? 'home_no_budget' : 'home_budgets_ok', const DashboardScreen(),
          prefs: prefs, size: const Size(390, 2600));
    });
  }
  testWidgets('budgets_dragging', (t) => shot(t, 'budgets_dragging', const BudgetsScreen(), act: (t) async {
        final g = await t.startGesture(t.getTopLeft(find.byType(BudgetDeck)) + const Offset(200, 120));
        for (var k = 0; k < 10; k++) {
          await g.moveBy(const Offset(-16, 0));
          await t.pump(const Duration(milliseconds: 16));
        }
        // Keep the finger down while the screenshot is taken.
        addTearDown(() => g.up());
      }));
  testWidgets('budgets_scrub', (t) => shot(t, 'budgets_scrub', const BudgetsScreen(), act: (t) async {
        final at = t.getTopLeft(find.byType(BudgetDeck)) + const Offset(60, 170);
        final g = await t.startGesture(at);
        await t.pump(const Duration(milliseconds: 700));
        for (var k = 0; k < 12; k++) {
          await g.moveBy(const Offset(12, 0));
          await t.pump(const Duration(milliseconds: 16));
        }
        addTearDown(() => g.up());
      }));
  testWidgets('budget_form', (t) => shot(t, 'budget_form', const BudgetsScreen(), act: (t) async {
        await t.tap(find.byTooltip('New budget'));
      }));
  testWidgets('budget_detail', (t) => shot(t, 'budget_detail', const BudgetsScreen(), act: (t) async {
        await t.tapAt(t.getTopLeft(find.byType(BudgetDeck)) + const Offset(120, 140));
      }));
  testWidgets('reports', (t) => shot(t, 'reports', const ReportsScreen(), scaffold: false, size: const Size(390, 1800)));
  testWidgets('categories', (t) => shot(t, 'categories', const CategoriesScreen(), scaffold: false));
  testWidgets('split', (t) => shot(t, 'split', SplitGroupsScreen(onBack: () {}), scaffold: false));
  testWidgets('group_detail', (t) => shot(t, 'group_detail', const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'), scaffold: false));
  testWidgets('group_members', (t) => shot(t, 'group_members',
      const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'), scaffold: false, size: const Size(390, 1200), act: (t) async {
        await t.tap(find.text('Members').first);
        for (var k = 0; k < 22; k++) {
          await t.pump(const Duration(milliseconds: 40));
        }
      }));
  testWidgets('group_balances', (t) => shot(t, 'group_balances',
      const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'), scaffold: false, act: (t) async {
        await t.tap(find.text('Balances').first);
        for (var k = 0; k < 22; k++) {
          await t.pump(const Duration(milliseconds: 40));
        }
      }));
  testWidgets('group_invite', (t) => shot(t, 'group_invite',
      GroupInviteScreen(
        groupId: 1,
        groupName: 'Goa Trip',
        inviteToken: 'abc',
        myUsername: 'abdulla',
        members: List<Map<String, dynamic>>.from(groupDetail['members'] as List),
        pendingInvites: List<Map<String, dynamic>>.from(groupDetail['pending_invites'] as List),
      ),
      scaffold: false, size: const Size(390, 1000)));
  testWidgets('group_detail_scrolled', (t) => shot(t, 'group_detail_scrolled',
      const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'), scaffold: false, act: (t) async {
        await t.drag(find.text('Activity').last, const Offset(0, -500));
        await t.pump(const Duration(milliseconds: 800));
      }));
  testWidgets('friends', (t) => shot(t, 'friends', FriendsScreen(onBack: () {}), scaffold: false));
  testWidgets('group_balances', (t) => shot(t, 'group_balances', const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'),
      scaffold: false, act: (t) => t.tap(find.text('Balances'))));
  testWidgets('group_settle', (t) => shot(t, 'group_settle', const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'),
      scaffold: false, act: (t) async {
        await t.tap(find.text('Settle up').first);
        await t.pump(const Duration(milliseconds: 600));
      }));
  testWidgets('group_settings', (t) => shot(t, 'group_settings', const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'),
      scaffold: false, size: const Size(390, 1000), act: (t) async {
        await t.tap(find.byIcon(Icons.tune_rounded));
        await t.pump(const Duration(milliseconds: 600));
      }));
  testWidgets('sheet_group_expense', (t) => shot(t, 'sheet_group_expense', const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'),
      scaffold: false, act: (t) => t.tap(find.text('Add expense'))));
  testWidgets('split_category', (t) => shot(t, 'split_category', const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'),
      scaffold: false, act: (t) async {
        await t.tap(find.text('Add expense'));
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 120));
        }
        await t.tap(find.byIcon(Icons.expand_more_rounded).first);
      }));
  testWidgets('sheet_new_group', (t) => shot(t, 'sheet_new_group', SplitGroupsScreen(onBack: () {}),
      scaffold: false, act: (t) async {
        await t.tap(find.byTooltip('New group'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 700));
        await t.pump(const Duration(milliseconds: 700));
        await t.enterText(find.byType(TextField).first, 'Goa Trip');
        await t.pump(const Duration(milliseconds: 400));
      }));
  // The website's Home shots (run with --dart-define=ACCENT=i for each app colour). Each prints
  // where its parts are ("AREA name x,y,w,h") for the website's what's-this boxes.
  Map<String, Object> sitePrefs([HomeLayout? l]) => {
        ..._nearLimitPrefs(),
        'home_layout': jsonEncode((l ?? HomeLayout.standard.copyWith(setUp: true)).toJson()),
      };
  void area(WidgetTester t, String name, Finder f) {
    if (f.evaluate().isEmpty) return debugPrint('AREA $name missing');
    final r = t.getRect(f.first);
    debugPrint('AREA $name ${r.left.round()},${r.top.round()},${r.width.round()},${r.height.round()}');
  }
  Finder sem(String label) => find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}'));
  testWidgets('site_home', (t) => shot(t, 'site_home', const DashboardScreen(), prefs: sitePrefs(), act: (t) async {
        area(t, 'monthTab', find.bySemanticsLabel('Month'));
        area(t, 'youcan', find.text('You can spend'));
        area(t, 'chipLeft', find.textContaining('left of'));
        area(t, 'gone', find.textContaining('days gone'));
        area(t, 'add', sem('Add expense'));
        area(t, 'dailyavg', sem('Daily average:'));
        area(t, 'year', sem('Saved this year:'));
      }));
  for (final v in ['Week', 'Today']) {
    testWidgets('site_home_${v.toLowerCase()}', (t) => shot(t, 'site_home_${v.toLowerCase()}', const DashboardScreen(),
        prefs: sitePrefs(), act: (t) async {
          await t.tap(find.bySemanticsLabel(v));
          await t.pumpAndSettle();
        }));
  }
  // The website's spend map shot. The map has no tiles in tests (no network): the website's
  // tool draws streets where the map's plain background shows ("AREA map" says where).
  testWidgets('site_spend_map', (t) => shot(t, 'site_spend_map', const TransactionListScreen(), prefs: placesCache(),
      act: (t) async {
        await t.tap(find.bySemanticsLabel('Where you spent: open the map'));
        await t.pumpAndSettle();
        area(t, 'map', find.byType(SpendMap));
        area(t, 'pin', sem('Cyber Hub, Gurugram, 4 entries'));
        area(t, 'summary', find.textContaining('spent at places'));
        area(t, 'row', find.text('Connaught Place, Delhi').last);
      }));
  // The website's Activity: places on, so rows show where and the map button is there.
  testWidgets('site_activity', (t) => shot(t, 'site_activity', const TransactionListScreen(), prefs: placesCache(),
      act: (t) async {
        area(t, 'top', find.textContaining('Spent in'));
        area(t, 'search', find.byIcon(Icons.tune_rounded));
        area(t, 'map', find.bySemanticsLabel('Where you spent: open the map'));
        area(t, 'firstPlace', find.text('Cyber Hub').first);
      }));
  testWidgets('site_home_tiles', (t) => shot(t, 'site_home_tiles', const DashboardScreen(),
      prefs: sitePrefs(HomeLayout(setUp: true, top: const HomeTopConfig(size: 'compact', views: [0]), items: [
        HomeLayout.tile('dailyavg', wide: true),
        HomeLayout.tile('kept'),
        HomeLayout.tile('nospend'),
        HomeLayout.tile('avgsave', wide: true),
        HomeLayout.tile('year'),
        HomeLayout.tile('best'),
        HomeLayout.tile('streak'),
        HomeLayout.tile('rate'),
        HomeLayout.block('recent'),
      ])), act: (t) async {
        _homeScroll(t).position.jumpTo(330);
        await t.pump(const Duration(milliseconds: 300));
        for (final n in ['Daily average:', 'Kept this month:', 'No-spend days:', 'Average saving:', 'Saved this year:', 'Best month:']) {
          area(t, n, sem(n));
        }
      }));
  testWidgets('site_home_edit', (t) => shot(t, 'site_home_edit', const DashboardScreen(), prefs: sitePrefs(), act: (t) async {
        await _homeToEnd(t);
        await t.tap(find.text('Edit Home'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        _homeScroll(t).position.jumpTo(0);
        await t.pump(const Duration(milliseconds: 500));
        _homeScroll(t).position.jumpTo(0);
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        area(t, 'settings', find.bySemanticsLabel('Home settings'));
        area(t, 'done', find.bySemanticsLabel('Done editing Home'));
        area(t, 'hint', find.text('Touch and hold to change order.'));
        area(t, 'editMain', find.bySemanticsLabel('Edit the main number'));
        area(t, 'handle', find.byKey(const ValueKey('home-size-handle')));
        area(t, 'minus', sem('Hide Daily average'));
        final tile = find.ancestor(of: find.text('Daily average'), matching: find.byType(HomeSelectFrame)).first;
        area(t, 'tile', tile);
        area(t, 'tileHandle', find.descendant(of: tile, matching: find.byKey(const ValueKey('home-size-handle'))));
      }));
  testWidgets('home_edit_undo_redo', (t) => shot(t, 'home_edit_undo_redo', const DashboardScreen(), prefs: sitePrefs(), act: (t) async {
        await _homeToEnd(t);
        await t.tap(find.text('Edit Home'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        _homeScroll(t).position.jumpTo(0);
        await t.pump(const Duration(milliseconds: 500));
        final tile = find.ancestor(of: find.text('Daily average'), matching: find.byType(HomeSelectFrame));
        expect(tile, findsWidgets);
        await t.tap(sem('Hide Daily average'));
        await t.pump(const Duration(milliseconds: 500));
        _homeScroll(t).position.jumpTo(0);
        await t.pump();
        expect(tile, findsNothing);
        await t.tap(find.byKey(const ValueKey('home-undo')));
        await t.pump(const Duration(milliseconds: 500));
        expect(tile, findsWidgets);
        await t.tap(find.byKey(const ValueKey('home-redo')));
        await t.pump(const Duration(milliseconds: 500));
        _homeScroll(t).position.jumpTo(0);
        await t.pump();
        expect(tile, findsNothing);
        await t.tap(find.byKey(const ValueKey('home-undo')));
        await t.pump(const Duration(milliseconds: 500));
        expect(tile, findsWidgets);
        await t.pump(const Duration(seconds: 6));
      }));
  testWidgets('site_home_edit_tiles', (t) => shot(t, 'site_home_edit_tiles', const DashboardScreen(), prefs: sitePrefs(), act: (t) async {
        await _homeToEnd(t);
        await t.tap(find.text('Edit Home'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        _homeScroll(t).position.jumpTo(420);
        await t.pump(const Duration(milliseconds: 500));
        area(t, 'hide', sem('Hide Saved this year'));
        area(t, 'handle', find.byKey(const ValueKey('home-size-handle')));
        area(t, 'editCard', find.bySemanticsLabel(RegExp('^Edit ')));
      }));
  testWidgets('site_home_locked', (t) => shot(t, 'site_home_locked', const DashboardScreen(), prefs: sitePrefs(HomeLayout.standard.copyWith(setUp: true, locked: true)), act: (t) async {
        await _homeToEnd(t);
        area(t, 'locked', find.text('Home is locked · Unlock in Settings'));
      }));
  for (final step in [0, 2]) {
    testWidgets('site_home_setup_$step', (t) => shot(t, 'site_home_setup_$step', const DashboardScreen(),
        prefs: _nearLimitPrefs(), act: (t) async {
          await t.tap(find.text('Set up Home'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 600));
          await t.tap(find.text('Save more'));
          await t.pump(const Duration(milliseconds: 200));
          if (step == 2) {
            for (var i = 0; i < 2; i++) {
              await t.tap(find.text('Next'));
              await t.pump();
              await t.pump(const Duration(milliseconds: 600));
            }
            await t.tap(find.text('Saving').last);
            await t.pump();
            await t.pump(const Duration(milliseconds: 600));
          }
        }));
  }
  testWidgets('site_home_insights', (t) => shot(t, 'site_home_insights', const DashboardScreen(), prefs: sitePrefs(), act: (t) async {
        await _homeToEnd(t);
        await t.pump(const Duration(milliseconds: 600));
        area(t, 'recent', find.text('Recent'));
        area(t, 'worth', find.text('Worth knowing'));
        area(t, 'edit', find.text('Edit Home'));
      }));
  testWidgets('sheet_budget', (t) => shot(t, 'sheet_budget', const BudgetsScreen(),
      act: (t) => t.tap(find.byTooltip('New budget'))));
}

/// Budgets over and close to their limits, spread over this month (Home with Worth knowing).
ScrollableState _homeScroll(WidgetTester t) => t.state<ScrollableState>(
    find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);

/// Home scrolled to its end (the list is built as it scrolls, so jump until it stops growing).
Future<void> _homeToEnd(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    final s = _homeScroll(t);
    s.position.jumpTo(s.position.maxScrollExtent);
    await t.pump(const Duration(milliseconds: 100));
  }
}

Map<String, Object> _nearLimitPrefs() {
    final now = DateTime.now();
    String d(int day) => DateTime(now.year, now.month, day.clamp(1, now.day), 12).toUtc().toIso8601String();
    // Like the reported screen: 111%, 86%, 69%, 61% and two at 0%.
    final spend = {0: 11156.0, 2: 3015.0, 3: 5847.0, 4: 3381.0};
    final limits = {0: '10000', 2: '3500', 3: '8500', 4: '5500', 5: '500', 6: '1500'};
    // Spread over the month in uneven pieces, so the money-left chart has a real shape.
    var id = 900;
    final txns = [
      for (final e in spend.entries)
        // Travel has the most entries, so it comes first among the budgets to watch.
        for (var k = 1, n = e.key == 2 ? 12 : 8; k <= n; k++)
          txn(id++, (e.value / n * (k.isEven ? 1.3 : 0.7)).toStringAsFixed(0), 'expense', categories[e.key], 'x',
              d((k * 3 + e.key) % 26 + 1)),
    ];
    final bs = [for (final e in limits.entries) budget(800 + e.key, categories[e.key], e.value, '0')];
    final prefs = Map<String, Object>.from(baseCache())
      ..['cache_transactions'] = jsonEncode({'transactions': txns, 'currency_symbol': '₹'})
      ..['cache_budgets'] = jsonEncode({'budgets': bs, 'overall': {'amount': '20000.00'}, 'currency_symbol': '₹'});
  return prefs;
}
