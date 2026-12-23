/// The numbers the server works out for everyone else (Home, Activity, Budgets, Savings,
/// Reports), worked out on the phone for encrypted entries. The answers have the same shape as
/// the server's (montra `api/views.py`, `reports/views.py`), so the screens don't know the
/// difference. Only calculations here: no network, no storage.
library;

class VaultBook {
  VaultBook({
    required this.symbol,
    required this.systemCategories,
    required this.ownCategories,
    required this.transactions,
    required this.budgets,
    required this.savings,
    required this.overall,
  });

  final String symbol;
  final List<Map<String, dynamic>> systemCategories;

  /// Each with its `id`, as kept in the locked text.
  final List<Map<String, dynamic>> ownCategories;
  final List<Map<String, dynamic>> transactions;
  final List<Map<String, dynamic>> budgets;
  final List<Map<String, dynamic>> savings;
  final String overall;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const _methods = {
    'cash': 'Cash',
    'card': 'Credit/Debit Card',
    'bank': 'Bank Transfer',
    'upi': 'UPI / Mobile Payment',
    'other': 'Other',
  };

  // ─── Money, counted in paise so sums are exact ──────────────────────

  static int cents(Object? v) => ((double.tryParse('${v ?? ''}'.replaceAll(',', '')) ?? 0) * 100).round();
  static String money(int c) => '${c < 0 ? '-' : ''}${c.abs() ~/ 100}.${(c.abs() % 100).toString().padLeft(2, '0')}';
  static double _num(int c) => c / 100;
  static double _pct(int part, int whole) => whole == 0 ? 0 : ((part / whole) * 1000).round() / 10;

  static DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime when(Map t) => DateTime.tryParse('${t['date']}')?.toLocal() ?? DateTime(2000);
  static String monthKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

  // ─── Categories ─────────────────────────────────────────────────────

  late final Map<int, Map<String, dynamic>> _categories = {
    for (final c in systemCategories) c['id'] as int: c,
    for (final c in ownCategories) c['id'] as int: categoryJson(c),
  };

  static Map<String, dynamic> categoryJson(Map<String, dynamic> c) => {
        'id': c['id'],
        'name': c['name'] ?? 'Other',
        'icon': c['icon'] ?? 'category',
        'color': c['color'] ?? '#C8E64A',
        'is_system': false,
        'type': c['type'] ?? 'expense',
      };

  List<Map<String, dynamic>> categories() =>
      _categories.values.toList()..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));

  Map<String, dynamic>? category(Object? id) => _categories[id];

  // ─── Activity ───────────────────────────────────────────────────────

  Map<String, dynamic> transactionJson(Map<String, dynamic> t) => {
        'id': t['id'],
        'amount': money(cents(t['amount'])),
        'type': t['type'],
        'category': switch (category(t['category_id'])) {
          final c? => {for (final f in const ['id', 'name', 'icon', 'color']) f: c[f]},
          null => {'id': null, 'name': 'Other', 'icon': 'category', 'color': '#C8E64A'},
        },
        'date': t['date'],
        'payment_method': t['payment_method'] ?? 'cash',
        'payment_method_display': _methods[t['payment_method'] ?? 'cash'] ?? 'Other',
        'notes': t['notes'] ?? '',
        'latitude': t['latitude'],
        'longitude': t['longitude'],
        'place': t['place'] ?? '',
      };

  late final List<Map<String, dynamic>> _newestFirst = [...transactions]..sort((a, b) {
      final byDate = when(b).compareTo(when(a));
      return byDate != 0 ? byDate : (b['id'] as int).compareTo(a['id'] as int);
    });

  static int _sum(Iterable<Map<String, dynamic>> list, String type) =>
      list.where((t) => t['type'] == type).fold(0, (s, t) => s + cents(t['amount']));

  Iterable<Map<String, dynamic>> _inMonth(DateTime m) => transactions.where((t) {
        final d = when(t);
        return d.year == m.year && d.month == m.month;
      });

  Map<String, dynamic> transactionList({
    required DateTime now,
    String? query,
    String? type,
    int? categoryId,
    String? month,
    bool showAll = false,
  }) {
    final only = showAll ? null : (month ?? monthKey(now));
    final q = query?.toLowerCase() ?? '';
    final list = [
      for (final t in _newestFirst)
        if ((only == null || monthKey(when(t)) == only) &&
            (type == null || type.isEmpty || t['type'] == type) &&
            (categoryId == null || t['category_id'] == categoryId) &&
            (q.isEmpty ||
                '${t['notes']}'.toLowerCase().contains(q) ||
                '${category(t['category_id'])?['name']}'.toLowerCase().contains(q)))
          t,
    ];
    final spend = _sum(list, 'expense');
    final spent = list.where((t) => t['type'] == 'expense');
    int days;
    if (only == null) {
      days = spent.isEmpty ? 1 : _days(day(when(spent.last)), day(now)) + 1;
    } else {
      final y = int.tryParse(only.split('-').first) ?? now.year, m = int.tryParse(only.split('-').last) ?? now.month;
      days = only == monthKey(now) ? now.day : DateTime(y, m + 1, 0).day;
    }
    return {
      'transactions': [for (final t in list) transactionJson(t)],
      'currency_symbol': symbol,
      'total': list.length,
      'has_next': false,
      'total_spend': money(spend),
      'total_income': money(_sum(list, 'income')),
      'today_spend': money(_sum(spent.where((t) => day(when(t)) == day(now)), 'expense')),
      'avg_daily': money(days > 0 ? (spend / days).round() : spend),
    };
  }

  static int _days(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  // ─── Budgets ────────────────────────────────────────────────────────

  static DateTime budgetMonth(Map b) {
    final d = DateTime.tryParse('${b['month']}') ?? DateTime(2000);
    return DateTime(d.year, d.month);
  }

  int spentOn(Object? categoryId, DateTime month) =>
      _sum(_inMonth(month).where((t) => t['category_id'] == categoryId), 'expense');

  Map<String, dynamic> budgetJson(Map<String, dynamic> b) {
    final amount = cents(b['amount']), spent = spentOn(b['category_id'], budgetMonth(b));
    final pct = _pct(spent, amount);
    return {
      'id': b['id'],
      'category': category(b['category_id']) ??
          categoryJson({'id': b['category_id'], 'name': 'Other', 'type': 'expense'}),
      'amount': money(amount),
      'month': '${monthKey(budgetMonth(b))}-01',
      'spent': money(spent),
      'percentage': pct > 100 ? 100 : pct,
      'is_exceeded': spent > amount,
      'repeat': b['repeat'] ?? true,
      'carry_over': b['carry_over'] ?? false,
      'carried': money(cents(b['carried'])),
    };
  }

  /// One budget for each category and month: the newest, if two phones each made one.
  late final List<Map<String, dynamic>> oneEach = () {
    final sorted = [...budgets]..sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
    final seen = <String>{};
    return sorted.where((b) => seen.add('${b['category_id']}|${monthKey(budgetMonth(b))}')).toList();
  }();

  Map<String, dynamic> overallJson(DateTime now) =>
      {'amount': money(cents(overall)), 'spent': money(_sum(_inMonth(now), 'expense'))};

  Map<String, dynamic> budgetList(DateTime now) => {
        'budgets': [for (final b in oneEach) budgetJson(b)],
        'overall': overallJson(now),
        'currency_symbol': symbol,
      };

  /// The budgets to copy into [now]'s month: empty when it has some, or there is nothing to
  /// copy. With carry-over, last month's unspent money is added on top.
  List<Map<String, dynamic>> carriedInto(DateTime now) {
    final month = DateTime(now.year, now.month);
    if (oneEach.any((b) => budgetMonth(b) == month)) return const [];
    final past = oneEach.where((b) => budgetMonth(b).isBefore(month)).toList();
    if (past.isEmpty) return const [];
    final last = past.map(budgetMonth).reduce((a, b) => a.isAfter(b) ? a : b);
    return [
      for (final b in past.where((b) => budgetMonth(b) == last && b['repeat'] != false))
        () {
          final amount = cents(b['amount']), left = amount - spentOn(b['category_id'], last);
          final carried = b['carry_over'] == true && left > 0 ? left : 0;
          return {
            'category_id': b['category_id'],
            'amount': money(amount - cents(b['carried']) + carried),
            'month': '${monthKey(month)}-01',
            'repeat': true,
            'carry_over': b['carry_over'] == true,
            'carried': money(carried),
          };
        }(),
    ];
  }

  // ─── Savings ────────────────────────────────────────────────────────

  static Map<String, dynamic> savingJson(Map<String, dynamic> g) {
    final target = cents(g['target_amount']), current = cents(g['current_amount']);
    final pct = _pct(current, target);
    final history = [for (final h in (g['history'] as List? ?? const [])) Map<String, dynamic>.from(h as Map)]
      ..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    return {
      'id': g['id'],
      'name': g['name'] ?? 'My Goal',
      'target_amount': money(target),
      'current_amount': money(current),
      'icon': g['icon'] ?? 'savings',
      'color': g['color'] ?? '#C8E64A',
      'deadline': g['deadline'],
      'is_completed': g['is_completed'] ?? false,
      'percentage': pct > 100 ? 100 : pct,
      'remaining': money(target > current ? target - current : 0),
      'history': history.take(20).toList(),
    };
  }

  Map<String, dynamic> savingList() {
    final list = [...savings]..sort((a, b) {
        final done = (a['is_completed'] == true ? 1 : 0) - (b['is_completed'] == true ? 1 : 0);
        return done != 0 ? done : (b['id'] as int).compareTo(a['id'] as int);
      });
    return {'goals': [for (final g in list) savingJson(g)], 'currency_symbol': symbol};
  }

  // ─── Totals by category ─────────────────────────────────────────────

  List<({String name, String icon, String color, int total})> _byCategory(Iterable<Map<String, dynamic>> list,
      {String other = '#C8E64A'}) {
    final totals = <String, ({String name, String icon, String color, int total})>{};
    for (final t in list.where((t) => t['type'] == 'expense')) {
      final c = category(t['category_id']);
      final name = '${c?['name'] ?? 'Other'}', color = '${c?['color'] ?? other}';
      final icon = '${c?['icon'] ?? 'category'}';
      totals.update('$name|$color|$icon',
          (v) => (name: name, icon: icon, color: color, total: v.total + cents(t['amount'])),
          ifAbsent: () => (name: name, icon: icon, color: color, total: cents(t['amount'])));
    }
    return totals.values.toList()..sort((a, b) => b.total.compareTo(a.total));
  }

  // ─── Home ───────────────────────────────────────────────────────────

  Map<String, dynamic> dashboard({
    required DateTime now,
    String? month,
    required Map<String, dynamic> user,
    int unread = 0,
    int friends = 0,
  }) {
    final current = DateTime(now.year, now.month);
    final asked = DateTime.tryParse('$month-01');
    final sel = asked == null || asked.isAfter(current) ? current : asked;
    final isCurrent = sel == current;
    final daysInMonth = DateTime(sel.year, sel.month + 1, 0).day;
    final counted = isCurrent ? now.day : daysInMonth;
    final list = _inMonth(sel).toList();
    final income = _sum(list, 'income'), spent = _sum(list, 'expense');

    final daily = List<int>.filled(daysInMonth, 0);
    for (final t in list.where((t) => t['type'] == 'expense')) {
      daily[when(t).day - 1] += cents(t['amount']);
    }
    final weekLabels = <String>[], weekValues = <double>[];
    for (var start = 1; start <= daysInMonth; start += 7) {
      final end = start + 6 > daysInMonth ? daysInMonth : start + 6;
      weekLabels.add('$start–$end');
      weekValues.add(_num(daily.sublist(start - 1, end).fold(0, (a, b) => a + b)));
    }

    final pie = _byCategory(list, other: '#6366f1').take(8).toList();
    final six = [for (var i = 5; i >= 0; i--) DateTime(sel.year, sel.month - i)];
    final last30 = [for (var i = 29; i >= 0; i--) DateTime(now.year, now.month, now.day - i)];
    final perDay = <DateTime, int>{};
    for (final t in transactions.where((t) => t['type'] == 'expense')) {
      perDay.update(day(when(t)), (v) => v + cents(t['amount']), ifAbsent: () => cents(t['amount']));
    }

    final monthBudgets = oneEach.where((b) => budgetMonth(b) == sel).toList();
    var limit = 0, used = 0;
    final over = <Map<String, dynamic>>[];
    for (final b in monthBudgets) {
      final s = spentOn(b['category_id'], sel);
      limit += cents(b['amount']);
      used += s;
      if (s > cents(b['amount'])) {
        final c = budgetJson(b)['category'] as Map;
        over.add({'category': c['name'], 'icon': c['icon'], 'color': c['color']});
      }
    }
    if (cents(overall) > 0) limit = cents(overall);

    return {
      'month': monthKey(sel),
      'is_current_month': isCurrent,
      'greeting': greeting(now),
      'user': user,
      'total_balance': money(_sum(transactions, 'income') - _sum(transactions, 'expense')),
      'monthly_income': money(income),
      'monthly_expenses': money(spent),
      'monthly_savings': money(income - spent),
      'avg_daily': money((spent / counted).round()),
      'days_counted': counted,
      'daily_values': [for (final d in daily) _num(d)],
      'week_labels': weekLabels,
      'week_values': weekValues,
      'unread_notifications': unread,
      'total_friends': friends,
      'monthly_budget_limit': money(limit),
      'monthly_budget_spent': money(used),
      'currency_symbol': symbol,
      'recent_transactions': [
        for (final t in _newestFirst.where((t) => isCurrent || monthKey(when(t)) == monthKey(sel)).take(5))
          transactionJson(t),
      ],
      'pie_labels': [for (final c in pie) c.name],
      'pie_values': [for (final c in pie) _num(c.total)],
      'pie_colors': [for (final c in pie) c.color],
      'bar_labels': [for (final m in six) _months[m.month - 1]],
      'bar_income': [for (final m in six) _num(_sum(_inMonth(m), 'income'))],
      'bar_expense': [for (final m in six) _num(_sum(_inMonth(m), 'expense'))],
      'line_labels': [for (final d in last30) d.day.toString().padLeft(2, '0')],
      'line_values': [for (final d in last30) _num(perDay[d] ?? 0)],
      'budget_warnings': over,
      'insights': _insights(sel, income, spent),
    };
  }

  static String greeting(DateTime now) => switch (now.hour) {
        >= 5 && < 12 => 'Morning',
        >= 12 && < 17 => 'Afternoon',
        >= 17 && < 21 => 'Evening',
        _ => 'Night',
      };

  List<String> _insights(DateTime month, int income, int spent) {
    final out = <String>[];
    final before = _sum(_inMonth(DateTime(month.year, month.month - 1)), 'expense');
    if (before > 0 && spent > 0) {
      final change = (spent - before) / before * 100;
      if (change > 0) {
        out.add('You spent ${change.toStringAsFixed(0)}% more than last month.');
      } else if (change < -5) {
        out.add('Great! You spent ${change.abs().toStringAsFixed(0)}% less than last month.');
      }
    }
    if (income > spent) {
      out.add('Your savings rate this month is ${((income - spent) / income * 100).toStringAsFixed(0)}%.');
    }
    if (spent > income && income > 0) out.add("You're spending more than you earn this month!");
    return out.isEmpty ? ['Start tracking your expenses to get personalized insights!'] : out;
  }

  // ─── Reports ────────────────────────────────────────────────────────

  Map<String, dynamic> report(int year) {
    final months = [
      for (var m = 1; m <= 12; m++)
        () {
          final list = _inMonth(DateTime(year, m));
          return (label: _months[m - 1], income: _sum(list, 'income'), spent: _sum(list, 'expense'));
        }(),
    ];
    final income = months.fold(0, (s, m) => s + m.income), spent = months.fold(0, (s, m) => s + m.spent);
    final top = _byCategory(transactions.where((t) => when(t).year == year)).take(10).toList();
    var running = 0;
    return {
      'selected_year': year,
      'currency_symbol': symbol,
      'annual_income': '${_num(income)}',
      'annual_expenses': '${_num(spent)}',
      'annual_net': '${_num(income - spent)}',
      'monthly_summary': [
        for (final m in months)
          {
            'month': m.label,
            'income': _num(m.income),
            'expense': _num(m.spent),
            'expenses': _num(m.spent),
            'savings': _num(m.income - m.spent),
            'net': _num(m.income - m.spent),
          },
      ],
      'top_categories': [
        for (final c in top)
          {
            'name': c.name,
            'icon': c.icon,
            'color': c.color,
            'total': _num(c.total),
            'pct': _pct(c.total, top.first.total),
          },
      ],
      'bar_labels': [for (final m in months) m.label],
      'bar_income': [for (final m in months) _num(m.income)],
      'bar_expense': [for (final m in months) _num(m.spent)],
      'pie_labels': [for (final c in top) c.name],
      'pie_values': [for (final c in top) _num(c.total)],
      'pie_colors': [for (final c in top) c.color],
      'pie_icons': [for (final c in top) c.icon],
      'savings_trend': [for (final m in months) _num(running += m.income - m.spent)],
    };
  }
}
