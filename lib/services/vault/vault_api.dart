/// The answers [ApiService] gives for encrypted entries, in the server's words and shapes.
library;

import '../../models/category.dart';
import '../../models/dashboard.dart';
import '../../models/transaction.dart';
import '../api_service.dart';
import 'vault.dart';
import 'vault_book.dart';

typedef Json = Map<String, dynamic>;

class VaultApi {
  VaultApi._();

  static ApiResult<T> _bad<T>(String error) {
    ApiService.noteStatus(400);
    return ApiResult(error: error);
  }

  static Json _saving(VaultEntry e) => VaultBook.savingJson(e.withId);
  static TransactionModel _txn(VaultEntry e) =>
      TransactionModel.fromJson(Vault.book().transactionJson(e.withId));
  static CategoryModel _cat(VaultEntry e) => CategoryModel.fromJson(VaultBook.categoryJson(e.withId));
  static String _money(Object? v) => VaultBook.money(VaultBook.cents(v));

  static Future<ApiResult<DashboardData>> dashboard(String? month) async =>
      ApiResult(data: DashboardData.fromJson(await Vault.dashboard(month)));

  static Future<ApiResult<Json>> reports(int year) async {
    await Vault.pull();
    return ApiResult(data: Vault.book().report(year));
  }

  // ─── Entries ────────────────────────────────────────────────────────

  static Future<ApiResult<Json>> transactions(
      {String? query, String? type, int? categoryId, String? month, bool showAll = false}) async {
    await Vault.pull();
    final r = Vault.book().transactionList(
        now: DateTime.now(), query: query, type: type, categoryId: categoryId, month: month, showAll: showAll);
    return ApiResult(data: {
      ...r,
      'transactions': [for (final t in r['transactions'] as List) TransactionModel.fromJson(t as Json)],
    });
  }

  static const _fields = ['type', 'category_id', 'date', 'payment_method', 'notes', 'latitude', 'longitude', 'place'];

  static Json _entry(Json data) => {
        if (data.containsKey('amount')) 'amount': _money(data['amount']),
        for (final f in _fields)
          if (data.containsKey(f)) f: data[f],
      };

  static Future<ApiResult<TransactionModel>> createTransaction(Json data, int? localId) async {
    if (VaultBook.cents(data['amount']) <= 0) return _bad('Amount must be positive.');
    final e = await Vault.add('txn', _entry({'date': DateTime.now().toUtc().toIso8601String(), ...data}),
        name: localId?.toString());
    return ApiResult(data: _txn(e));
  }

  static Future<ApiResult<TransactionModel>> updateTransaction(int id, Json data) async =>
      ApiResult(data: _txn(await Vault.change('txn', id, (t) => {...t, ..._entry(data)})));

  static Future<ApiResult<bool>> delete(String kind, int id) async {
    await Vault.remove(kind, id);
    return ApiResult(data: true);
  }

  // ─── Categories ─────────────────────────────────────────────────────

  static Future<ApiResult<Json>> categories() async {
    final r = await Vault.categories();
    return ApiResult(data: {
      ...r,
      'categories': [for (final c in r['categories'] as List) CategoryModel.fromJson(c as Json)],
    });
  }

  static Json _category(Json d) => {
        for (final f in const ['name', 'icon', 'color', 'type'])
          if (d.containsKey(f)) f: f == 'name' ? '${d[f]}'.trim() : d[f],
      };

  static Future<ApiResult<CategoryModel>> createCategory(Json data, int? localId) async {
    if ('${data['name'] ?? ''}'.trim().isEmpty) return _bad('Category name is required.');
    return ApiResult(data: _cat(await Vault.add('cat', _category(data), name: localId?.toString())));
  }

  static Future<ApiResult<CategoryModel>> updateCategory(int id, Json data) async =>
      ApiResult(data: _cat(await Vault.change('cat', id, (c) => {...c, ..._category(data)})));

  /// Its budgets go with it; its entries stay and show as "Other".
  static Future<ApiResult<bool>> deleteCategory(int id) async {
    await Vault.pull();
    for (final b in Vault.book().budgets.where((b) => b['category_id'] == id)) {
      await Vault.remove('budget', b['id'] as int);
    }
    return delete('cat', id);
  }

  // ─── Budgets ────────────────────────────────────────────────────────

  static Future<ApiResult<Json>> budgets() async {
    await Vault.pull();
    return ApiResult(data: Vault.book().budgetList(DateTime.now()));
  }

  /// One budget for each category and month: saving again changes it.
  static Future<ApiResult<Json>> saveBudget(Json data) async {
    await Vault.pull();
    final book = Vault.book();
    final category = int.tryParse('${data['category_id']}');
    if (book.category(category) == null) return _bad('Invalid category.');
    final asked = DateTime.tryParse('${data['month'] ?? ''}') ?? DateTime.now();
    final month = DateTime(asked.year, asked.month);
    final fields = {
      'category_id': category,
      'amount': _money(data['amount']),
      'month': '${VaultBook.monthKey(month)}-01',
      'carried': '0.00', // an amount set by hand replaces what was carried over
      for (final f in const ['repeat', 'carry_over'])
        if (data.containsKey(f)) f: data[f] == true,
    };
    final old = book.oneEach
        .where((b) => b['category_id'] == category && VaultBook.budgetMonth(b) == month)
        .firstOrNull;
    final e = old == null
        ? await Vault.add('budget', fields)
        : await Vault.change('budget', old['id'] as int, (b) => {...b, ...fields});
    return ApiResult(data: Vault.book().budgetJson(e.withId));
  }

  /// All budgets of that category and month, in case two phones each made one.
  static Future<ApiResult<void>> deleteBudget(int id) async {
    await Vault.pull();
    final all = Vault.book().budgets;
    final it = all.where((b) => b['id'] == id).firstOrNull;
    if (it == null) return ApiResult(data: null);
    for (final b in all.where((b) =>
        b['category_id'] == it['category_id'] && VaultBook.budgetMonth(b) == VaultBook.budgetMonth(it))) {
      await Vault.remove('budget', b['id'] as int);
    }
    return ApiResult(data: null);
  }

  static Future<ApiResult<Json>> setOverall(String amount) async {
    if (VaultBook.cents(amount) < 0) return _bad('Invalid amount.');
    final data = {'amount': _money(amount)};
    await Vault.pull();
    var e = Vault.only('overall');
    e ??= await Vault.add('overall', data, name: '1');
    if (e.data['amount'] != data['amount']) await Vault.change('overall', e.id, (_) => data);
    return ApiResult(data: Vault.book().overallJson(DateTime.now()));
  }

  // ─── Savings ────────────────────────────────────────────────────────

  static Future<ApiResult<Json>> savings() async {
    await Vault.pull();
    return ApiResult(data: Vault.book().savingList());
  }

  static Json _goal(Json d) => {
        for (final f in const ['name', 'icon', 'color', 'deadline'])
          if (d.containsKey(f)) f: d[f],
        for (final f in const ['target_amount', 'current_amount'])
          if (d.containsKey(f)) f: _money(d[f]),
      };

  static Future<ApiResult<Json>> createSaving(Json data, int? localId) async => ApiResult(
      data: _saving(await Vault.add('saving', {'current_amount': '0.00', ..._goal(data)}, name: localId?.toString())));

  static Future<ApiResult<Json>> updateSaving(int id, Json data) async =>
      ApiResult(data: _saving(await Vault.change('saving', id, (g) => {...g, ..._goal(data)})));

  static Future<ApiResult<Json>> addMoney(int id, double amount, String? notes, String? opId) async {
    final add = VaultBook.cents(amount);
    if (add <= 0) return _bad('Amount must be positive.');
    final e = await Vault.change('saving', id, (g) {
      final history = [...(g['history'] as List? ?? const [])];
      // Sent before, but the answer got lost: not added twice.
      if (opId != null && history.any((h) => (h as Map)['op'] == opId)) return g;
      final now = VaultBook.cents(g['current_amount']) + add;
      return {
        ...g,
        'current_amount': VaultBook.money(now),
        if (now >= VaultBook.cents(g['target_amount'])) 'is_completed': true,
        'history': [
          {
            'id': history.length + 1,
            if (opId != null) 'op': opId,
            'amount': VaultBook.money(add),
            'notes': notes ?? '',
            'date': DateTime.now().toUtc().toIso8601String(),
          },
          ...history,
        ],
      };
    });
    return ApiResult(data: _saving(e));
  }
}
