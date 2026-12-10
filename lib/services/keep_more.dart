/// Home's "Keep more" cards: the numbers behind them, and the few things people set
/// on the phone (done for today, skipped buys, a saving goal, small buys to halve).
///
/// Every number comes from the month's entries and the daily share (income ÷ days).
/// Nothing is made up: "kept" is the share a day minus what was spent that day, for the
/// days that are over.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/transaction.dart';

/// What the month's days under the daily share add up to.
class KeepStats {
  /// Share minus spent, summed over the days that are over (today only once it's done).
  final double kept;

  /// Days counted so far.
  final int counted;

  /// Day numbers (1-based) that stayed under the share.
  final Set<int> underDays;

  /// Days in a row under the share, ending with the last counted day.
  final int streak;

  /// The longest run under the share this month.
  final int best;

  const KeepStats({
    required this.kept,
    required this.counted,
    required this.underDays,
    required this.streak,
    required this.best,
  });

  /// What was kept on an average counted day.
  double get perDay => counted > 0 ? kept / counted : 0;
}

/// A small buy that comes back again and again this month.
class SmallBuy {
  final String key;
  final String label;
  final String categoryIcon;
  final int count;
  final double total;
  const SmallBuy({
    required this.key,
    required this.label,
    required this.categoryIcon,
    required this.count,
    required this.total,
  });
  double get each => total / count;
}

/// A goal the person saves for, and what they've put aside for it.
class SavingGoal {
  final String name;
  final double amount;
  final double saved;
  const SavingGoal({required this.name, required this.amount, required this.saved});
  double get left => math.max(0, amount - saved);
  Map<String, dynamic> toJson() => {'name': name, 'amount': amount, 'saved': saved};
  static SavingGoal? fromJson(Object? j) {
    if (j is! Map) return null;
    final name = (j['name'] ?? '').toString();
    final amount = (j['amount'] as num?)?.toDouble() ?? 0;
    if (name.isEmpty || amount <= 0) return null;
    return SavingGoal(name: name, amount: amount, saved: (j['saved'] as num?)?.toDouble() ?? 0);
  }
}

class KeepMore {
  KeepMore._();

  /// Kept, streak and best run for the month, from spending by day.
  /// [day] is today's day of the month; today counts only when [doneToday].
  static KeepStats stats({
    required Map<DateTime, double> byDate,
    required DateTime month,
    required int day,
    required double share,
    required bool doneToday,
  }) {
    if (share <= 0) return const KeepStats(kept: 0, counted: 0, underDays: {}, streak: 0, best: 0);
    final last = doneToday ? day : day - 1;
    var kept = 0.0, run = 0, best = 0;
    final under = <int>{};
    for (var d = 1; d <= last; d++) {
      final spent = byDate[DateTime(month.year, month.month, d)] ?? 0;
      kept += math.max(0, share - spent);
      if (spent <= share) {
        under.add(d);
        run++;
        best = math.max(best, run);
      } else {
        run = 0;
      }
    }
    return KeepStats(kept: kept, counted: math.max(0, last), underDays: under, streak: run, best: best);
  }

  /// Small buys (up to [maxEach] each) made 3 or more times this month, biggest total first.
  static List<SmallBuy> smallBuys(Iterable<TransactionModel> monthExpenses, {double maxEach = 500, int take = 3}) {
    final groups = <String, List<TransactionModel>>{};
    for (final t in monthExpenses) {
      final v = double.tryParse(t.amount) ?? 0;
      if (t.isIncome || v <= 0 || v > maxEach) continue;
      final note = t.notes.trim();
      final key = note.isNotEmpty ? note.toLowerCase() : 'cat:${t.category.id}';
      (groups[key] ??= []).add(t);
    }
    final out = <SmallBuy>[];
    groups.forEach((key, list) {
      if (list.length < 3) return;
      final first = list.first;
      final label = first.notes.trim().isNotEmpty ? first.notes.trim() : first.category.name;
      out.add(
        SmallBuy(
          key: key,
          label: label,
          categoryIcon: first.category.icon,
          count: list.length,
          total: list.fold(0.0, (a, t) => a + (double.tryParse(t.amount) ?? 0)),
        ),
      );
    });
    out.sort((a, b) => b.total.compareTo(a.total));
    return out.take(take).toList();
  }

  /// A week's target a little under the usual week: 90% of the average of the four
  /// weeks before this one, rounded down to 100. Falls back to 90% of a week's share.
  static double? weekTarget(Map<DateTime, double> byDate, DateTime today, double share) {
    final t = DateUtils.dateOnly(today);
    var total = 0.0, any = false;
    for (var k = 7; k < 35; k++) {
      final v = byDate[t.subtract(Duration(days: k))];
      if (v != null) {
        total += v;
        any = true;
      }
    }
    final base = any && total > 0 ? total / 4 : (share > 0 ? share * 7 : 0);
    if (base <= 0) return null;
    return math.max(100, (base * 0.9 / 100).floorToDouble() * 100);
  }

  // ─── Things people set on the phone ─────────────────────────────────────

  static String _ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
  static String _ymd(DateTime d) => '${_ym(d)}-${d.day.toString().padLeft(2, '0')}';

  static Future<bool> isDoneToday() async {
    final p = await SharedPreferences.getInstance();
    return p.getString('keep_done') == _ymd(DateTime.now());
  }

  static Future<void> setDoneToday(bool done) async {
    final p = await SharedPreferences.getInstance();
    if (done) {
      await p.setString('keep_done', _ymd(DateTime.now()));
    } else {
      await p.remove('keep_done');
    }
  }

  /// Buys skipped this month: (day, label, amount).
  static Future<List<(int, String, double)>> skips() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('keep_skips_${_ym(DateTime.now())}');
    if (raw == null) return const [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          ((e['d'] as num).toInt(), (e['l'] ?? '').toString(), (e['a'] as num).toDouble()),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> addSkip(String label, double amount) async {
    final p = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final list = [
      for (final s in await skips()) {'d': s.$1, 'l': s.$2, 'a': s.$3},
      {'d': now.day, 'l': label, 'a': amount},
    ];
    await p.setString('keep_skips_${_ym(now)}', jsonEncode(list));
  }

  static Future<SavingGoal?> goal() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('keep_goal');
    if (raw == null) return null;
    try {
      return SavingGoal.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  static Future<void> setGoal(SavingGoal? g) async {
    final p = await SharedPreferences.getInstance();
    if (g == null) {
      await p.remove('keep_goal');
    } else {
      await p.setString('keep_goal', jsonEncode(g.toJson()));
    }
  }

  /// Small buys marked "half it" this month (a plan for next month).
  static Future<Set<String>> halved() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList('keep_half_${_ym(DateTime.now())}') ?? const []).toSet();
  }

  static Future<void> setHalved(Set<String> keys) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('keep_half_${_ym(DateTime.now())}', keys.toList());
  }
}
