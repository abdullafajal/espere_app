import 'package:espere_app/models/transaction.dart';
import 'package:espere_app/services/csv_export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TransactionModel t(DateTime d, String notes) => TransactionModel.fromJson({
        'id': 1, 'amount': '20.00', 'type': 'expense', 'category': {'id': 1, 'name': 'Food, etc'},
        'date': d.toUtc().toIso8601String(), 'payment_method': 'upi', 'payment_method_display': 'UPI', 'notes': notes,
      });
  final now = DateTime(2026, 3, 15, 12);

  test('periods, quotes, and no formulas', () {
    final list = [
      t(DateTime(2026, 3, 1, 9, 5), 'a "b"'),
      t(DateTime(2026, 2, 28, 23, 59), '=1+1'),
      t(DateTime(2024, 1, 1), 'old'),
    ];
    expect(CsvExport.of(list, 'current_month', now: now).trim().split('\r\n'), [
      'Date,Time,Type,Category,Amount,Payment Method,Notes',
      '2026-03-01,09:05,Expense,"Food, etc",20.00,UPI,"a ""b"""',
    ]);
    expect(CsvExport.of(list, 'last_month', now: now), contains("'=1+1"));
    int rows(String p, {DateTime? a, DateTime? b}) =>
        CsvExport.of(list, p, start: a, end: b, now: now).trim().split('\r\n').length - 1;
    expect([rows('last_month'), rows('3m'), rows('all')], [1, 2, 3]);
    expect(rows('custom', a: DateTime(2026, 2, 28), b: DateTime(2026, 2, 28)), 1);
  });
}
