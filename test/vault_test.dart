import 'dart:convert';

import 'package:espere_app/services/api_service.dart';
import 'package:espere_app/services/auth_service.dart';
import 'package:espere_app/services/cache_service.dart';
import 'package:espere_app/services/sync_service.dart';
import 'package:espere_app/services/vault/vault.dart';
import 'package:espere_app/services/vault/vault_crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_vault_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeVaultServer server;

  /// A phone just signed in: nothing on it yet.
  void newPhone() {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 't'});
    AuthService.secureStorage = const FlutterSecureStorage();
    SharedPreferences.setMockInitialValues({'logged_in': true});
    Vault.reset(storage: const FlutterSecureStorage());
  }

  setUp(() {
    server = FakeVaultServer();
    newPhone();
  });

  Future<T> net<T>(Future<T> Function() run) => http.runWithClient(run, () => server.client);
  Map<String, dynamic> entry(String amount, [String note = 'Secret lunch']) => {
        'amount': amount, 'type': 'expense', 'category_id': 1,
        'date': DateTime.now().toUtc().toIso8601String(), 'payment_method': 'upi', 'notes': note,
      };
  Future<List> list() async => (await ApiService.getTransactions(showAll: true)).data!['transactions'] as List;

  group('Recovery code', () {
    test('reads back, also with look-alikes, spaces and small letters', () {
      for (var i = 0; i < 200; i++) {
        final code = RecoveryCode.create();
        expect(code.toString(), matches(RegExp(r'^([0-9A-Z]{4}-){6}[0-9A-Z]{4}$')));
        final typed = code.toString().toLowerCase().replaceAll('-', ' ').replaceAll('0', 'o').replaceAll('1', 'l');
        expect(RecoveryCode.parse(typed)!.bytes, code.bytes);
      }
    });

    test('a wrong letter is noticed', () {
      final s = RecoveryCode.create().toString();
      var missed = 0;
      for (var i = 0; i < s.length; i++) {
        if (s[i] == '-') continue;
        final wrong = s.replaceRange(i, i + 1, s[i] == 'A' ? 'B' : 'A');
        if (RecoveryCode.parse(wrong) != null) missed++;
      }
      expect(missed, lessThanOrEqualTo(1)); // 1 in 4096 slips through; the key check then refuses it
      expect(RecoveryCode.parse('ABCD'), isNull);
    });
  });

  group('Locks', () {
    final key = VaultKey.create();

    test('only the right key and the right place open it', () {
      final blob = key.lock('u1', {'a': 'चाय ₹20'});
      expect(key.unlock('u1', blob), {'a': 'चाय ₹20'});
      expect(() => key.unlock('u2', blob), throwsA(isA<WrongKey>()));
      expect(() => VaultKey.create().unlock('u1', blob), throwsA(isA<WrongKey>()));
      final b = base64Url.decode(base64Url.normalize(blob))..[20] ^= 1;
      expect(() => key.unlock('u1', base64Url.encode(b)), throwsA(isA<WrongKey>()));
      expect(() => key.unlock('u1', 'nonsense'), throwsA(isA<WrongKey>()));
    });

    test('the same entry looks different each time, and its length says nothing', () {
      expect(key.lock('u', {'a': 1}), isNot(key.lock('u', {'a': 1})));
      expect(key.lock('u', {'a': 1}).length, key.lock('u', {'a': 'a much longer note than before'}).length);
    });

    test('the recovery code opens the kept key; another does not', () {
      final code = RecoveryCode.create();
      expect(VaultKey.unwrap(key.id, key.wrap(code), code).bytes, key.bytes);
      expect(() => VaultKey.unwrap(key.id, key.wrap(code), RecoveryCode.create()), throwsA(isA<WrongKey>()));
      expect(() => VaultKey.unwrap('other', key.wrap(code), code), throwsA(isA<WrongKey>()));
    });

    // Fixed values: if this fails, entries people already locked can't be opened any more.
    test('the format has not changed', () {
      final k = VaultKey('key-1', base64Url.decode('AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8='));
      expect(k.uidFor('txn|1'), _uid);
      expect(k.proof, _proof);
      expect(k.unlock('uid-1', _blob), {'k': 'txn', 'v': {'amount': '5.00'}});
      final code = RecoveryCode.parse(_code)!;
      expect(VaultKey.unwrap('key-1', _wrapped, code).bytes, k.bytes);
    });
  });

  group('Turning it on', () {
    test('locks everything, keeps ids, and nothing readable is ever sent after', () => net(() async {
          final code = RecoveryCode.create();
          await Vault.turnOn(code);
          expect(Vault.state.value, VaultState.open);
          expect(server.active, isTrue);
          expect(server.sent.join(), isNot(contains('Secret')));
          expect(server.sent.join(), isNot(contains('$code')));
          server.sent.clear();
          final t = (await list()).single;
          expect((t.id, t.amount, t.notes, t.category.name), (7, '250.00', 'Secret note', 'Secret hobby'));
          expect((await ApiService.getBudgets()).data!['overall']['amount'], '900.00');

          await ApiService.createTransaction(entry('75'), localId: 1799999999999);
          await ApiService.updateTransaction(7, {'notes': 'Secret change'});
          await ApiService.createCategory({'name': 'Secret plan', 'type': 'expense'}, localId: 5);
          await ApiService.createBudget({'category_id': 1, 'amount': '4321'});
          await ApiService.createSavingGoal({'name': 'Secret goal', 'target_amount': '8765'}, localId: 6);
          await ApiService.setOverallBudget('1000');
          await ApiService.getDashboard();
          await ApiService.getReports();
          final all = server.sent.join('\n');
          for (final word in ['Secret', '4321', '8765', 'amount', code.toString(), '/api/transactions',
            '/api/budgets', '/api/savings', '/api/dashboard', '/api/reports']) {
            expect(all, isNot(contains(word)), reason: word);
          }
        }));

    test('a change on another phone meanwhile changes nothing', () => net(() async {
          final before = jsonEncode(server.plain);
          final run = Vault.turnOn(RecoveryCode.create(), progress: (p) => server.stamp = 'stamp-2');
          await expectLater(run, throwsA(isA<VaultProblem>()));
          expect(server.active, isFalse);
          expect(jsonEncode(server.plain), before);
          expect(Vault.state.value, VaultState.off);
          expect(await const FlutterSecureStorage().read(key: 'vault_key'), isNull);
          await Vault.turnOn(RecoveryCode.create()); // and works the next time
          expect(Vault.state.value, VaultState.open);
        }));

    test('the last answer gets lost: it is on, and this phone has the key', () => net(() async {
          server.loseAnswer.add('POST /api/vault/activate/');
          await Vault.turnOn(RecoveryCode.create());
          expect(Vault.state.value, VaultState.open);
          expect(await list(), hasLength(1));
        }));

    test('entries still waiting to be sent stop it', () => net(() async {
          server.down = true;
          await CacheService.saveSyncQueue([
            {'id': '1', 'action': 'create', 'entity': 'transaction', 'data': entry('5'), 'entityId': 1799999999999},
          ]);
          await expectLater(Vault.turnOn(RecoveryCode.create()), throwsA(isA<VaultProblem>()));
        }));
  });

  group('Every day', () {
    test('sent twice, kept once', () => net(() async {
          await Vault.turnOn(RecoveryCode.create());
          server.loseAnswer.add('POST /api/vault/items/');
          expect((await ApiService.createTransaction(entry('75'), localId: 42)).isSuccess, isFalse);
          expect((await ApiService.createTransaction(entry('75'), localId: 42)).isSuccess, isTrue);
          expect(await list(), hasLength(2));
        }));

    test('money added to savings twice by a lost answer counts once', () => net(() async {
          await Vault.turnOn(RecoveryCode.create());
          final goal = (await ApiService.createSavingGoal({'name': 'Bike', 'target_amount': '100'}, localId: 1)).data!;
          final id = goal['id'] as int;
          final path = 'PUT /api/vault/items/${id - 1000000000}/';
          server.loseAnswer.add(path);
          expect((await ApiService.addMoneyToSavingGoal(id, 60, opId: 'a')).isSuccess, isFalse);
          expect((await ApiService.addMoneyToSavingGoal(id, 60, opId: 'a')).data!['current_amount'], '60.00');
          final done = (await ApiService.addMoneyToSavingGoal(id, 50, opId: 'b')).data!;
          expect((done['current_amount'], done['is_completed'], (done['history'] as List).length), ('110.00', true, 2));
        }));

    test('the sync queue sends a waiting entry locked', () => net(() async {
          await Vault.turnOn(RecoveryCode.create());
          server.down = true;
          await SyncService.queueOperation(
              action: 'create', entity: 'transaction', entityId: 1799999999999, data: entry('33', 'Secret taxi'));
          await SyncService.processSyncQueue();
          expect(await SyncService.pendingCount(), 1);
          server.down = false;
          await SyncService.processSyncQueue();
          expect(await SyncService.pendingCount(), 0);
          expect((await list()).map((t) => t.notes), contains('Secret taxi'));
          expect(server.sent.join(), isNot(contains('Secret')));
        }));

    test('two phones changing the same entry keep both changes', () => net(() async {
          await Vault.turnOn(RecoveryCode.create());
          await list();
          // The other phone changed the note; this one has not heard of it.
          final key = VaultKey.fromStored(await const FlutterSecureStorage().read(key: 'vault_key'))!;
          final i = server.items.values.firstWhere((i) => key.unlock(i['uid'], i['blob'])['id'] == 7);
          final text = key.unlock(i['uid'], i['blob']);
          (text['v'] as Map)['notes'] = 'From the other phone';
          i['blob'] = key.lock(i['uid'], text);
          i['rev'] = 2;
          i['seq'] = ++server.seq;
          final t = (await ApiService.updateTransaction(7, {'amount': '300'})).data!;
          expect((t.amount, t.notes), ('300.00', 'From the other phone'));
        }));

    test('deleting something already gone counts as done', () => net(() async {
          await Vault.turnOn(RecoveryCode.create());
          expect((await ApiService.deleteTransaction(7)).isSuccess, isTrue);
          final again = await ApiService.probed(() => ApiService.deleteTransaction(7));
          expect((again.result.isSuccess, again.probe.status), (false, 404));
          expect(await list(), isEmpty);
        }));

    test('works again after the app restarts, without asking the server', () => net(() async {
          await Vault.turnOn(RecoveryCode.create());
          await list();
          Vault.reset();
          server.sent.clear();
          expect(await Vault.on, isTrue);
          expect(server.sent, isEmpty);
          expect(await list(), hasLength(1));
        }));
  });

  group('Another phone', () {
    test('sends nothing until the recovery code opens it', () => net(() async {
          final code = RecoveryCode.create();
          await Vault.turnOn(code);
          newPhone();
          server.sent.clear();
          final r = await ApiService.probed(() => ApiService.createTransaction(entry('75')));
          expect((r.result.isSuccess, r.probe.permanent), (false, false)); // waits, is not thrown away
          expect(Vault.state.value, VaultState.locked);
          expect(server.sent.join(), isNot(contains('Secret')));

          await expectLater(Vault.unlock('ABCD'), throwsA(isA<VaultProblem>()));
          await expectLater(Vault.unlock('${RecoveryCode.create()}'), throwsA(isA<VaultProblem>()));
          await Vault.unlock('$code');
          expect((await list()).single.notes, 'Secret note');
        }));

    test('offline right after signing in: nothing readable is sent', () => net(() async {
          server.down = true;
          final r = await ApiService.probed(() => ApiService.createTransaction(entry('75')));
          expect((r.result.isSuccess, r.probe.permanent), (false, false));
        }));

    test('a new code opens it and the old one stops', () => net(() async {
          final old = RecoveryCode.create(), code = RecoveryCode.create();
          await Vault.turnOn(old);
          await Vault.changeCode(code);
          newPhone();
          await expectLater(Vault.unlock('$old'), throwsA(isA<VaultProblem>()));
          await Vault.unlock('$code');
          expect(await list(), hasLength(1));
        }));

    test('the server saying "off" never makes this phone send readable entries', () => net(() async {
          await Vault.turnOn(RecoveryCode.create());
          server.vault = null;
          server.sent.clear();
          for (var i = 0; i < 2; i++) {
            final r = await ApiService.probed(() => ApiService.createTransaction(entry('75')));
            expect((r.result.isSuccess, r.probe.permanent), (false, false));
          }
          expect(Vault.state.value, VaultState.erased);
          expect(server.sent.join(), isNot(contains('Secret')));
          expect(server.sent.join(), isNot(contains('/api/transactions')));
        }));

    test('erasing starts over with none', () => net(() async {
          await Vault.turnOn(RecoveryCode.create());
          await Vault.erase();
          expect(Vault.state.value, VaultState.off);
          expect(server.items, isEmpty);
        }));
  });

  test('signing out takes the key and the opened entries off the phone', () => net(() async {
        await Vault.turnOn(RecoveryCode.create());
        await list();
        await AuthService.clearToken();
        await CacheService.clearAll();
        expect(await const FlutterSecureStorage().read(key: 'vault_key'), isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getKeys().where((k) => k.startsWith('vault') || k.startsWith('cache_')), isEmpty);
        expect(Vault.state.value, VaultState.off);
      }));
}

const _uid = 'rio3qIE0W8DF72nNm13Xt9mA0EsavaD7I3TWIu48X78';
const _proof = 'g7Ud0b8Tgo_PGEo2r947E7fzCXT7vGp73Uy81R7AZIA';
const _blob = 'Ae6Uc1ThRzp-QX8-Rn69TB4Pr94hy6r_ePL148nZ45jXSQSH2ZsCDLlhr8YWCodRSarLGcz0kt1b1Bj0U2e6OBqA3a5esi1ZDxOKkFgIYWV_8AYbc-jKAK_odE852gP2vI-nCvjUaWTQ5HmbH-draS-lBAbZk3zi3ogp_wJ6WuzcPNrzAkyOvLElhL0ueR9MhJODpIbwhxWv45v4fEUq6hvBD_ltOU8GOloNQoQz25KhS4lxA8W19amNyvCbgoFtO7z6gPjnyzOryYE5oHY8E8P_4l-fRXyFxKeKZ4LssFbXQnn0xIB0YpVBK5FXbjBCln_WAFPpoww_fKCHe2VgAxREPaVTCgltJPpc-Q56dI697WmT2cIRPPd-tx8D';
const _wrapped = 'AUCp8TWTbd4xuTYPDKnelEuN3HKuA8kw1Wr4s4LmyToFCmjEMP96Qto_42BAQpwL6fHUQe4mkaIVQamOtg';
const _code = '7RQ7-FBQ2-KTE4-XS3J-DV5H-39D3-16M6';
