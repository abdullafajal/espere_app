import 'package:espere_app/models/category.dart';
import 'package:espere_app/models/transaction.dart';
import 'package:espere_app/services/keep_more.dart';
import 'package:flutter_test/flutter_test.dart';

TransactionModel _t(int id, double amount, String note, {int day = 3, int cat = 1}) => TransactionModel(
  id: id,
  amount: amount.toStringAsFixed(2),
  type: 'expense',
  category: CategoryModel(id: cat, name: 'Food', icon: 'restaurant', color: '#000000', isSystem: true, type: 'expense'),
  date: DateTime(2026, 12, day, 12),
  notes: note,
);

void main() {
  final dec = DateTime(2026, 12);
  DateTime d(int day) => DateTime(2026, 12, day);

  group('stats', () {
    test('kept is the share minus spent on finished days; today counts only when done', () {
      final byDate = {d(1): 400.0, d(2): 1600.0, d(3): 0.0, d(4): 900.0};
      final s = KeepMore.stats(byDate: byDate, month: dec, day: 4, share: 1000, doneToday: false);
      // days 1–3: 600 + 0 (over) + 1000
      expect(s.kept, 1600);
      expect(s.counted, 3);
      expect(s.underDays, {1, 3});
      expect(s.streak, 1);
      expect(s.best, 1);
      final done = KeepMore.stats(byDate: byDate, month: dec, day: 4, share: 1000, doneToday: true);
      expect(done.kept, 1700);
      expect(done.streak, 2);
      expect(done.best, 2);
    });

    test('the best run is remembered after a break', () {
      final byDate = {d(1): 10.0, d(2): 10.0, d(3): 10.0, d(4): 5000.0, d(5): 10.0};
      final s = KeepMore.stats(byDate: byDate, month: dec, day: 6, share: 1000, doneToday: false);
      expect(s.best, 3);
      expect(s.streak, 1);
    });

    test('no income share means nothing to keep', () {
      final s = KeepMore.stats(byDate: {d(1): 10.0}, month: dec, day: 5, share: 0, doneToday: true);
      expect(s.kept, 0);
      expect(s.counted, 0);
    });

    test('the first day of the month has nothing counted yet', () {
      final s = KeepMore.stats(byDate: const {}, month: dec, day: 1, share: 1000, doneToday: false);
      expect(s.counted, 0);
      expect(s.perDay, 0);
    });
  });

  group('small buys', () {
    test('groups repeat small buys by note, three or more, biggest total first', () {
      final list = [
        for (var i = 0; i < 5; i++) _t(i, 20, 'Chai'),
        for (var i = 0; i < 3; i++) _t(10 + i, 450, 'swiggy'),
        _t(20, 30, 'Pen'),
        _t(21, 30, 'Pen'),
        for (var i = 0; i < 4; i++) _t(30 + i, 900, 'Rent share'), // too big to be a small buy
      ];
      final out = KeepMore.smallBuys(list);
      expect(out.map((b) => b.label), ['swiggy', 'Chai']);
      expect(out.first.total, 1350);
      expect(out.last.count, 5);
    });

    test('entries without a note group by category', () {
      final out = KeepMore.smallBuys([for (var i = 0; i < 3; i++) _t(i, 50, '', cat: 7)]);
      expect(out.single.label, 'Food');
      expect(out.single.key, 'cat:7');
    });
  });

  group('week target', () {
    test('90% of the usual week, rounded down to 100', () {
      final today = d(30);
      final byDate = {for (var k = 7; k < 35; k++) today.subtract(Duration(days: k)): 1000.0};
      // 28 days × 1000 / 4 weeks = 7000 a week → 6300
      expect(KeepMore.weekTarget(byDate, today, 1400), 6300);
    });

    test('falls back to 90% of a week\'s share with no history', () {
      expect(KeepMore.weekTarget(const {}, d(10), 1000), 6300);
      expect(KeepMore.weekTarget(const {}, d(10), 0), isNull);
    });
  });
}
