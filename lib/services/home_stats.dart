/// The numbers behind Home's tiles (daily average, average saving, saved this year…), worked
/// out from what is saved on the phone and the server's last six months. No server change.
library;

import 'dart:math' as math;

import 'package:intl/intl.dart';

/// One month's money in and out.
class MonthMoney {
  final DateTime month;
  final double income;
  final double spent;
  const MonthMoney(this.month, this.income, this.spent);

  double get saved => income - spent;
  bool get hasData => income > 0 || spent > 0;
}

/// One expense, as the tiles need it.
class StatEntry {
  final String label;
  final String category;
  final DateTime date;
  final double amount;
  const StatEntry(this.label, this.category, this.date, this.amount);
}

/// What a tile shows: the number, a small unit after it, a line saying what it is, and the
/// bars of its little chart (wide tiles), with an optional dashed average.
class TileValue {
  final String value;
  final String unit;
  final String words;
  final List<double> series;
  final double? avg;

  /// The bar drawn strong (lime, or ink on a lime tile); null: none.
  final int? hi;

  /// Whether the strong bar is ink (a single standout) rather than the accent.
  final bool ink;

  const TileValue(
    this.value,
    this.words, {
    this.unit = '',
    this.series = const [],
    this.avg,
    this.hi,
    this.ink = false,
  });

  /// "Shows for this month." and the like: no number yet.
  const TileValue.empty(this.words) : value = '—', unit = '', series = const [], avg = null, hi = null, ink = false;
}

/// Everything the tiles are worked out from.
class HomeStats {
  final DateTime now;

  /// The month Home shows, and whether it is this month.
  final DateTime month;
  final bool isThisMonth;

  /// Days gone (today counts) and days in the month.
  final int day;
  final int days;
  final double income;
  final double spent;

  /// Expenses by day (dates only), across months.
  final Map<DateTime, double> byDate;

  /// This month's expenses (for biggest and most spent on).
  final List<StatEntry> entries;

  /// Months up to and including [month], oldest first.
  final List<MonthMoney> history;

  /// Last month by the same day; null when last month has no entries.
  final double? lastMonthSameDay;

  /// Keep more: what was kept, days counted, days under the share.
  final double kept;
  final int counted;
  final int under;

  /// Split: what comes back and what you owe, and the groups.
  final double getBack;
  final double owe;
  final List<String> getBackFrom;
  final List<String> oweTo;

  final String symbol;

  /// Where you spent this month (most first): name, total, how many times. [placesOn]: the
  /// setting is on; [placeAreas]: "Gurugram, Delhi and Noida".
  final List<(String, double, int)> places;
  final bool placesOn;
  final String placeAreas;

  const HomeStats({
    required this.now,
    required this.month,
    required this.isThisMonth,
    required this.day,
    required this.days,
    required this.income,
    required this.spent,
    this.byDate = const {},
    this.entries = const [],
    this.history = const [],
    this.lastMonthSameDay,
    this.kept = 0,
    this.counted = 0,
    this.under = 0,
    this.getBack = 0,
    this.owe = 0,
    this.getBackFrom = const [],
    this.oweTo = const [],
    this.symbol = '₹',
    this.places = const [],
    this.placesOn = false,
    this.placeAreas = '',
  });

  double get share => income > 0 ? income / days : 0;
  double get left => income - spent;

  /// Days still to come, today included.
  int get daysLeft => isThisMonth ? days - day + 1 : 0;

  String get monthName => DateFormat('MMMM').format(month);
  String get _incomeHint => 'Add $monthName\'s income to see this.';

  String money(num v) {
    final f = NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: 0);
    return '${v < 0 ? '−' : ''}$symbol${f.format(v.abs().round())}';
  }

  /// ₹1.25L past a lakh, so big numbers fit a small tile.
  String short(num v) {
    if (v.abs() < 100000) return money(v);
    final l = (v.abs() / 100000).toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '');
    return '${v < 0 ? '−' : ''}$symbol${l}L';
  }

  static String _ordinal(int n) {
    if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
    return '$n${switch (n % 10) {
      1 => 'st',
      2 => 'nd',
      3 => 'rd',
      _ => 'th',
    }}';
  }

  double _on(DateTime d) => byDate[DateTime(d.year, d.month, d.day)] ?? 0;

  /// Spending on each day of the month so far (1…day).
  List<double> get _daily => [for (var i = 1; i <= day; i++) _on(DateTime(month.year, month.month, i))];

  /// The last seven days, today last.
  List<double> get _week {
    final t = DateTime(now.year, now.month, now.day);
    return [for (var i = 6; i >= 0; i--) _on(t.subtract(Duration(days: i)))];
  }

  /// Days that are over (today isn't, while it's this month).
  int get _finished => isThisMonth ? day - 1 : days;

  /// Finished months before [month] that have money in or out (up to 12).
  List<MonthMoney> get _past {
    final list = history.where((m) => m.month.isBefore(month) && m.hasData).toList();
    return list.length > 12 ? list.sublist(list.length - 12) : list;
  }

  /// Finished months of [month]'s year, before it.
  List<MonthMoney> get _yearSoFar =>
      history.where((m) => m.month.year == month.year && m.month.isBefore(month)).toList();

  String _span(List<MonthMoney> l) {
    final a = DateFormat('MMM').format(l.first.month), b = DateFormat('MMM').format(l.last.month);
    return l.length == 1 ? a : '$a to $b';
  }

  TileValue value(String id) {
    switch (id) {
      case 'dailyavg':
        if (spent <= 0) return TileValue.empty('Nothing spent in $monthName yet.');
        final avg = spent / day;
        return TileValue(
          money(avg),
          share > 0 ? 'In $monthName so far. Your share is ${money(share)} a day.' : 'In $monthName so far.',
          unit: ' a day',
          series: _daily,
          avg: avg,
          hi: day - 1,
        );
      case 'today':
        if (!isThisMonth) return const TileValue.empty('Shows for this month.');
        final t = _week.last;
        return TileValue(
          money(t),
          share <= 0
              ? 'Spent today so far.'
              : t <= share
              ? '${money(share - t)} still free of ${money(share)}.'
              : '${money(t - share)} over your ${money(share)} share.',
          series: _week,
          avg: share > 0 ? share : null,
          hi: 6,
        );
      case 'week':
        if (!isThisMonth) return const TileValue.empty('Shows for this month.');
        final w = _week.fold<double>(0, (a, b) => a + b);
        return TileValue(
          money(w),
          share > 0 ? 'Last 7 days, of a ${money(share * 7)} week.' : 'Spent in the last 7 days.',
          series: _week,
          avg: share > 0 ? share : null,
          hi: 6,
        );
      case 'month':
        final hist = history.where((m) => m.hasData || m.month == month).toList();
        final last6 = hist.length > 6 ? hist.sublist(hist.length - 6) : hist;
        return TileValue(
          money(spent),
          income > 0 ? 'Of ${money(income)} income. $day of $days days gone.' : '$day of $days days gone.',
          series: [for (final m in last6) m.month == month ? spent : m.spent],
          hi: last6.length - 1,
        );
      case 'vslast':
        final last = lastMonthSameDay;
        final prev = DateFormat('MMMM').format(DateTime(month.year, month.month - 1));
        if (last == null) return TileValue.empty('Shows once $prev has entries.');
        final diff = last - spent;
        return TileValue(
          money(diff.abs()),
          'Than $prev by the ${_ordinal(day)} (${money(last)}).',
          unit: diff >= 0 ? ' less' : ' more',
          series: [last, spent],
          hi: 1,
          ink: diff < 0,
        );
      case 'biggest':
        if (entries.isEmpty) return TileValue.empty('Nothing spent in $monthName yet.');
        final sorted = [...entries]..sort((a, b) => b.amount.compareTo(a.amount));
        final top = sorted.first;
        final all = entries.fold<double>(0, (a, e) => a + e.amount);
        final pct = all > 0 ? (top.amount / all * 100).round() : 0;
        final five = sorted.take(5).map((e) => e.amount).toList().reversed.toList();
        return TileValue(
          money(top.amount),
          '${top.label}, ${DateFormat('d MMM').format(top.date)}. $pct% of the month.',
          series: five,
          hi: five.length - 1,
          ink: true,
        );
      case 'topcat':
        if (entries.isEmpty) return TileValue.empty('Nothing spent in $monthName yet.');
        final by = <String, double>{};
        for (final e in entries) {
          by[e.category] = (by[e.category] ?? 0) + e.amount;
        }
        final sorted = by.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        final top = sorted.first;
        final all = entries.fold<double>(0, (a, e) => a + e.amount);
        final pct = all > 0 ? (top.value / all * 100).round() : 0;
        final four = sorted.take(4).map((e) => e.value).toList().reversed.toList();
        return TileValue(
          top.key,
          '${money(top.value)}, $pct% of what you spent.',
          series: four,
          hi: four.length - 1,
          ink: true,
        );
      case 'nospend':
        final n = _finished;
        if (n <= 0) return const TileValue.empty('Counts once today is over.');
        final days = [for (var i = 1; i <= n; i++) _on(DateTime(month.year, month.month, i))];
        final none = days.where((d) => d <= 0).length;
        final lastNone = days.lastIndexWhere((d) => d <= 0);
        return TileValue(
          '$none',
          lastNone < 0
              ? 'None yet in $monthName.'
              : 'In $monthName so far. Last one: ${DateFormat('d MMM').format(DateTime(month.year, month.month, lastNone + 1))}.',
          unit: none == 1 ? ' day' : ' days',
          series: [for (final d in days) d <= 0 ? 1 : 0.15],
        );
      case 'kept':
        if (income <= 0) return TileValue.empty(_incomeHint);
        if (!isThisMonth) return const TileValue.empty('Shows for this month.');
        if (counted <= 0) return const TileValue.empty('Counts once today is over.');
        return TileValue(
          money(kept),
          'Under your daily share on $under of $counted days.',
          series: [for (var i = 0; i < counted && i < _daily.length; i++) math.max(0, share - _daily[i])],
          hi: counted - 1,
        );
      case 'avgsave':
        final past = _past;
        if (past.isEmpty) return const TileValue.empty('Shows after your first full month.');
        final total = past.fold<double>(0, (a, m) => a + m.saved);
        final inc = past.fold<double>(0, (a, m) => a + m.income);
        final avg = total / past.length;
        return TileValue(
          money(avg),
          inc > 0 ? 'Across ${_span(past)}, ${(total / inc * 100).round()}% of income.' : 'Across ${_span(past)}.',
          unit: ' a month',
          series: [for (final m in past) math.max(0, m.saved)],
          avg: avg > 0 ? avg : null,
          hi: past.length - 1,
        );
      case 'year':
        final y = _yearSoFar;
        if (y.isEmpty) return TileValue.empty('Counts once ${DateFormat('MMMM').format(month)} is over.');
        final total = y.fold<double>(0, (a, m) => a + m.saved);
        var run = 0.0;
        return TileValue(
          short(total),
          '${_span(y)} ${month.year}.${isThisMonth ? ' $monthName is still going.' : ''}',
          series: [for (final m in y) math.max(0, run += m.saved)],
          hi: y.length - 1,
        );
      case 'best':
        final past = _past;
        if (past.isEmpty) return const TileValue.empty('Shows after your first full month.');
        var best = 0;
        for (var i = 1; i < past.length; i++) {
          if (past[i].saved > past[best].saved) best = i;
        }
        final b = past[best];
        return TileValue(
          DateFormat('MMMM').format(b.month),
          b.income > 0
              ? '${money(b.saved)} saved, ${(b.saved / b.income * 100).round()}% of income.'
              : '${money(b.saved)} saved.',
          series: [for (final m in past) math.max(0, m.saved)],
          hi: best,
        );
      case 'rate':
        final y = _yearSoFar.isNotEmpty ? _yearSoFar : _past;
        final inc = y.fold<double>(0, (a, m) => a + m.income);
        if (y.isEmpty || inc <= 0) return const TileValue.empty('Shows after a full month with income.');
        final total = y.fold<double>(0, (a, m) => a + m.saved);
        return TileValue(
          '${(total / inc * 100).round()}%',
          'Of income kept, ${_span(y)}.',
          series: [for (final m in y) m.income > 0 ? math.max(0, m.saved / m.income) : 0],
          hi: y.length - 1,
        );
      case 'streak':
        if (income <= 0) return TileValue.empty(_incomeHint);
        if (!isThisMonth) return const TileValue.empty('Shows for this month.');
        if (counted <= 0) return const TileValue.empty('Counts once today is over.');
        return TileValue(
          '$under',
          'Under ${money(share)} a day this month.',
          unit: ' of $counted days',
          series: [for (var i = 0; i < counted && i < _daily.length; i++) _daily[i] <= share ? 1 : 0.2],
        );
      case 'left':
        if (income <= 0) return TileValue.empty(_incomeHint);
        var run = income;
        final after = [for (final d in _daily) run -= d];
        final tail = after.length > 8 ? after.sublist(after.length - 8) : after;
        return TileValue(
          money(left.abs()),
          left >= 0
              ? (isThisMonth ? 'Of ${money(income)}, for $daysLeft more days.' : 'Of ${money(income)}.')
              : 'Over your ${money(income)} income.',
          unit: left >= 0 ? '' : ' over',
          series: [for (final v in tail) math.max(0, v)],
          hi: tail.length - 1,
          ink: left < 0,
        );
      case 'perday':
        if (income <= 0) return TileValue.empty(_incomeHint);
        if (!isThisMonth) return const TileValue.empty('Shows for this month.');
        if (left <= 0) return TileValue(money(-left), 'Over your ${money(income)} income.', unit: ' over');
        final per = left / daysLeft;
        // What a day from now was on each of the last days.
        var run = income;
        final perDay = <double>[];
        for (var i = 0; i < _daily.length; i++) {
          perDay.add(math.max(0, run / (days - i)));
          run -= _daily[i];
        }
        final tail = perDay.length > 8 ? perDay.sublist(perDay.length - 8) : perDay;
        return TileValue(
          money(per),
          'For the next $daysLeft ${daysLeft == 1 ? 'day' : 'days'}.',
          unit: ' a day',
          series: tail,
          avg: share,
          hi: tail.length - 1,
        );
      case 'income':
        if (income <= 0) return TileValue.empty('Nothing came in in $monthName yet.');
        final hist = history.where((m) => m.hasData || m.month == month).toList();
        final last6 = hist.length > 6 ? hist.sublist(hist.length - 6) : hist;
        final prev = history.where((m) => m.month.isBefore(month)).toList();
        final p = prev.isEmpty ? null : prev.last;
        final pName = p == null ? '' : DateFormat('MMMM').format(p.month);
        return TileValue(
          money(income),
          p == null || p.income <= 0
              ? 'In $monthName.'
              : (income - p.income).abs() < 1
              ? 'Same as $pName.'
              : '${money((income - p.income).abs())} ${income > p.income ? 'more' : 'less'} than $pName.',
          series: [for (final m in last6) m.month == month ? income : m.income],
          hi: last6.length - 1,
        );
      case 'getback':
        if (getBack <= 0.005) return const TileValue.empty('Nobody owes you right now.');
        return TileValue(money(getBack), 'From ${_names(getBackFrom)}.', series: [getBack, owe], hi: 0);
      case 'owe':
        if (owe <= 0.005) return const TileValue.empty('You don\'t owe anyone.');
        return TileValue(money(owe), 'In ${_names(oweTo)}.', series: [getBack, owe], hi: 1, ink: true);
      case 'topplace':
      case 'placecount':
        if (places.isEmpty) {
          return TileValue.empty(
            placesOn ? 'Shows after your first expense with a place.' : 'Turn on Save where I spend to see this.',
          );
        }
        final five = places.take(5).map((p) => p.$2).toList().reversed.toList();
        if (id == 'placecount') {
          return TileValue(
            '${places.length}',
            placeAreas.isEmpty ? 'Where you spent in $monthName.' : 'In $placeAreas.',
            unit: places.length == 1 ? ' place' : ' places',
            series: five,
            hi: five.length - 1,
          );
        }
        final top = places.first;
        final all = places.fold<double>(0, (a, p) => a + p.$2);
        final pct = all > 0 ? (top.$2 / all * 100).round() : 0;
        final n = top.$3;
        return TileValue(
          top.$1.split(',').first.trim(),
          '${money(top.$2)}, ${n == 1 ? 'once' : '$n times'}. $pct% of spending at places.',
          series: five,
          hi: five.length - 1,
          ink: true,
        );
    }
    return const TileValue.empty('');
  }

  static String _names(List<String> l) =>
      l.isEmpty
          ? 'your groups'
          : l.length == 1
          ? l.first
          : '${l.first} and ${l.length - 1} more';

  /// Months from the phone's entries, with the server's six months laid over them
  /// (the server has everything, the phone may not).
  static List<MonthMoney> months({
    required DateTime upTo,
    required Iterable<(DateTime, double, bool)> entries,
    List<double> serverIncome = const [],
    List<double> serverSpent = const [],
    int count = 13,
  }) {
    final inc = <int, double>{}, out = <int, double>{};
    int key(DateTime d) => d.year * 12 + d.month - 1;
    for (final (date, amount, income) in entries) {
      final k = key(date);
      if (income) {
        inc[k] = (inc[k] ?? 0) + amount;
      } else {
        out[k] = (out[k] ?? 0) + amount;
      }
    }
    final last = key(upTo);
    final n = math.min(serverIncome.length, serverSpent.length);
    for (var i = 0; i < n; i++) {
      final k = last - (n - 1 - i);
      if (serverIncome[i] > 0) inc[k] = serverIncome[i];
      if (serverSpent[i] > 0) out[k] = serverSpent[i];
    }
    return [
      for (var k = last - count + 1; k <= last; k++)
        MonthMoney(DateTime(k ~/ 12, k % 12 + 1), inc[k] ?? 0, out[k] ?? 0),
    ];
  }
}
