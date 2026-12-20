import 'package:espere_app/services/usual_amounts.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> t(int cat, String amount, int day, {String type = 'expense'}) => {
      'type': type,
      'amount': amount,
      'date': DateTime(2026, 12, day).toIso8601String(),
      'category': {'id': cat, 'name': 'C$cat'},
    };

void main() {
  test('median of a category with at least three expenses', () {
    final u = UsualAmounts.of([t(1, '40.00', 1), t(1, '180.00', 2), t(1, '250.00', 3), t(2, '60.00', 1), t(2, '60.00', 2)]);
    expect(u[1], 180);
    expect(u.containsKey(2), isFalse); // only two
  });

  test('income and uncategorised entries are left out; even counts take the middle two', () {
    final u = UsualAmounts.of([
      t(1, '100.00', 1),
      t(1, '200.00', 2),
      t(1, '300.00', 3),
      t(1, '401.00', 4),
      t(1, '9000.00', 5, type: 'income'),
      t(0, '50.00', 5),
    ]);
    expect(u[1], 250); // 100, 200, 300, 401 → (200 + 300) / 2
  });

  test('only the latest 20 count', () {
    final list = [
      for (var d = 1; d <= 10; d++) t(3, '1000.00', d), // old, large
      for (var d = 11; d <= 30; d++) t(3, '50.00', d), // latest 20, small
    ];
    expect(UsualAmounts.of(list)[3], 50);
  });
}
