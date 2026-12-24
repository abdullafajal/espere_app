/// Adds and removes transactions the same way the transaction form does: the cache and
/// the dashboard update at once, and the change is queued for sync (works offline).
library;

import '../models/category.dart';
import '../models/transaction.dart';
import 'auto_expense_service.dart';
import 'budget_service.dart';
import 'cache_service.dart';
import 'connectivity_service.dart';
import 'places.dart';
import 'sync_service.dart';
import 'widget_service.dart';

class TransactionStore {
  TransactionStore._();

  static const _methodDisplay = {
    'cash': 'Cash',
    'card': 'Credit/Debit Card',
    'bank': 'Bank Transfer',
    'upi': 'UPI / Mobile Payment',
    'other': 'Other',
  };

  static int _lastTempId = 0;

  /// A temporary id (milliseconds) that is never given out twice.
  static int newTempId() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _lastTempId = now > _lastTempId ? now : _lastTempId + 1;
  }

  /// Creates a transaction and returns its local (temporary) id.
  static Future<int> create({
    required double amount,
    required String type,
    required CategoryModel? category,
    DateTime? date,
    String paymentMethod = 'upi',
    String notes = '',
    PlaceFix? place,
  }) async {
    final when = date ?? DateTime.now();
    final tempId = newTempId();
    final amountText = amount.toStringAsFixed(2);

    final full = {
      'id': tempId,
      'amount': amountText,
      'type': type,
      'category': category?.toJson() ?? {'name': 'Other', 'icon': 'category'},
      'date': when.toUtc().toIso8601String(),
      'payment_method': paymentMethod,
      'payment_method_display': _methodDisplay[paymentMethod] ?? 'Other',
      'notes': notes,
      ...?place?.toJson(),
    };

    // In one step, so a sync running right now sees all of it or nothing.
    await CacheService.locked(() async {
      await CacheService.addTransactionToCache(full);
      await CacheService.updateDashboardOptimistically(type, amount, full);
      if (type == 'expense' && category != null) {
        await CacheService.updateBudgetOptimistically(category.id, amount);
      }
      await SyncService.queueOperation(
        action: 'create',
        entity: 'transaction',
        entityId: tempId,
        data: {
          'amount': amountText,
          'type': type,
          'category_id': category?.id,
          'date': when.toUtc().toIso8601String(),
          'payment_method': paymentMethod,
          'notes': notes,
          ...?place?.toJson(),
        },
      );
    });
    if (ConnectivityService.isOnline) SyncService.syncAll();
    WidgetService.refreshAllWidgets();
    if (type == 'expense') BudgetService.checkAfterSave(categoryId: category?.id);
    return tempId;
  }

  /// Removes a transaction created a moment ago (Undo). Follows its id if a sync has
  /// already replaced the temporary id with the server's.
  static Future<void> remove(int id) async {
    await SyncService.beforeDelete(id);
    await CacheService.locked(() async {
      final current = SyncService.transactionIdRemap[id] ?? id;
      final t = await CacheService.removeTransactionFromCache(current);
      if (t != null) {
        final amount = double.tryParse(t['amount'].toString()) ?? 0.0;
        final category = t['category'] as Map?;
        await CacheService.reverseDashboardImpact(
          (t['type'] ?? 'expense').toString(),
          amount,
          current,
          categoryName: category?['name']?.toString(),
        );
        if (t['type'] == 'expense' && category?['id'] is int) {
          await CacheService.updateBudgetOptimistically(category!['id'] as int, amount, isDelete: true);
        }
      }
      await SyncService.queueOperation(
          action: 'delete', entity: 'transaction', entityId: current, deleteAnnounced: true);
    });
    if (ConnectivityService.isOnline) SyncService.syncAll();
    WidgetService.refreshAllWidgets();
  }

  /// Saves changes to an existing transaction [old]: cache, dashboard and budgets update
  /// at once and the change is queued for sync. [place] changes its place
  /// ([PlaceFix.toJson], or [PlaceFix.none] to take it off); null keeps the one it has.
  static Future<void> update({
    required TransactionModel old,
    required double amount,
    required String type,
    required CategoryModel? category,
    required DateTime date,
    String paymentMethod = 'upi',
    String notes = '',
    Map<String, Object?>? place,
  }) async {
    final amountText = amount.toStringAsFixed(2);
    late final int id;
    await CacheService.locked(() async {
      // As it is saved now: a sync may have changed it (or its id) while it was being edited.
      old = await find(old.id) ?? old;
      id = SyncService.transactionIdRemap[old.id] ?? old.id;
      final full = {
        'id': id,
        'amount': amountText,
        'type': type,
        'category': category?.toJson() ?? {'name': 'Other', 'icon': 'category'},
        'date': date.toUtc().toIso8601String(),
        'payment_method': paymentMethod,
        'payment_method_display': _methodDisplay[paymentMethod] ?? 'Other',
        'notes': notes,
        ...place ?? {'latitude': old.latitude, 'longitude': old.longitude, 'place': old.place},
      };
      final oldAmount = double.tryParse(old.amount) ?? 0.0;
      await CacheService.updateTransactionInCache(id, full);
      await CacheService.reverseDashboardImpact(old.type, oldAmount, id, categoryName: old.category.name);
      await CacheService.updateDashboardOptimistically(type, amount, full);
      if (old.type == 'expense' && old.category.id != 0) {
        await CacheService.updateBudgetOptimistically(old.category.id, oldAmount, isDelete: true);
      }
      if (type == 'expense' && category != null) {
        await CacheService.updateBudgetOptimistically(category.id, amount);
      }
      await SyncService.queueOperation(
        action: 'update',
        entity: 'transaction',
        entityId: id,
        data: {
          'amount': amountText,
          'type': type,
          // No category picked: leave it as it is. Older servers reject category_id null on
          // an edit, which threw the whole edit away and brought the old amount back.
          if (category != null) 'category_id': category.id,
          'date': date.toUtc().toIso8601String(),
          'payment_method': paymentMethod,
          'notes': notes,
          ...?place,
        },
      );
    });
    if (ConnectivityService.isOnline) SyncService.syncAll();
    WidgetService.refreshAllWidgets();
    // Saved with a place or with it taken off: don't look for one afterwards.
    if (place != null) await AutoExpenseService.placeSettled(old, byHand: true);
    AutoExpenseService.learnFromEdit(txnId: id, categoryId: category?.id);
    if (type == 'expense') BudgetService.checkAfterSave(categoryId: category?.id);
  }

  /// Gives [t]'s place a name (it was saved without one, e.g. offline). Only the place
  /// changes: nothing else is touched or recounted.
  static Future<void> setPlaceName(TransactionModel t, String name) async {
    await _setPlace(t.id, {'latitude': t.latitude, 'longitude': t.longitude, 'place': name});
    if (ConnectivityService.isOnline) SyncService.syncAll();
  }

  /// Saves where an automatic entry was paid. Nothing else is touched, and an entry that is gone
  /// or has a place by now is left alone.
  static Future<bool> addPlace(int id, PlaceFix place) async {
    final done = await _setPlace(id, place.toJson(), onlyIfEmpty: true);
    if (done && ConnectivityService.isOnline) SyncService.syncAll();
    return done;
  }

  static Future<bool> _setPlace(int askedId, Map<String, Object?> place, {bool onlyIfEmpty = false}) =>
      CacheService.locked(() async {
        final t = await find(askedId);
        if (t == null || (onlyIfEmpty && t.hasPlace)) return false;
        final json = {...t.toJson(), ...place};
        await CacheService.updateTransactionInCache(t.id, json);
        await CacheService.updateTransactionInDashboardCache(t.id, json);
        await SyncService.queueOperation(action: 'update', entity: 'transaction', entityId: t.id, data: place);
        return true;
      });

  /// Finds a transaction in the cached lists (Activity first, then Home's recent list).
  static Future<TransactionModel?> find(int id) async {
    final current = SyncService.transactionIdRemap[id] ?? id;
    final txns = await CacheService.getCachedTransactions();
    final dash = await CacheService.getCachedDashboard();
    for (final list in [txns?['transactions'], dash?['recent_transactions']]) {
      for (final t in ((list as List?) ?? const []).whereType<Map>()) {
        if (t['id']?.toString() == current.toString()) {
          return TransactionModel.fromJson(Map<String, dynamic>.from(t));
        }
      }
    }
    return null;
  }

  /// Categories of [type], the ones used most in the cached transactions first.
  static Future<List<CategoryModel>> categoriesByUse(String type) async {
    final cats = await CacheService.getCachedCategories();
    final all = ((cats?['categories'] as List?) ?? const [])
        .whereType<Map>()
        .map((c) => CategoryModel.fromJson(Map<String, dynamic>.from(c)))
        .where((c) => c.type == type)
        .toList();
    final txns = await CacheService.getCachedTransactions();
    final uses = <int, int>{};
    for (final t in ((txns?['transactions'] as List?) ?? const []).whereType<Map>()) {
      final id = (t['category'] as Map?)?['id'];
      if (id is int) uses[id] = (uses[id] ?? 0) + 1;
    }
    final order = {for (var i = 0; i < all.length; i++) all[i].id: i};
    all.sort((a, b) {
      final byUse = (uses[b.id] ?? 0).compareTo(uses[a.id] ?? 0);
      return byUse != 0 ? byUse : order[a.id]!.compareTo(order[b.id]!);
    });
    return all;
  }
}
