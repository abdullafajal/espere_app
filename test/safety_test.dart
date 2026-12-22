import 'dart:convert';

import 'package:espere_app/screens/blocked_people_screen.dart';
import 'package:espere_app/screens/friends_screen.dart';
import 'package:espere_app/screens/split_group_detail_screen.dart';
import 'package:espere_app/services/api_service.dart';
import 'package:espere_app/theme/app_theme.dart';
import 'package:espere_app/widgets/safety_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const me = {'id': 1, 'username': 'abdulla', 'display_name': 'Abdulla', 'initial': 'A'};
const talib = {'id': 2, 'username': 'talib', 'display_name': 'Talib', 'initial': 'T'};
const rahul = {'id': 3, 'username': 'rahul', 'display_name': 'Rahul', 'initial': 'R'};

/// Stands in for the block, report, friends and group endpoints.
class FakeServer {
  final blocked = <int>{};
  final reports = <Map<String, dynamic>>[];
  final calls = <String>[];
  bool refuse = false;

  http.Response _json(Object body, [int code = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), code, headers: {'content-type': 'application/json'});

  Future<http.Response> handle(http.Request r) async {
    final path = r.url.path;
    calls.add('${r.method} $path');
    Map<String, dynamic> body() => jsonDecode(r.body) as Map<String, dynamic>;
    if (refuse && r.method != 'GET') return _json({'error': 'Not now.'}, 400);
    final people = [talib, rahul];
    if (path == '/api/split/blocks/' && r.method == 'GET') {
      return _json({'blocked': [for (final p in people) if (blocked.contains(p['id'])) p]});
    }
    if (path == '/api/split/blocks/') {
      blocked.add(body()['user_id'] as int);
      return _json({'message': 'ok'});
    }
    if (path.startsWith('/api/split/blocks/')) {
      blocked.remove(int.parse(path.split('/')[4]));
      return _json({'message': 'ok'});
    }
    if (path == '/api/split/reports/') {
      reports.add(body());
      if (body()['block'] == true) blocked.add(body()['user_id'] as int);
      return _json({'message': 'ok'}, 201);
    }
    if (path == '/api/split/friends/') {
      return _json({
        'friends': [for (final p in people) if (!blocked.contains(p['id'])) p],
        'pending_received': [],
        'pending_sent': [],
      });
    }
    if (path == '/api/split/groups/1/') {
      Map<String, dynamic> m(Map<String, dynamic> p, String net) =>
          {...p, 'net_balance': net, 'is_accepted': true, 'is_blocked': blocked.contains(p['id'])};
      return _json({
        'group': {
          'id': 1, 'name': 'Goa Trip', 'icon': 'flight', 'color': '#FF6B6B', 'created_by_id': 2,
          'my_net_balance': '500.00', 'members_can_invite': false, 'pending_invites': [],
          'members': [m(me, '500.00'), m(talib, '-500.00'), m(rahul, '0.00')],
          'recent_expenses': [], 'settlements': [],
          'simplified_debts': [
            {'from_user': 'Talib', 'from_user_id': 2, 'to_user': 'Abdulla', 'to_user_id': 1, 'amount': '500.00'}
          ],
        }
      });
    }
    return _json({}, 404);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeServer server;

  setUp(() {
    server = FakeServer();
    SharedPreferences.setMockInitialValues({'cache_user': jsonEncode(me)});
    for (final name in ['dev.fluttercommunity.plus/connectivity', 'plugins.it_nomads.com/flutter_secure_storage']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Runs [body] with [screen] on a tall phone and the fake server behind it.
  Future<void> onScreen(WidgetTester t, Widget screen, Future<void> Function() body) =>
      http.runWithClient(() async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(600, 1400);
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: screen));
        await settle(t);
        await body();
        for (var i = 0; i < 6; i++) {
          await settle(t); // until the toast is gone
        }
        await t.pumpWidget(const SizedBox());
      }, () => MockClient(server.handle));

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await settle(t);
  }

  test('people come from the server\'s user data', () {
    expect(Person.of(talib)?.name, 'Talib');
    expect(Person.of({'id': 5, 'username': 'neha'})?.name, 'neha');
    expect(Person.of(null), isNull);
    expect(Person.of({'username': 'x'}), isNull);
  });

  test('the ⋮ offers Unblock for someone blocked, else Block', () {
    expect(safetyMenuItems().map((i) => i.value), ['report', 'block']);
    expect(safetyMenuItems(blocked: true).map((i) => i.value), ['report', 'unblock']);
  });

  test('the server\'s words reach the person', () async {
    server.refuse = true;
    await http.runWithClient(() async {
      expect((await ApiService.blockUser(2)).error, 'Not now.');
      expect((await ApiService.unblockUser(2)).error, 'Not now.');
      expect((await ApiService.reportUser(2, reason: 'spam')).error, 'Not now.');
    }, () => MockClient(server.handle));
    await http.runWithClient(() async {
      expect((await ApiService.blockUser(2)).error, 'Connection error.');
      expect((await ApiService.getBlockedUsers()).isSuccess, isFalse);
    }, () => MockClient((_) async => throw http.ClientException('offline')));
  });

  testWidgets('Friends: block asks first, then the friend goes', (t) async {
    await onScreen(t, const FriendsScreen(), () async {
      await tap(t, find.byTooltip('Options for Talib'));
      await tap(t, find.text('Block'));
      expect(find.text('Block Talib?'), findsOneWidget);
      expect(find.textContaining('Every balance stays the same'), findsOneWidget);
      expect(server.blocked, isEmpty);
      await tap(t, find.text('Cancel'));
      expect(server.blocked, isEmpty);

      await tap(t, find.byTooltip('Options for Talib'));
      await tap(t, find.text('Block'));
      await tap(t, find.text('Block'));
      await settle(t);
      await settle(t);
      expect(server.blocked, {2});
      expect(find.byTooltip('Options for Talib'), findsNothing);
      expect(find.byTooltip('Options for Rahul'), findsOneWidget);
    });
  });

  testWidgets('Friends: a refused block keeps the sheet and the friend', (t) async {
    server.refuse = true;
    await onScreen(t, const FriendsScreen(), () async {
      await tap(t, find.byTooltip('Options for Talib'));
      await tap(t, find.text('Block'));
      await tap(t, find.text('Block'));
      expect(find.text('Block Talib?'), findsOneWidget);
      expect(find.text('Not now.'), findsOneWidget);
    });
  });

  testWidgets('Friends: report needs a reason; note and block are optional', (t) async {
    await onScreen(t, const FriendsScreen(), () async {
      await tap(t, find.byTooltip('Options for Rahul'));
      await tap(t, find.text('Report'));
      for (final (_, label) in reportReasons) {
        expect(find.text(label), findsOneWidget);
      }
      await tap(t, find.text('Choose a reason'));
      expect(server.reports, isEmpty);
      await tap(t, find.text('Scam or fraud'));
      await t.enterText(find.byType(TextField), ' Asked for my PIN ');
      await tap(t, find.text('Send report'));
      expect(server.reports, [
        {'user_id': 3, 'reason': 'scam', 'note': 'Asked for my PIN', 'block': false}
      ]);
      expect(find.byTooltip('Options for Rahul'), findsOneWidget);
    });
  });

  testWidgets('Group: report and block, the balance stays, then unblock', (t) async {
    await onScreen(t, const SplitGroupDetailScreen(groupId: 1, groupName: 'Goa Trip'), () async {
      await tap(t, find.bySemanticsLabel('Group settings'));
      expect(find.byTooltip('Options for Talib'), findsOneWidget);
      await tap(t, find.byTooltip('Options for Talib'));
      expect(find.text('Remind'), findsOneWidget);
      await tap(t, find.text('Report'));
      await tap(t, find.text('Harassment or bullying'));
      await tap(t, find.text('Also block Talib'));
      await tap(t, find.text('Send report'));
      expect(server.reports.single, {'user_id': 2, 'reason': 'harassment', 'note': '', 'group_id': 1, 'block': true});
      await settle(t);
      expect(find.textContaining(RegExp(r'^Blocked · Admin · Owes .*500')), findsOneWidget);

      await tap(t, find.byTooltip('Options for Talib'));
      expect(find.text('Remind'), findsNothing);
      await tap(t, find.text('Unblock'));
      expect(server.blocked, isEmpty);
      expect(find.textContaining('Blocked ·'), findsNothing);
    });
  });

  testWidgets('Blocked people: lists them and unblocks', (t) async {
    server.blocked.addAll({2, 3});
    await onScreen(t, const BlockedPeopleScreen(), () async {
      expect(find.text('Talib'), findsOneWidget);
      await tap(t, find.text('Unblock').first);
      expect(server.blocked, {3});
      expect(find.text('Talib'), findsNothing);
      await tap(t, find.text('Unblock'));
      expect(find.text('No one is blocked'), findsOneWidget);
    });
  });
}
