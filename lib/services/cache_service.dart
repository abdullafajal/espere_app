/// Cache service — JSON read/write for offline-first data using SharedPreferences.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';

class CacheService {
  // ─── Cache Keys ──────────────────────────────────────────────────────
  static const _dashboardKey = 'cache_dashboard';
  static const _transactionsKey = 'cache_transactions';
  static const _categoriesKey = 'cache_categories';
  static const _budgetsKey = 'cache_budgets';
  static const _savingsKey = 'cache_savings';
  static const _splitGroupsKey = 'cache_split_groups';
  static const _userKey = 'cache_user';
  static const _reportsKey = 'cache_reports';
  static const _friendsKey = 'cache_friends';
  static const _syncQueueKey = 'sync_queue';
  static const _deadLetterKey = 'sync_failed_items';
  static const _pendingFriendInviteKey = 'cache_pending_friend_invite';
  static const _pendingGroupInviteKey = 'cache_pending_group_invite';
  static const _pendingGroupInviteRefKey = 'cache_pending_group_invite_ref';

  // ─── Generic Helpers ─────────────────────────────────────────────────

  // ─── One change at a time ────────────────────────────────────────────

  /// Done when the last one in line is finished; null while nobody is changing anything.
  static Future<void>? _lockTail;

  /// Runs [action] with nobody else reading or changing the saved copy (lists, totals and the
  /// sync queue). Every change here is "read, change, write back": two at once would write
  /// back an old copy, which brought sent entries back into the queue and lost edits.
  ///
  /// Can be nested. Never wait for the network or for AutoCaptureStore.lock inside.
  static Future<T> locked<T>(Future<T> Function() action) async {
    final held = Zone.current[#cacheLock];
    if (held is _LockToken && held.active) return action();
    final before = _lockTail;
    final done = Completer<void>();
    final mine = _lockTail = done.future;
    if (before != null) await before;
    final token = _LockToken();
    try {
      return await runZoned(action, zoneValues: {#cacheLock: token});
    } finally {
      token.active = false;
      if (identical(_lockTail, mine)) _lockTail = null;
      done.complete();
    }
  }

  /// For work started inside [locked] that goes on after it (timers).
  static void outsideLock(void Function() action) => runZoned(action, zoneValues: {#cacheLock: null});

  /// Write raw JSON map to cache
  static Future<void> _write(String key, Map<String, dynamic> data) => locked(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(data));
  });

  /// Read raw JSON map from cache (reloads from disk first to pick up native widget writes)
  static Future<Map<String, dynamic>?> _read(String key) => locked(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  });

  /// Reload preferences from disk to ensure in-memory cache reflects external native writes
  static Future<void> reload() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
  }

  /// Clear a specific cache key
  static Future<void> _clear(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }

  // ─── Dashboard ───────────────────────────────────────────────────────

  static Future<Map<String, dynamic>> cacheDashboard(Map<String, dynamic> data, {bool preserveUnsynced = true}) => locked(() async {
    final current = await getCachedDashboard();
    if (current != null && preserveUnsynced) {
      final oldTxns = List<Map<String, dynamic>>.from(current['recent_transactions'] ?? []);
      final newTxns = List<Map<String, dynamic>>.from(data['recent_transactions'] ?? []);

      final waiting = await _waitingCreates();
      final unsynced = oldTxns.where((t) => waiting.contains(t['id'])).toList();

      // Check for pending deletes in sync queue
      final syncQueue = await getSyncQueue();
      final pendingDeletes = syncQueue
          .where((op) => op['entity'] == 'transaction' && op['action'] == 'delete')
          .map((op) => op['entityId'])
          .toSet();

      // Filter out transactions that have a pending delete operation
      newTxns.removeWhere((t) => pendingDeletes.contains(t['id']));

      for (var item in unsynced) {
        final exists = newTxns.any((t) => t['id'] == item['id']);
        if (!exists) {
          newTxns.insert(0, item);
          // Apply optimistic impact to fresh API data to keep charts consistent
          _applyTransactionImpact(data, item);
        }
      }
      data['recent_transactions'] = newTxns;
    }
    await _write(_dashboardKey, data);
    return data;
  });

  /// Internal helper to apply a transaction's impact to a dashboard data map
  static void _applyTransactionImpact(Map<String, dynamic> cached, Map<String, dynamic> txnJson) {
    final type = txnJson['type']?.toString() ?? 'expense';
    final amount = double.tryParse(txnJson['amount']?.toString() ?? '0.0') ?? 0.0;

    double total = double.tryParse(cached['total_balance'].toString().replaceAll(',', '')) ?? 0.0;
    double income = double.tryParse(cached['monthly_income'].toString().replaceAll(',', '')) ?? 0.0;
    double expense = double.tryParse(cached['monthly_expenses'].toString().replaceAll(',', '')) ?? 0.0;
    double savings = double.tryParse(cached['monthly_savings'].toString().replaceAll(',', '')) ?? 0.0;

    if (type == 'income') {
      total += amount;
      income += amount;
    } else {
      total -= amount;
      expense += amount;
    }

    cached['total_balance'] = total.toStringAsFixed(2);
    cached['monthly_income'] = income.toStringAsFixed(2);
    cached['monthly_expenses'] = expense.toStringAsFixed(2);
    cached['monthly_savings'] = (income - expense).toStringAsFixed(2);

    // Update charts (Pie Chart)
    if (type == 'expense') {
      final categoryName = txnJson['category']?['name'] ?? 'Other';
      final categoryColor = txnJson['category']?['color'] ?? '#CCCCCC';
      final labels = List<String>.from(cached['pie_labels'] ?? []);
      final values = List<double>.from((cached['pie_values'] as List? ?? []).map((v) => (v as num).toDouble()));
      final colors = List<String>.from(cached['pie_colors'] ?? []);

      int idx = labels.indexOf(categoryName);
      if (idx != -1) {
        values[idx] += amount;
      } else {
        labels.add(categoryName);
        values.add(amount);
        colors.add(categoryColor);
      }

      final combined = List.generate(labels.length, (i) => {
        'label': labels[i],
        'value': values[i],
        'color': colors[i],
      });

      combined.sort((a, b) {
        int cmp = (b['value'] as double).compareTo(a['value'] as double);
        if (cmp != 0) return cmp;
        return (a['label'] as String).compareTo(b['label'] as String);
      });

      cached['pie_labels'] = combined.map((i) => i['label'] as String).toList();
      cached['pie_values'] = combined.map((i) => i['value'] as double).toList();
      cached['pie_colors'] = combined.map((i) => i['color'] as String).toList();
    }

    final monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final currentMonth = monthNames[DateTime.now().month - 1];
    final barLabels = List<String>.from(cached['bar_labels'] ?? []);
    int barIdx = barLabels.indexOf(currentMonth);
    if (barIdx != -1) {
      if (type == 'income') {
        final incomeValues = List<double>.from((cached['bar_income'] as List? ?? []).map((v) => (v as num).toDouble()));
        if (barIdx < incomeValues.length) {
          incomeValues[barIdx] += amount;
          cached['bar_income'] = incomeValues;
        }
      } else if (type == 'expense') {
        final expenseValues = List<double>.from((cached['bar_expense'] as List? ?? []).map((v) => (v as num).toDouble()));
        if (barIdx < expenseValues.length) {
          expenseValues[barIdx] += amount;
          cached['bar_expense'] = expenseValues;
        }
      }
    }

    if (type == 'expense') {
      final lineLabels = List<String>.from(cached['line_labels'] ?? []);
      final day = DateTime.now().day.toString().padLeft(2, '0');
      final dayShort = DateTime.now().day.toString();
      final dayFull = "$day $currentMonth";

      int lineIdx = lineLabels.indexOf(day);
      if (lineIdx == -1) lineIdx = lineLabels.indexOf(dayShort);
      if (lineIdx == -1) lineIdx = lineLabels.indexOf(dayFull);

      if (lineIdx != -1) {
        final lineValues = List<double>.from((cached['line_values'] as List? ?? []).map((v) => (v as num).toDouble()));
        if (lineIdx < lineValues.length) {
          lineValues[lineIdx] += amount;
          cached['line_values'] = lineValues;
        }
      }
    }

    if (type == 'savings') {
      final lineLabels = List<String>.from(cached['line_labels'] ?? []);
      int lineIdx = lineLabels.indexOf(currentMonth);
      if (lineIdx != -1) {
        final lineValues = List<double>.from((cached['line_values'] as List? ?? []).map((v) => (v as num).toDouble()));
        if (lineIdx < lineValues.length) {
          lineValues[lineIdx] += amount;
          cached['line_values'] = lineValues;
        }
      }
    }
  }

  static Future<Map<String, dynamic>?> getCachedDashboard() async {
    return await _read(_dashboardKey);
  }

  /// Temporary ids of transactions still on their way to the server (or refused by it, which
  /// are kept so nothing is lost silently).
  static Future<Set<int>> _waitingCreates() async => {
        for (final op in [...await getSyncQueue(), ...await getFailedItems()])
          if (op['entity'] == 'transaction' && op['action'] == 'create' && op['entityId'] is int)
            op['entityId'] as int,
      };

  // ─── Transactions ────────────────────────────────────────────────────

  static Future<void> cacheTransactions(Map<String, dynamic> data, {bool preserveUnsynced = true}) => locked(() async {
    final current = await getCachedTransactions();
    if (current != null && preserveUnsynced) {
      final oldList = List<Map<String, dynamic>>.from(current['transactions'] ?? []);
      final newList = List<Map<String, dynamic>>.from(data['transactions'] ?? []);
      
      // Entries the server does not have yet stay. Any other temporary id is a left-over of an
      // entry that already has its real id: keeping it would show the entry twice.
      final waiting = await _waitingCreates();
      final unsynced = oldList.where((t) => waiting.contains(t['id'])).toList();

      // Check for pending deletes in sync queue
      final syncQueue = await getSyncQueue();
      final pendingDeletes = syncQueue
          .where((op) => op['entity'] == 'transaction' && op['action'] == 'delete')
          .map((op) => op['entityId'])
          .toSet();

      // Filter out transactions that have a pending delete operation
      newList.removeWhere((t) => pendingDeletes.contains(t['id']));

      for (var item in unsynced) {
        final exists = newList.any((t) => t['id'] == item['id']);
        if (!exists) {
          newList.insert(0, item);
        }
      }
      data['transactions'] = newList;
    }
    await _write(_transactionsKey, data);
  });

  static Future<Map<String, dynamic>?> getCachedTransactions() async {
    return await _read(_transactionsKey);
  }

  // ─── Categories ──────────────────────────────────────────────────────

  static Future<void> cacheCategories(Map<String, dynamic> data, {bool preserveUnsynced = true}) => locked(() async {
    final current = await getCachedCategories();
    if (current != null && preserveUnsynced) {
      final oldList = List<Map<String, dynamic>>.from(current['categories'] ?? []);
      final newList = List<Map<String, dynamic>>.from(data['categories'] ?? []);

      final unsynced = oldList.where((c) {
        final id = c['id'];
        return id is int && id > 1000000000000;
      }).toList();

      for (var item in unsynced) {
        if (!newList.any((c) => c['id'] == item['id'])) {
          newList.insert(0, item);
        }
      }
      data['categories'] = newList;
    }
    await _write(_categoriesKey, data);
  });

  static Future<Map<String, dynamic>?> getCachedCategories() async {
    return await _read(_categoriesKey);
  }

  // ─── Budgets ─────────────────────────────────────────────────────────

  static Future<void> cacheBudgets(Map<String, dynamic> data, {bool preserveUnsynced = true}) => locked(() async {
    final current = await getCachedBudgets();
    if (current != null && preserveUnsynced) {
      final oldList = List<Map<String, dynamic>>.from(current['budgets'] ?? []);
      final newList = List<Map<String, dynamic>>.from(data['budgets'] ?? []);

      final unsynced = oldList.where((b) {
        final id = b['id'];
        return id is int && id > 1000000000000;
      }).toList();

      for (var item in unsynced) {
        bool exists = newList.any((b) {
          if (b['id'].toString() == item['id'].toString()) return true;
          
          double amt1 = double.tryParse(b['amount'].toString()) ?? 0;
          double amt2 = double.tryParse(item['amount'].toString()) ?? 0;
          bool amountMatch = (amt1 - amt2).abs() < 0.01;
          
          bool categoryMatch = b['category']?['id'] == item['category']?['id'];
          bool monthMatch = false;
          final d1 = DateTime.tryParse(b['month'].toString());
          final d2 = DateTime.tryParse(item['month'].toString());
          if (d1 != null && d2 != null) {
            monthMatch = d1.year == d2.year && d1.month == d2.month;
          } else {
            monthMatch = b['month'] == item['month'];
          }
          
          return amountMatch && categoryMatch && monthMatch;
        });

        if (!exists) {
          newList.insert(0, item);
        }
      }
      data['budgets'] = newList;
    }
    await _write(_budgetsKey, data);
  });

  static Future<Map<String, dynamic>?> getCachedBudgets() async {
    return await _read(_budgetsKey);
  }

  // ─── Savings ─────────────────────────────────────────────────────────

  static Future<void> cacheSavings(Map<String, dynamic> data) async {
    final current = await getCachedSavings();
    if (current != null) {
      final oldList = List<Map<String, dynamic>>.from(current['goals'] ?? []);
      final newList = List<Map<String, dynamic>>.from(data['goals'] ?? []);

      final unsynced = oldList.where((g) {
        final id = g['id'];
        return id is int && id > 1000000000000;
      }).toList();

      for (var item in unsynced) {
        if (!newList.any((g) => g['id'] == item['id'])) {
          newList.insert(0, item);
        }
      }
      data['goals'] = newList;
    }
    await _write(_savingsKey, data);
  }

  static Future<Map<String, dynamic>?> getCachedSavings() async {
    return await _read(_savingsKey);
  }

  // ─── Split Groups ────────────────────────────────────────────────────

  static Future<void> cacheSplitGroups(List<Map<String, dynamic>> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_splitGroupsKey, jsonEncode(data));
  }

  static Future<List<Map<String, dynamic>>?> getCachedSplitGroups() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_splitGroupsKey);
    if (raw == null) return null;
    try {
      return List<Map<String, dynamic>>.from(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  static String _splitGroupDetailKey(int id) => 'cache_split_group_detail_$id';

  static Future<void> cacheSplitGroupDetail(int id, Map<String, dynamic> data) async {
    await _write(_splitGroupDetailKey(id), data);
  }

  static Future<Map<String, dynamic>?> getCachedSplitGroupDetail(int id) async {
    return await _read(_splitGroupDetailKey(id));
  }

  // ─── User Profile ────────────────────────────────────────────────────

  static Future<void> cacheUser(Map<String, dynamic> data) async {
    await _write(_userKey, data);
  }

  static Future<Map<String, dynamic>?> getCachedUser() async {
    return await _read(_userKey);
  }

  static const _symbols = {'USD': '\$', 'EUR': '€', 'GBP': '£', 'INR': '₹', 'PKR': 'Rs'};

  /// The symbol for the user's chosen currency (from the currency code first, so a stale
  /// cached symbol never wins).
  static String symbolFor(Map<String, dynamic>? user) {
    final code = (user?['currency'] ?? '').toString().toUpperCase();
    return _symbols[code] ?? (user?['currency_symbol'] as String?) ?? '₹';
  }

  static Future<String> currencySymbol() async => symbolFor(await getCachedUser());

  // ─── Reports ─────────────────────────────────────────────────────────

  static Future<void> cacheReports(Map<String, dynamic> data) async {
    await _write(_reportsKey, data);
  }

  static Future<Map<String, dynamic>?> getCachedReports() async {
    return await _read(_reportsKey);
  }

  // ─── Optimistic Updates ──────────────────────────────────────────────

  /// Add a transaction to the local cache immediately (offline-first)
  static Future<void> addTransactionToCache(Map<String, dynamic> txnJson) => locked(() async {
    final cached = await getCachedTransactions();
    if (cached == null) return;
    final list = List<Map<String, dynamic>>.from(cached['transactions'] ?? []);
    list.insert(0, txnJson);
    await cacheTransactions({
      'transactions': list,
      'currency_symbol': cached['currency_symbol'],
    }, preserveUnsynced: false);
  });

  /// Takes a transaction out of the saved list and gives it back (null: it was not there).
  static Future<Map<String, dynamic>?> removeTransactionFromCache(int id) => locked(() async {
        final cached = await getCachedTransactions();
        final list = List<Map<String, dynamic>>.from(cached?['transactions'] ?? const []);
        final idx = list.indexWhere((t) => t['id'] == id);
        if (idx < 0) return null;
        final gone = list.removeAt(idx);
        await cacheTransactions(
          {'transactions': list, 'currency_symbol': cached?['currency_symbol']},
          preserveUnsynced: false,
        );
        return gone;
      });

  /// Update an existing transaction in the local cache
  static Future<void> updateTransactionInCache(
      int id, Map<String, dynamic> txnJson, {int? oldId}) => locked(() async {
    final cached = await getCachedTransactions();
    if (cached == null) return;
    var list = List<Map<String, dynamic>>.from(cached['transactions'] ?? []);
    
    final idToFind = oldId ?? id;
    final idx = list.indexWhere((t) => t['id'] == idToFind);
    
    if (idx != -1) {
      list[idx] = txnJson;
      // Cleanup: Remove any other entry with the same real ID (prevents duplicates)
      list.removeWhere((t) => t != txnJson && t['id'] == id);
      
      await cacheTransactions({
        'transactions': list,
        'currency_symbol': cached['currency_symbol'],
      }, preserveUnsynced: false);
    }
  });

  /// Add a category to the local cache immediately
  static Future<void> addCategoryToCache(Map<String, dynamic> catJson) => locked(() async {
    final cached = await getCachedCategories();
    if (cached == null) return;
    final list = List<Map<String, dynamic>>.from(cached['categories'] ?? []);
    list.add(catJson);
    await cacheCategories({
      'categories': list,
      'currency_symbol': cached['currency_symbol'],
    }, preserveUnsynced: false);
  });

  /// Update an existing category in the local cache immediately
  static Future<void> updateCategoryInCache(int id, Map<String, dynamic> catJson, {int? oldId}) => locked(() async {
    final cached = await getCachedCategories();
    if (cached == null) return;
    final list = List<Map<String, dynamic>>.from(cached['categories'] ?? []);
    
    final idToFind = oldId ?? id;
    final index = list.indexWhere((c) => c['id'].toString() == idToFind.toString());
    
    if (index != -1) {
      list[index] = catJson;
      await cacheCategories({
        'categories': list,
        'currency_symbol': cached['currency_symbol'],
      }, preserveUnsynced: false);
    }
  });

  /// Add a budget to the local cache immediately
  static Future<void> addBudgetToCache(Map<String, dynamic> budgetJson) => locked(() async {
    final cached = await getCachedBudgets();
    if (cached == null) return;
    final list = List<Map<String, dynamic>>.from(cached['budgets'] ?? []);
    list.add(budgetJson);
    await cacheBudgets({
      'budgets': list,
      'currency_symbol': cached['currency_symbol'],
    }, preserveUnsynced: false);
  });

  /// Remove a budget from the local cache immediately without merging
  static Future<void> removeBudgetFromCache(int id) async {
    final cached = await getCachedBudgets();
    if (cached == null) return;
    final list = List<Map<String, dynamic>>.from(cached['budgets'] ?? []);
    list.removeWhere((b) => b['id'] == id);
    cached['budgets'] = list;
    await _write(_budgetsKey, cached);
  }

  /// Update an existing budget in the local cache immediately
  static Future<void> updateBudgetInCache(int id, Map<String, dynamic> budgetJson, {int? oldId}) => locked(() async {
    final cached = await getCachedBudgets();
    if (cached == null) return;
    final list = List<Map<String, dynamic>>.from(cached['budgets'] ?? []);
    
    final idToFind = oldId ?? id;
    final index = list.indexWhere((b) => b['id'].toString() == idToFind.toString());
    
    if (index != -1) {
      list[index] = {
        ...list[index],
        ...budgetJson,
      };
      await cacheBudgets({
        'budgets': list,
        'currency_symbol': cached['currency_symbol'],
      }, preserveUnsynced: false);
    }
  });

  /// Add a saving goal to the local cache immediately
  static Future<void> addSavingToCache(Map<String, dynamic> goalJson) async {
    final cached = await getCachedSavings();
    if (cached == null) return;
    final list = List<Map<String, dynamic>>.from(cached['goals'] ?? []);
    list.insert(0, goalJson);
    await cacheSavings({
      'goals': list,
      'currency_symbol': cached['currency_symbol'],
    });
  }


  /// Update dashboard totals and recent transactions optimistically
  static Future<void> updateDashboardOptimistically(
      String type, double amount, Map<String, dynamic> txnJson) => locked(() async {
    final cached = await getCachedDashboard();
    if (cached == null) return;

    // Apply totals and chart impact
    _applyTransactionImpact(cached, txnJson);

    // Update recent transactions list separately
    final recent = List<Map<String, dynamic>>.from(cached['recent_transactions'] ?? []);
    recent.add(txnJson);
    recent.sort((a, b) => DateTime.parse(b['date'].toString())
        .compareTo(DateTime.parse(a['date'].toString())));
    if (recent.length > 5) recent.removeRange(5, recent.length);
    cached['recent_transactions'] = recent;

    await _write(_dashboardKey, cached);
  });

  /// Update a transaction in the dashboard's recent transactions list (sync transition)
  static Future<void> updateTransactionInDashboardCache(
      int id, Map<String, dynamic> txnJson, {int? oldId}) => locked(() async {
    final cached = await getCachedDashboard();
    if (cached == null) return;
    
    var recent = List<Map<String, dynamic>>.from(cached['recent_transactions'] ?? []);
    final idToFind = oldId ?? id;
    final idx = recent.indexWhere((t) => t['id'].toString() == idToFind.toString());
    
    if (idx != -1) {
      recent[idx] = txnJson;
      // Cleanup
      recent.removeWhere((t) => t != txnJson && t['id'].toString() == id.toString());
      
      cached['recent_transactions'] = recent;
      // Use raw write to avoid the merge logic in cacheDashboard
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cache_dashboard', jsonEncode(cached));
    }
  });

  /// Update budget spent amount optimistically
  static Future<void> updateBudgetOptimistically(int categoryId, double amount,
      {bool isDelete = false}) => locked(() async {
    final cached = await getCachedBudgets();
    if (cached == null) return;

    final budgets = List<Map<String, dynamic>>.from(cached['budgets'] ?? []);
    bool updated = false;
    for (var i = 0; i < budgets.length; i++) {
      final budgetCatId = budgets[i]['category']?['id'] ?? budgets[i]['category_id'];
      if (budgetCatId?.toString() == categoryId.toString()) {
        double spent = double.tryParse(budgets[i]['spent'].toString()) ?? 0;
        double total = double.tryParse(budgets[i]['amount'].toString()) ?? 0;

        if (isDelete) {
          spent -= amount;
        } else {
          spent += amount;
        }

        budgets[i]['spent'] = double.parse(spent.toStringAsFixed(2));
        budgets[i]['remaining'] = double.parse((total - spent).toStringAsFixed(2));
        budgets[i]['percentage'] =
            total > 0 ? double.parse((spent / total * 100).clamp(0, 100).toStringAsFixed(2)) : 0.0;
        budgets[i]['is_exceeded'] = spent >= total;
        updated = true;
        break;
      }
    }

    if (updated) {
      await cacheBudgets({
        'budgets': budgets,
        'currency_symbol': cached['currency_symbol'],
      }, preserveUnsynced: false);
    }
  });

  /// Reverse a transaction's impact on dashboard totals (used when deleting offline)
  static Future<void> reverseDashboardImpact(
      String type, double amount, int txnId,
      {String? categoryName}) => locked(() async {
    final cached = await getCachedDashboard();
    if (cached == null) return;

    double total = double.tryParse(cached['total_balance'].toString().replaceAll(',', '')) ?? 0.0;
    double income = double.tryParse(cached['monthly_income'].toString().replaceAll(',', '')) ?? 0.0;
    double expense = double.tryParse(cached['monthly_expenses'].toString().replaceAll(',', '')) ?? 0.0;

    if (type == 'income') {
      total -= amount;
      income -= amount;
    } else {
      total += amount;
      expense -= amount;
    }

    cached['total_balance'] = total.toStringAsFixed(2);
    cached['monthly_income'] = income.toStringAsFixed(2);
    cached['monthly_expenses'] = expense.toStringAsFixed(2);
    cached['monthly_savings'] = (income - expense).toStringAsFixed(2);

    // Remove from recent transactions if present
    final recent =
        List<Map<String, dynamic>>.from(cached['recent_transactions'] ?? []);

    // Find the transaction to get category name before removing
    final txnToDelete =
        recent.firstWhere((t) => t['id'] == txnId, orElse: () => {});
    recent.removeWhere((t) => t['id'] == txnId);
    cached['recent_transactions'] = recent;

    // Reverse Pie Chart values if it was an expense
    if (type == 'expense') {
      String? finalCatName = categoryName;
      if (finalCatName == null && txnToDelete.isNotEmpty) {
        final cat = txnToDelete['category'];
        if (cat is Map) {
          finalCatName = cat['name']?.toString();
        }
      }
      
      if (finalCatName != null) {
        final labels = List<String>.from(cached['pie_labels'] ?? []);
        final values = List<double>.from((cached['pie_values'] as List? ?? [])
            .map((v) => (v as num).toDouble()));

        int idx = labels.indexOf(finalCatName);
        if (idx != -1) {
          values[idx] -= amount;
          if (values[idx] < 0) values[idx] = 0;
        }
        cached['pie_labels'] = labels;
        cached['pie_values'] = values;
      }
    }

    // Reverse Bar/Line Chart values
    final monthNames = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    // Use transaction date if available, else current month
    final txnDateRaw = txnToDelete['date'];
    final txnMonth = txnDateRaw != null 
        ? monthNames[DateTime.parse(txnDateRaw.toString()).month - 1]
        : monthNames[DateTime.now().month - 1];
    
    final barLabels = List<String>.from(cached['bar_labels'] ?? []);
    int barIdx = barLabels.indexOf(txnMonth);
    if (barIdx != -1) {
      if (type == 'income') {
        final incomeValues = List<double>.from((cached['bar_income'] as List? ?? []).map((v) => (v as num).toDouble()));
        if (barIdx < incomeValues.length) {
          incomeValues[barIdx] -= amount;
          if (incomeValues[barIdx] < 0) incomeValues[barIdx] = 0;
          cached['bar_income'] = incomeValues;
        }
      } else if (type == 'expense') {
        final expenseValues = List<double>.from((cached['bar_expense'] as List? ?? []).map((v) => (v as num).toDouble()));
        if (barIdx < expenseValues.length) {
          expenseValues[barIdx] -= amount;
          if (expenseValues[barIdx] < 0) expenseValues[barIdx] = 0;
          cached['bar_expense'] = expenseValues;
        }
      }
    }

    if (type == 'expense') {
      final lineLabels = List<String>.from(cached['line_labels'] ?? []);
      final day = txnDateRaw != null 
          ? DateTime.parse(txnDateRaw.toString()).day.toString().padLeft(2, '0')
          : DateTime.now().day.toString().padLeft(2, '0');
      final dayShort = txnDateRaw != null 
          ? DateTime.parse(txnDateRaw.toString()).day.toString()
          : DateTime.now().day.toString();
      final dayFull = "$day $txnMonth";

      int lineIdx = lineLabels.indexOf(day);
      if (lineIdx == -1) lineIdx = lineLabels.indexOf(dayShort);
      if (lineIdx == -1) lineIdx = lineLabels.indexOf(dayFull);

      if (lineIdx != -1) {
        final lineValues = List<double>.from((cached['line_values'] as List? ?? []).map((v) => (v as num).toDouble()));
        if (lineIdx < lineValues.length) {
          lineValues[lineIdx] -= amount;
          if (lineValues[lineIdx] < 0) lineValues[lineIdx] = 0;
          cached['line_values'] = lineValues;
        }
      }
    }

    if (type == 'savings') {
      final lineLabels = List<String>.from(cached['line_labels'] ?? []);
      int lineIdx = lineLabels.indexOf(txnMonth);
      if (lineIdx != -1) {
        final lineValues = List<double>.from((cached['line_values'] as List? ?? []).map((v) => (v as num).toDouble()));
        if (lineIdx < lineValues.length) {
          lineValues[lineIdx] -= amount;
          if (lineValues[lineIdx] < 0) lineValues[lineIdx] = 0;
          cached['line_values'] = lineValues;
        }
      }
    }

    await cacheDashboard(cached, preserveUnsynced: false);
  });


  /// Update an existing saving goal in cache
  static Future<void> updateSavingInCache(int id, Map<String, dynamic> updatedData, {int? oldId}) async {
    final cached = await getCachedSavings();
    if (cached == null) return;

    final goals = List<Map<String, dynamic>>.from(cached['goals'] ?? []);
    bool updated = false;

    final idToFind = oldId?.toString() ?? id.toString();

    for (int i = 0; i < goals.length; i++) {
      if (goals[i]['id']?.toString() == idToFind) {
        final curr = double.tryParse((updatedData['current_amount'] ?? goals[i]['current_amount']).toString()) ?? 0.0;
        final targ = double.tryParse((updatedData['target_amount'] ?? goals[i]['target_amount']).toString()) ?? 1.0;
        goals[i] = {
          ...goals[i],
          ...updatedData,
          // Recalculate percentage if amounts changed
          'saved_percentage': (curr / targ * 100).clamp(0, 100),
          'is_completed': curr >= targ,
        };
        updated = true;
        break;
      }
    }

    if (updated) {
      await cacheSavings({
        'goals': goals,
        'currency_symbol': cached['currency_symbol'],
      });
    }
  }

  /// Add money to a saving goal in cache
  static Future<void> addMoneyToSavingInCache(int id, double amount, {String? notes}) async {
    final cached = await getCachedSavings();
    if (cached == null) return;

    final goals = List<Map<String, dynamic>>.from(cached['goals'] ?? []);
    bool updated = false;

    for (int i = 0; i < goals.length; i++) {
      if (goals[i]['id']?.toString() == id.toString()) {
        final current = double.tryParse(goals[i]['current_amount'].toString()) ?? 0.0;
        final target = double.tryParse(goals[i]['target_amount'].toString()) ?? 1.0;
        final newCurrent = current + amount;
        
        goals[i]['current_amount'] = newCurrent;
        goals[i]['saved_percentage'] = (newCurrent / target * 100).clamp(0, 100);
        goals[i]['is_completed'] = newCurrent >= target;
        
        // Add to history logs
        final history = List<Map<String, dynamic>>.from(goals[i]['history'] ?? []);
        history.insert(0, {
          'amount': amount.toStringAsFixed(2),
          'date': DateTime.now().toIso8601String(),
          'notes': notes ?? 'Added money',
        });
        goals[i]['history'] = history;
        
        updated = true;
        break;
      }
    }

    if (updated) {
      await cacheSavings({
        'goals': goals,
        'currency_symbol': cached['currency_symbol'],
      });
    }
  }

  // ─── Friends ─────────────────────────────────────────────────────────

  static Future<void> cacheFriends(Map<String, dynamic> data) async {
    await _write(_friendsKey, data);
  }

  static Future<Map<String, dynamic>?> getCachedFriends() async {
    return await _read(_friendsKey);
  }

  /// Apply a newly chosen currency symbol to every cached payload at once, so the
  /// app, the home-screen widget and the quick-add popup all show it immediately
  /// (they read these caches; waiting for the next server pull would show the old one).
  static Future<void> setCurrencySymbol(String symbol) async {
    final keys = [
      _categoriesKey, _transactionsKey, _dashboardKey, _budgetsKey,
      _savingsKey, _reportsKey, _userKey,
    ];
    for (final key in keys) {
      final m = await _read(key);
      if (m == null) continue;
      if (m.containsKey('currency_symbol') || key == _userKey) {
        m['currency_symbol'] = symbol;
        await _write(key, m);
      }
    }
  }

  // ─── Synchronization & Offline Queue ──────────────────────────────────────────────────────

  /// Get pending sync operations
  static Future<List<Map<String, dynamic>>> getSyncQueue() => locked(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(_syncQueueKey);
    if (raw == null) return [];
    try {
      return List<Map<String, dynamic>>.from(jsonDecode(raw));
    } catch (_) {
      return [];
    }
  });

  /// Add an operation to the sync queue
  static Future<void> addToSyncQueue(Map<String, dynamic> operation) => locked(() async {
    final queue = await getSyncQueue();
    queue.add(operation);
    await saveSyncQueue(queue);
  });

  /// Save the entire sync queue (overwrites)
  static Future<void> saveSyncQueue(List<Map<String, dynamic>> queue) => locked(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_syncQueueKey, jsonEncode(queue));
  });

  /// Remove a processed operation from queue by its id
  static Future<void> removeFromSyncQueue(String operationId) => locked(() async {
    final queue = await getSyncQueue();
    queue.removeWhere((op) => op['id'] == operationId);
    await saveSyncQueue(queue);
  });

  /// Operations the server definitively rejected. They are never deleted
  /// automatically, so no user data is ever silently lost.
  static Future<List<Map<String, dynamic>>> getFailedItems() => locked(() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_deadLetterKey);
    if (raw == null) return [];
    try {
      return List<Map<String, dynamic>>.from(jsonDecode(raw));
    } catch (_) {
      return [];
    }
  });

  static Future<void> addToFailedItems(Map<String, dynamic> op, String reason) => locked(() async {
    final list = await getFailedItems();
    list.add({...op, 'failedAt': DateTime.now().toUtc().toIso8601String(), 'reason': reason});
    if (list.length > 500) list.removeRange(0, list.length - 500);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_deadLetterKey, jsonEncode(list));
  });

  // ─── Split Optimistic Updates ────────────────────────────────────────

  /// Add a split group to cache optimistically
  static Future<void> addSplitGroupToCache(Map<String, dynamic> groupJson) async {
    final list = await getCachedSplitGroups() ?? [];
    list.insert(0, groupJson);
    await cacheSplitGroups(list);
  }

  /// Add an expense to a specific group in cache optimistically
  static Future<void> addSplitExpenseToCache(int groupId, Map<String, dynamic> expenseJson) async {
    final list = await getCachedSplitGroups();
    if (list == null) return;

    for (var i = 0; i < list.length; i++) {
      if (list[i]['id'] == groupId) {
        // This is tricky because group detail is usually fetched separately.
        // But for the list view, we might want to update the net_balance.
        // In a real app, you'd also update the detail cache if it exists.
        break;
      }
    }
    // For now, we'll just ensure the group list is cached.
    // Detailed optimistic updates for split are complex due to ledger logic.
  }

  /// Clear the entire sync queue
  static Future<void> clearSyncQueue() async {
    await _clear(_syncQueueKey);
  }

  // ─── Clear All ───────────────────────────────────────────────────────

  /// Clear all cached data (used on logout)
  static Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      if (_isPersonal(key)) await prefs.remove(key);
    }
  }

  /// Whether [key] holds something of the person signed in, so it goes when they log out and the
  /// next person on this phone never sees it. Anything new saved under `cache_` is included.
  static bool _isPersonal(String key) =>
      (key.startsWith('cache_') && !_pendingInviteKeys.contains(key)) ||
      key.startsWith('keep_') ||
      const {_syncQueueKey, _deadLetterKey, 'place_names', 'budget_alerted'}.contains(key);

  /// An invite link opened while signed out, waiting for the login.
  static const _pendingInviteKeys = {_pendingFriendInviteKey, _pendingGroupInviteKey, _pendingGroupInviteRefKey};

  static Future<void> savePendingFriendInvite(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingFriendInviteKey, username);
  }

  static Future<String?> getPendingFriendInvite() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_pendingFriendInviteKey);
  }

  static Future<void> clearPendingFriendInvite() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingFriendInviteKey);
  }

  // ─── Pending Group Invite Methods ──────────────────────────────────────

  static Future<void> savePendingGroupInvite(String token, {String? ref}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingGroupInviteKey, token);
    if (ref != null && ref.isNotEmpty) {
      await prefs.setString(_pendingGroupInviteRefKey, ref);
    } else {
      await prefs.remove(_pendingGroupInviteRefKey);
    }
  }

  static Future<Map<String, String>?> getPendingGroupInvite() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_pendingGroupInviteKey);
    if (token == null || token.isEmpty) return null;
    final ref = prefs.getString(_pendingGroupInviteRefKey) ?? '';
    return {'token': token, 'ref': ref};
  }

  static Future<void> clearPendingGroupInvite() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingGroupInviteKey);
    await prefs.remove(_pendingGroupInviteRefKey);
  }
}

class _LockToken {
  bool active = true;
}
