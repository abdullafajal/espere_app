import 'dart:convert';

import 'package:espere_app/models/category.dart';
import 'package:espere_app/models/transaction.dart';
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
      Places.debugHere = const PlaceFix(28.4595, 77.0266, 'Sector 29, Gurugram');
    });
    tearDown(() async {
      Places.debugHere = null;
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

    test('is left alone for older payments, hand-added ones and in the background', () async {
      await online(() async {
        final old = await auto(minsAgo: 30);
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
