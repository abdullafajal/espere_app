import 'dart:convert';

import 'package:espere_app/services/auto_capture_store.dart';
import 'package:espere_app/services/auto_dedup_engine.dart';
import 'package:espere_app/services/auto_expense_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final now = DateTime.now();

Map<String, dynamic> txn(int id, String amount, {int minsAgo = 5, String notes = '', String type = 'expense'}) => {
      'id': id,
      'amount': amount,
      'type': type,
      'category': {'id': 1, 'name': 'Food', 'icon': 'food'},
      'date': now.subtract(Duration(minutes: minsAgo)).toUtc().toIso8601String(),
      'payment_method': 'upi',
      'notes': notes,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late AutoCaptureStore store;

  Future<void> phone(List<Map<String, dynamic>> txns) async => SharedPreferences.setMockInitialValues({
        'cache_transactions': jsonEncode({'transactions': txns, 'currency_symbol': '₹'}),
      });

  Future<void> auto(int id, {bool checked = false, bool twinOk = false}) => store.putEntry(AutoEntryRow(
      txnId: id, source: 'Google Pay', addedAt: now.millisecondsSinceEpoch, checked: checked, twinOk: twinOk));

  setUp(() async {
    for (final c in ['home_widget', 'dev.fluttercommunity.plus/connectivity']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
    store = await AutoCaptureStore.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath);
    AutoExpenseService.debugUse(store);
  });
  tearDown(() async {
    AutoExpenseService.debugUse(null);
    await store.db.close();
  });

  test('entries to check carry the tag; checking takes it away', () async {
    await phone([txn(1, '60'), txn(2, '899'), txn(3, '20')]);
    await auto(1);
    await auto(2, checked: true);
    var e = await AutoExpenseService.entries();
    expect(e.toCheck.map((x) => x.txn.id), [1]);
    expect(e.checked.map((x) => x.txn.id), [2]);
    expect(AutoExpenseService.tagged.value, {1});

    await AutoExpenseService.markChecked([1]);
    e = await AutoExpenseService.entries();
    expect(e.waiting, 0);
    expect(e.checked.length, 2);
    expect(AutoExpenseService.tagged.value, isEmpty);
  });

  test('editing an entry counts as checking it', () async {
    await phone([txn(1, '60')]);
    await auto(1);
    await AutoExpenseService.entries();
    await AutoExpenseService.learnFromEdit(txnId: 1, categoryId: null);
    expect((await AutoExpenseService.entries()).toCheck, isEmpty);
  });

  test('the same payment typed by hand is found, other amounts and times are not', () async {
    await phone([txn(1, '60.00', minsAgo: 30)]);
    await auto(1);
    Future<int?> find(double a, {String type = 'expense', DateTime? when}) async =>
        (await AutoExpenseService.findDouble(amount: a, type: type, when: when))?.txn.id;
    expect(await find(60), 1);
    expect(await find(61), isNull);
    expect(await find(60, type: 'income'), isNull);
    expect(await find(60, when: now.subtract(const Duration(hours: 5))), isNull);
    await AutoExpenseService.markChecked([1]);
    expect(await find(60), 1, reason: 'a checked entry can be doubled too');
  });

  test('a hand-added entry is never offered as the automatic one', () async {
    await phone([txn(7, '60')]);
    expect(await AutoExpenseService.findDouble(amount: 60, type: 'expense'), isNull);
  });

  test('a double already on the phone is shown once, until it is answered', () async {
    // Two automatic ₹20 and one by hand: only one of them can be the double.
    await phone([txn(1, '20', minsAgo: 10), txn(2, '20', minsAgo: 50), txn(3, '20', minsAgo: 8)]);
    await auto(1);
    await auto(2);
    var e = await AutoExpenseService.entries();
    expect(e.toCheck.where((x) => x.twin != null).length, 1);
    expect(e.toCheck.firstWhere((x) => x.twin != null).twin!.id, 3);
    await store.setTwinOk(1);
    await store.setTwinOk(2);
    e = await AutoExpenseService.entries();
    expect(e.toCheck.where((x) => x.twin != null), isEmpty);
  });

  test('an entry linked to a payment by hand is not a double of the next one', () async {
    await phone([txn(1, '20', minsAgo: 10), txn(3, '20', minsAgo: 60)]);
    await auto(1);
    await store.put(FingerprintRow(
        hash: 'x', status: FpStatus.merged, createdAt: now.millisecondsSinceEpoch, txnLocalId: 3, amountCents: 2000));
    expect((await AutoExpenseService.entries()).toCheck.single.twin, isNull);
  });

  test('an id from the notification still finds the entry after it synced', () async {
    await phone([txn(42, '10')]);
    const temp = 1798000000000;
    await store.put(FingerprintRow(
        hash: sha256Hex('pay|$temp'), status: FpStatus.added, createdAt: 1, txnLocalId: temp, amountCents: 1000));
    await auto(temp);
    await AutoExpenseService.onTransactionIdChanged(temp, 42);
    expect(await AutoExpenseService.currentId(temp), 42);
    expect((await AutoExpenseService.entries()).toCheck.single.txn.id, 42);
  });

  test('deleting an entry takes it off the list', () async {
    await phone([txn(1, '60')]);
    await auto(1);
    await AutoExpenseService.entries();
    await AutoExpenseService.onTransactionDeleted(1);
    expect(await store.entries(), isEmpty);
    expect(AutoExpenseService.tagged.value, isEmpty);
  });

  test('an older install keeps its entries: recent ones to check, older ones checked', () async {
    final path = '${await databaseFactoryFfi.getDatabasesPath()}/upgrade_${now.microsecondsSinceEpoch}.db';
    final old = await databaseFactoryFfiNoIsolate.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 2,
            onCreate: (db, _) async {
              await db.execute('CREATE TABLE processed_fingerprints (hash TEXT PRIMARY KEY, txn_local_id INTEGER, '
                  'status TEXT NOT NULL, created_at INTEGER NOT NULL, amount_cents INTEGER, type TEXT, last4 TEXT, '
                  'txn_time INTEGER, review_id TEXT, payload TEXT, payee TEXT)');
              for (final (id, days, status) in [(1, 1, 'added'), (2, 20, 'added'), (3, 1, 'merged')]) {
                await db.insert('processed_fingerprints', {
                  'hash': 'h$id',
                  'txn_local_id': id,
                  'status': status,
                  'created_at': now.subtract(Duration(days: days)).millisecondsSinceEpoch,
                  'amount_cents': 100,
                });
              }
            }));
    await old.close();
    final s = await AutoCaptureStore.open(factory: databaseFactoryFfiNoIsolate, path: path);
    expect({for (final e in await s.entries()) e.txnId: e.checked}, {1: false, 2: true});
    await s.db.close();
    await databaseFactoryFfi.deleteDatabase(path);
  });

  test('double window is two hours', () => expect(AutoDedupEngine.doubleWindow, const Duration(hours: 2)));
}
