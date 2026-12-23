/// "Export to CSV": made on the phone from the entries it has, so it works offline and for
/// encrypted entries too.
library;

import 'package:intl/intl.dart';

import '../models/transaction.dart';
import 'cache_service.dart';

class CsvExport {
  CsvExport._();

  /// [period]: current_month, last_month, 3m, 6m, 1y, custom (with [start] and [end]) or all.
  static Future<String> make(String period, {DateTime? start, DateTime? end}) async {
    final cached = await CacheService.getCachedTransactions();
    final list = [
      for (final t in ((cached?['transactions'] as List?) ?? const []).whereType<Map>())
        TransactionModel.fromJson(Map<String, dynamic>.from(t)),
    ];
    return of(list, period, start: start, end: end, now: DateTime.now());
  }

  static String of(List<TransactionModel> list, String period,
      {DateTime? start, DateTime? end, required DateTime now}) {
    final month = DateTime(now.year, now.month);
    final today = DateTime(now.year, now.month, now.day);
    DateTime back(int days) {
      final d = DateTime(today.year, today.month, today.day - days);
      return DateTime(d.year, d.month);
    }

    final (DateTime? from, DateTime? until) = switch (period) {
      'current_month' || '1m' => (month, null),
      'last_month' => (DateTime(now.year, now.month - 1), month),
      '3m' => (back(90), null),
      '6m' => (back(180), null),
      '1y' => (DateTime(now.year), null),
      'custom' when start != null && end != null => (
          DateTime(start.year, start.month, start.day),
          DateTime(end.year, end.month, end.day + 1),
        ),
      _ => (null, null),
    };
    final rows = [
      for (final t in list)
        if ((from == null || !t.date.toLocal().isBefore(from)) && (until == null || t.date.toLocal().isBefore(until))) t,
    ]..sort((a, b) => b.date.compareTo(a.date));
    final out = StringBuffer('Date,Time,Type,Category,Amount,Payment Method,Notes\r\n');
    for (final t in rows) {
      final d = t.date.toLocal();
      out.write([
        DateFormat('yyyy-MM-dd').format(d),
        DateFormat('HH:mm').format(d),
        t.isIncome ? 'Income' : 'Expense',
        t.category.name,
        t.amount,
        t.paymentMethodDisplay,
        t.notes,
      ].map(_cell).join(','));
      out.write('\r\n');
    }
    return out.toString();
  }

  /// Quotes what needs it. Words starting like a formula get a ' so a spreadsheet never runs them.
  static String _cell(String v) {
    if (v.startsWith(RegExp(r'[=+\-@\t\r]'))) v = "'$v";
    return v.contains(RegExp('[",\r\n]')) ? '"${v.replaceAll('"', '""')}"' : v;
  }
}
