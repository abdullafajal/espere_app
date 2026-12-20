/// "Usual ₹180" on Quick Add: what a person usually spends in each category, from the
/// entries on the phone. The middle amount (median) of the latest 20 expenses in that
/// category, once there are at least 3, rounded to whole rupees.
library;

class UsualAmounts {
  UsualAmounts._();

  static const latest = 20;
  static const atLeast = 3;

  /// Category id → usual amount, from cached transaction maps (`type`, `amount`,
  /// `date`, `category.id`).
  static Map<int, double> of(List<Map<String, dynamic>> transactions) {
    final byCat = <int, List<(DateTime, double)>>{};
    for (final t in transactions) {
      if (t['type'] != 'expense') continue;
      final cat = t['category'];
      final id = cat is Map ? (cat['id'] as num?)?.toInt() : null;
      final amount = double.tryParse('${t['amount']}');
      final date = DateTime.tryParse('${t['date']}');
      if (id == null || id == 0 || amount == null || amount <= 0 || date == null) continue;
      (byCat[id] ??= []).add((date, amount));
    }
    final out = <int, double>{};
    byCat.forEach((id, list) {
      if (list.length < atLeast) return;
      list.sort((a, b) => b.$1.compareTo(a.$1));
      final amounts = list.take(latest).map((e) => e.$2).toList()..sort();
      final n = amounts.length;
      final mid = n.isOdd ? amounts[n ~/ 2] : (amounts[n ~/ 2 - 1] + amounts[n ~/ 2]) / 2;
      out[id] = mid.roundToDouble();
    });
    return out;
  }
}
