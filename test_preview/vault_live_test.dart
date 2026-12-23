// ignore_for_file: invalid_use_of_visible_for_testing_member
/// Checks encryption against a real server (montra) running on this computer: Home, Activity,
/// Budgets, Savings and Reports must show the same after turning it on as the server showed
/// before. Needs a test account with entries in it:
/// `flutter test test_preview/vault_live_test.dart --dart-define=SERVER=http://127.0.0.1:8000`
/// `--dart-define=LOGIN=live --dart-define=PASSWORD=…`. Never point it at the real server.
library;

import 'dart:convert';
import 'dart:io';

import 'package:espere_app/services/auth_service.dart';
import 'package:espere_app/services/vault/vault.dart';
import 'package:espere_app/services/vault/vault_crypto.dart';
import 'package:espere_app/services/api_service.dart';
import 'package:espere_app/services/cache_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const _server = String.fromEnvironment('SERVER');

/// What differs without meaning anything: numbers as text or not, and rounding of a half.
void same(Object? a, Object? b, String at, List<String> out) {
  if (a is Map && b is Map) {
    for (final k in {...a.keys, ...b.keys}) {
      same(a[k], b[k], '$at.$k', out);
    }
  } else if (a is List && b is List) {
    if (a.length != b.length) out.add('$at: ${a.length} / ${b.length} items');
    for (var i = 0; i < a.length && i < b.length; i++) {
      same(a[i], b[i], '$at[$i]', out);
    }
  } else {
    final x = double.tryParse('$a'), y = double.tryParse('$b');
    if (x != null && y != null ? (x - y).abs() > 0.011 : '$a' != '$b') out.add('$at: server $a / phone $b');
  }
}

void main() {
  test('the phone shows what the server showed', skip: _server.isEmpty, () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});
    AuthService.secureStorage = const FlutterSecureStorage();
    SharedPreferences.setMockInitialValues({});
    await AuthService.setBaseUrl(_server);
    final login = await http.post(Uri.parse('$_server/api/auth/login/'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': const String.fromEnvironment('LOGIN'),
          'password': const String.fromEnvironment('PASSWORD'),
        }));
    final token = jsonDecode(login.body)['token'] as String;
    await AuthService.setToken(token);
    Future<Map<String, dynamic>> get(String path) async {
      final r = await http.get(Uri.parse('$_server/api/$path'), headers: {'Authorization': 'Bearer $token'});
      return {'status': r.statusCode, ...jsonDecode(r.body) as Map<String, dynamic>};
    }

    final now = DateTime.now();
    String month(int back) {
      final d = DateTime(now.year, now.month - back);
      return '${d.year}-${d.month.toString().padLeft(2, '0')}';
    }

    final months = [for (var i = 0; i < 13; i++) month(i)];
    final home = {for (final m in months) m: await get('dashboard/?month=$m')};
    final lists = {for (final m in months) m: await get('transactions/?month=$m')};
    final all = await get('transactions/?all=1');
    final search = await get('transactions/?all=1&q=chai&type=expense');
    final budgets = await get('budgets/');
    final savings = await get('savings/');
    final categories = await get('categories/');
    final reports = {for (final y in [now.year, now.year - 1]) y: await get('reports/?year=$y')};

    final clock = Stopwatch()..start();
    final code = RecoveryCode.create();
    await Vault.turnOn(code);
    // ignore: avoid_print
    print('Turned on in ${clock.elapsedMilliseconds} ms, ${(all['transactions'] as List).length} entries');
    await CacheService.getCachedUser();
    await Vault.pull(force: true);

    final out = <String>[];
    Map<String, dynamic> strip(Map m) => {...m}..removeWhere(
        (k, _) => const {'status', 'user', 'unread_notifications', 'has_next', 'page', 'per_page', 'num_pages', 'categories'}.contains(k));
    final book = Vault.book();
    for (final m in months) {
      same(strip(home[m]!), strip(await Vault.dashboard(m)), 'home $m', out);
      same(strip(lists[m]!), strip(book.transactionList(now: now, month: m)), 'list $m', out);
    }
    same(strip(all), strip(book.transactionList(now: now, showAll: true)), 'all', out);
    same(strip(search), strip(book.transactionList(now: now, showAll: true, query: 'chai', type: 'expense')), 'search', out);
    List<dynamic> byId(List l) => [...l]..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
    same({...strip(budgets), 'budgets': byId(budgets['budgets'] as List)},
        () {
          final b = book.budgetList(now);
          return {...b, 'budgets': byId(b['budgets'] as List)};
        }(), 'budgets', out);
    same(strip(savings), book.savingList(), 'savings', out);
    same(byId(categories['categories'] as List), byId(book.categories()), 'categories', out);
    for (final y in reports.keys) {
      same(strip(reports[y]!), strip(book.report(y)), 'report $y', out);
    }
    // ignore: avoid_print
    print(out.isEmpty ? 'SAME' : out.take(60).join('\n'));

    // Now the server can't show any of it, and new entries work.
    for (final p in ['dashboard/', 'transactions/', 'budgets/', 'savings/', 'reports/']) {
      expect((await get(p))['status'], 403, reason: p);
    }
    final added = await ApiService.createTransaction(
        {'amount': '12.50', 'type': 'expense', 'category_id': null, 'date': now.toUtc().toIso8601String(), 'notes': 'LIVEWORD'},
        localId: 1799999999999);
    expect(added.isSuccess, isTrue);
    expect((await ApiService.updateTransaction(added.data!.id, {'amount': '13'})).data!.amount, '13.00');
    expect((await ApiService.addMoneyToSavingGoal(book.savings.first['id'] as int, 5, opId: 'x')).isSuccess, isTrue);
    expect((await ApiService.deleteTransaction(added.data!.id)).isSuccess, isTrue);

    // Another phone.
    Vault.reset();
    FlutterSecureStorage.setMockInitialValues({'auth_token': token});
    await (await SharedPreferences.getInstance()).remove('cache_vault');
    Vault.reset(storage: const FlutterSecureStorage());
    await Vault.refresh();
    expect(Vault.state.value, VaultState.locked);
    await Vault.unlock('$code');
    expect((await ApiService.getTransactions(showAll: true)).data!['total'], (all['transactions'] as List).length);
    expect(Vault.unreadable, 0);
    expect(out, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
