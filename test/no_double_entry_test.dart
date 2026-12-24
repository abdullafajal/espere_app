import 'dart:convert';

import 'package:espere_app/models/category.dart';
import 'package:espere_app/models/transaction.dart';
import 'package:espere_app/services/auto_capture_channel.dart';
import 'package:espere_app/services/auto_capture_store.dart';
import 'package:espere_app/services/auto_expense_service.dart';
import 'package:espere_app/services/cache_service.dart';
import 'package:espere_app/services/places.dart';
import 'package:espere_app/services/sync_service.dart';
import 'package:espere_app/services/transaction_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final other = CategoryModel(id: 1, name: 'Other', icon: 'category', color: '#000000', isSystem: true);
final transport = CategoryModel(id: 2, name: 'Transportation', icon: 'car', color: '#000000', isSystem: true);

/// The transactions part of the server, as montra does it (one entry per `local_id`).
class Server {
  final rows = <int, Map<String, dynamic>>{};
  final byLocalId = <String, int>{};
  final calls = <String>[];
  int _next = 100;

  /// Saves the next new entry but its answer never arrives.
  int loseAnswers = 0;

  /// Runs after a new entry is saved, before its answer goes out.
  Future<void> Function()? meanwhile;

  http.Response _json(Object b, [int code = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(b)), code, headers: {'content-type': 'application/json'});

  Future<http.Response> handle(http.Request r) async {
    final p = r.url.path;
    if (!p.startsWith('/api/transactions/')) return _json({}, 503);
    if (r.method != 'GET') calls.add(r.method);
    if (r.method == 'GET') {
      return _json({'transactions': rows.values.toList(), 'currency_symbol': '₹'});
    }
    Map<String, dynamic> apply(Map<String, dynamic> row) {
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      for (final k in ['amount', 'type', 'date', 'notes', 'payment_method', 'latitude', 'longitude', 'place']) {
        if (b.containsKey(k)) row[k] = b[k];
      }
      if (b.containsKey('category_id')) row['category'] = (b['category_id'] == 2 ? transport : other).toJson();
      return row;
    }

    if (r.method == 'POST') {
      final key = (jsonDecode(r.body) as Map)['local_id'] as String?;
      final id = byLocalId[key] ?? _next++;
      rows[id] ??= apply({'id': id});
      if (key != null) byLocalId[key] = id;
      final answer = _json({'transaction': rows[id]}, 201);
      if (loseAnswers > 0) {
        loseAnswers--;
        throw http.ClientException('connection lost');
      }
      final m = meanwhile;
      meanwhile = null;
      await m?.call();
      return answer;
    }
    final id = int.parse(p.split('/')[3]);
    if (!rows.containsKey(id)) return _json({}, 404);
    if (r.method == 'DELETE') {
      rows.remove(id);
      return _json({});
    }
    return _json({'transaction': apply(rows[id]!)});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Server server;

  setUp(() {
    server = Server();
    SyncService.transactionIdRemap.clear();
    SharedPreferences.setMockInitialValues({
      'cache_transactions': jsonEncode({'transactions': [], 'currency_symbol': '₹'}),
    });
    for (final c in ['home_widget', 'dev.fluttercommunity.plus/connectivity', 'plugins.it_nomads.com/flutter_secure_storage']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
  });

  Future<void> online(Future<void> Function() body) =>
      http.runWithClient(body, () => MockClient(server.handle));

  /// Syncs until nothing waits (TransactionStore also starts syncs of its own).
  Future<void> settle({int times = 1}) async {
    for (var i = 0; i < 60; i++) {
      await SyncService.syncAll();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if ((await CacheService.getSyncQueue()).isEmpty && i >= times) return;
    }
  }

  Future<List<TransactionModel>> phone() async => [
        for (final t in (await CacheService.getCachedTransactions())!['transactions'] as List)
          TransactionModel.fromJson(Map<String, dynamic>.from(t as Map)),
      ];

  /// The petrol payment, queued but not sent yet.
  Future<int> petrol({DateTime? at}) async {
    SyncService.paused = true;
    final id = await TransactionStore.create(
        amount: 891.63, type: 'expense', category: other, paymentMethod: 'card', date: at);
    return id;
  }

  Future<void> edit(int id) async => TransactionStore.update(
      old: (await TransactionStore.find(id))!,
      amount: 891.63,
      type: 'expense',
      category: transport,
      date: (await TransactionStore.find(id))!.date,
      paymentMethod: 'card',
      notes: 'Petrol');

  void one({String notes = 'Petrol', String category = 'Transportation'}) {
    expect(server.rows.length, 1);
    expect(server.rows.values.single['notes'], notes);
    expect((server.rows.values.single['category'] as Map)['name'], category);
  }

  Future<void> onePhone() async {
    final list = await phone();
    expect(list.map((t) => t.notes), ['Petrol']);
    expect(list.single.id, server.rows.keys.single);
    expect(await CacheService.getSyncQueue(), isEmpty);
  }

  tearDown(() => SyncService.paused = false);

  test('the answer got lost, then it was edited: still one entry, with the edit', () async {
    await online(() async {
      final id = await petrol();
      server.loseAnswers = 1;
      SyncService.paused = false;
      await SyncService.syncAll();
      expect(server.rows.length, 1, reason: 'the server has it, the phone does not know');
      await edit(id);
      await settle();
      one();
      await onePhone();
    });
  });

  test('the answer got lost, then it was deleted: it does not come back', () async {
    await online(() async {
      final id = await petrol();
      server.loseAnswers = 1;
      SyncService.paused = false;
      await SyncService.syncAll();
      await TransactionStore.remove(id);
      expect(await phone(), isEmpty);
      await settle();
      expect(server.rows, isEmpty);
      expect(await phone(), isEmpty);
    });
  });

  test('edited while it was being sent', () async {
    await online(() async {
      final id = await petrol();
      server.meanwhile = () => edit(id);
      SyncService.paused = false;
      await settle();
      one();
      await onePhone();
    });
  });

  test('deleted while it was being sent', () async {
    await online(() async {
      final id = await petrol();
      server.meanwhile = () => TransactionStore.remove(id);
      SyncService.paused = false;
      await settle();
      expect(server.rows, isEmpty);
      expect(await phone(), isEmpty);
    });
  });

  test('edited with the old id after it was sent', () async {
    await online(() async {
      final id = await petrol();
      final before = (await TransactionStore.find(id))!;
      SyncService.paused = false;
      await settle();
      await TransactionStore.update(
          old: before, amount: 891.63, type: 'expense', category: transport, date: before.date, notes: 'Petrol');
      await settle();
      one();
      await onePhone();
    });
  });

  test('never sent: an edit joins it and a delete cancels it', () async {
    await online(() async {
      final id = await petrol();
      await edit(id);
      expect((await CacheService.getSyncQueue()).length, 1);
      final second = await petrol();
      await TransactionStore.remove(second);
      expect((await CacheService.getSyncQueue()).length, 1);
      SyncService.paused = false;
      await settle();
      one();
      expect(server.calls, ['POST']);
      await onePhone();
    });
  });

  test('two payments of the same amount in the same minute both stay', () async {
    await online(() async {
      final at = DateTime.now();
      await petrol(at: at);
      await petrol(at: at);
      SyncService.paused = false;
      await settle();
      expect(server.rows.length, 2);
      expect((await phone()).length, 2);
    });
  });

  test('many changes to the queue at once lose nothing', () async {
    await Future.wait([
      for (var i = 0; i < 20; i++)
        CacheService.addToSyncQueue({'id': 'k$i', 'action': 'create', 'entity': 'budget'}),
    ]);
    await Future.wait([
      for (var i = 0; i < 10; i++) CacheService.removeFromSyncQueue('k$i'),
      for (var i = 20; i < 25; i++)
        CacheService.addToSyncQueue({'id': 'k$i', 'action': 'create', 'entity': 'budget'}),
    ]);
    expect((await CacheService.getSyncQueue()).map((o) => o['id']), [for (var i = 10; i < 25; i++) 'k$i']);
  });

  group('the place of a payment added by itself', () {
    late AutoCaptureStore store;
    setUp(() async {
      store = await AutoCaptureStore.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
      AutoExpenseService.debugUse(store);
      // As AutoExpenseService.init does in the app.
      SyncService.onTransactionIdChanged = AutoExpenseService.onTransactionIdChanged;
      Places.debugHere = const PlaceFix(28.4595, 77.0266, 'Sector 29, Gurugram');
    });
    tearDown(() async {
      Places.debugHere = null;
      Places.debugWait = Duration.zero;
      AutoCaptureChannel.debugSavedPlaces = null;
      AutoExpenseService.placeRetryAfter = const Duration(seconds: 20);
      SyncService.onTransactionIdChanged = null;
      AutoExpenseService.debugUse(null);
      await store.db.close();
    });

    Future<int> auto({int minsAgo = 3, bool tagged = true}) async {
      final id = await petrol(at: DateTime.now().subtract(Duration(minutes: minsAgo)));
      if (tagged) {
        await store.putEntry(AutoEntryRow(txnId: id, source: 'SMS', addedAt: DateTime.now().millisecondsSinceEpoch));
      }
      SyncService.paused = false;
      return id;
    }

    Future<String> placeOf(int id) async => (await TransactionStore.find(id))!.place;

    test('is saved when Espere is opened soon after', () async {
      await online(() async {
        final id = await auto();
        await AutoExpenseService.addPlaces();
        expect(await placeOf(id), 'Sector 29, Gurugram');
        await settle();
        expect(server.rows.length, 1);
        expect(server.rows.values.single['place'], 'Sector 29, Gurugram');
      });
    });

    test('is left alone for payments older than a day, hand-added ones and in the background', () async {
      await online(() async {
        final old = await auto(minsAgo: 25 * 60);
        final hand = await auto(tagged: false);
        await AutoExpenseService.addPlaces();
        expect(await placeOf(old), '');
        expect(await placeOf(hand), '');
        final id = await auto();
        SyncService.paused = true;
        await AutoExpenseService.addPlaces();
        expect(await placeOf(id), '');
      });
    });

    test('is saved whenever Espere opens; long after paying the receipt says so', () async {
      await online(() async {
        final soon = await auto();
        final late = await auto(minsAgo: 38);
        await AutoExpenseService.addPlaces();
        expect(await placeOf(soon), 'Sector 29, Gurugram');
        expect(await placeOf(late), 'Sector 29, Gurugram');
        final t = (await TransactionStore.find(late))!;
        expect(await AutoExpenseService.latePlaces(), {t.date.millisecondsSinceEpoch});
        // Seen and saved by hand: it is right now.
        await TransactionStore.update(
            old: t, amount: 891.63, type: 'expense', category: other, date: t.date, place: PlaceFix.of(t)!.toJson());
        expect(await AutoExpenseService.latePlaces(), isEmpty);
        await settle();
      });
    });

    test('"Save place" on the notification wins over where Espere is opened', () async {
      await online(() async {
        final id = await auto(minsAgo: 200);
        await settle(); // it has its real id by now, the notification knows the old one
        await Places.remember(const PlaceFix(28.5, 77.1, 'CD Chowk, Gurugram'));
        AutoCaptureChannel.debugSavedPlaces = [
          {'entryId': id, 'latitude': 28.5, 'longitude': 77.1},
          {'entryId': 42, 'latitude': 1.0, 'longitude': 1.0}, // deleted meanwhile
        ];
        await AutoExpenseService.addPlaces();
        expect(await placeOf(id), 'CD Chowk, Gurugram');
        expect(AutoCaptureChannel.debugSavedPlaces, isEmpty);
        expect(await AutoExpenseService.latePlaces(), isEmpty);
        await settle();
        expect(server.rows.values.single['place'], 'CD Chowk, Gurugram');
      });
    });

    test('a payment that comes while GPS is looking gets its place too', () async {
      await online(() async {
        final a = await auto();
        Places.debugWait = const Duration(milliseconds: 150);
        final first = AutoExpenseService.addPlaces();
        await Future<void>.delayed(const Duration(milliseconds: 60));
        final b = await auto(minsAgo: 1);
        await AutoExpenseService.addPlaces();
        await first;
        expect(await placeOf(a), 'Sector 29, Gurugram');
        expect(await placeOf(b), 'Sector 29, Gurugram');
      });
    });

    test('an entry getting its server id right then is still found', () async {
      await online(() async {
        // The list already has the server's id, the auto-track store not yet.
        SyncService.onTransactionIdChanged = null;
        final id = await auto();
        await settle();
        expect((await store.entries()).single.txnId, id);
        expect((await phone()).single.id, isNot(id));
        expect((await AutoExpenseService.entries()).toCheck.length, 1);
        await AutoExpenseService.addPlaces();
        expect(await placeOf(id), 'Sector 29, Gurugram');
      });
    });

    test('no place found at first: it is looked for again', () async {
      await online(() async {
        final id = await auto();
        AutoExpenseService.placeRetryAfter = const Duration(milliseconds: 50);
        Places.debugHere = const PlaceFix(0, 0, Places.debugNothing);
        await AutoExpenseService.addPlaces();
        expect(await placeOf(id), '');
        Places.debugHere = const PlaceFix(28.4595, 77.0266, 'Sector 29, Gurugram');
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(await placeOf(id), 'Sector 29, Gurugram');
      });
    });

    test('taken off by hand, it does not come back', () async {
      await online(() async {
        final id = await auto();
        final t = (await TransactionStore.find(id))!;
        await TransactionStore.update(
            old: t, amount: 891.63, type: 'expense', category: other, date: t.date, place: PlaceFix.none);
        await AutoExpenseService.addPlaces();
        expect(await placeOf(id), '');
      });
    });
  });
}
