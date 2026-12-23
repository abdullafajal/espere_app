/// Payments Espere added by itself, outside their own screen: the "Auto" tag on a row, the
/// "added for you" pill under Add expense, and the sheet that asks before the same payment is
/// added a second time by hand.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/transaction.dart';
import '../services/auto_expense_service.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../utils/icon_mapper.dart';
import 'transaction_tile.dart';

/// The small "Auto" tag beside an entry's name, until the person has checked it.
class AutoTag extends StatelessWidget {
  final int id;
  const AutoTag(this.id, {super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<int>>(
        valueListenable: AutoExpenseService.tagged,
        builder: (context, ids, _) => !ids.contains(id)
            ? const SizedBox.shrink()
            : Semantics(
                label: 'Added automatically, not checked yet',
                excludeSemantics: true,
                child: Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
                  decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(9)),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bolt_rounded, size: 12, color: AppColors.dark),
                      SizedBox(width: 1),
                      Text('Auto', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.dark)),
                    ],
                  ),
                ),
              ),
      );
}

/// "₹1,208", with paise only when there are some.
String autoMoney(num v, String symbol) =>
    '$symbol${NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: v == v.roundToDouble() ? 0 : 2).format(v)}';

/// Under Add expense: how many payments wait for a look, and how much they are.
class AutoReviewPill extends StatelessWidget {
  final AutoEntries entries;
  final String symbol;
  final VoidCallback onTap;
  const AutoReviewPill({super.key, required this.entries, required this.symbol, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final n = entries.waiting;
    final expenses = [
      for (final e in entries.toCheck)
        if (e.txn.isExpense) double.tryParse(e.txn.amount) ?? 0,
      for (final r in entries.unsure)
        if (r.txn.type == 'expense') r.txn.amount,
    ];
    final total = expenses.fold<double>(0, (a, b) => a + b);
    final title = n == 0 ? 'Added for you' : (entries.unsure.isEmpty ? '$n added for you' : '$n to check');
    final sub = n == 0
        ? (entries.checked.isEmpty ? 'New payments show up here' : 'All checked')
        : '${total > 0 ? '${autoMoney(total, symbol)} · ' : ''}${n == 1 ? 'Is this right?' : 'Are these right?'}';
    final icons = [
      for (final e in entries.toCheck) IconMapper.map(e.txn.category.icon),
      for (final _ in entries.unsure) Icons.help_rounded,
    ].take(3).toList();
    if (icons.isEmpty) icons.add(Icons.bolt_rounded);
    const d = 38.0, step = 25.0;
    return Semantics(
      button: true,
      label: '$title. $sub',
      excludeSemantics: true,
      child: SpringPress(
        scale: 0.98,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            boxShadow: AppShadows.soft,
          ),
          child: Row(
            children: [
              SizedBox(
                width: d + step * (icons.length - 1),
                height: d,
                child: Stack(
                  children: [
                    for (var i = icons.length - 1; i >= 0; i--)
                      Positioned(
                        left: i * step,
                        child: Container(
                          width: d,
                          height: d,
                          decoration: BoxDecoration(
                            color: AppColors.categoryFill,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.card, width: 2.5),
                          ),
                          child: Icon(icons[i], size: 18, color: AppColors.categoryInk),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.rowTitle),
                    const SizedBox(height: 1),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.rowSub),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 36,
                height: 36,
                decoration:
                    BoxDecoration(color: n == 0 ? AppColors.surface : AppColors.accent, shape: BoxShape.circle),
                child: const Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.dark),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the person answered in [askIfDouble]. Neither set: go on and add it.
class DoubleAnswer {
  /// The entry to keep instead of adding another one.
  final TransactionModel? keep;

  /// Closed without an answer: nothing is added.
  final bool cancelled;
  const DoubleAnswer({this.keep, this.cancelled = false});
}

/// Before an entry is added by hand: did Espere already add this payment? Asks only when an
/// automatic entry of the same amount is within two hours of it.
Future<DoubleAnswer> askIfDouble(
  BuildContext context, {
  required double amount,
  required String type,
  required String symbol,
  DateTime? when,
}) async {
  AutoEntry? match;
  try {
    match = await AutoExpenseService.findDouble(amount: amount, type: type, when: when);
  } catch (_) {
    // Never stand in the way of adding an expense.
  }
  if (match == null || !context.mounted) return const DoubleAnswer();
  final entry = match.txn;
  AppHaptics.warn();
  final same = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DoubleSheet(entry: entry, symbol: symbol),
  );
  if (same == null) return const DoubleAnswer(cancelled: true);
  if (same) return DoubleAnswer(keep: entry);
  await AutoExpenseService.notADouble(entry.id);
  return const DoubleAnswer();
}

/// "4 minutes ago", "2 hours ago", or the time.
String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.isNegative || d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return d.inMinutes == 1 ? 'a minute ago' : '${d.inMinutes} minutes ago';
  if (d.inHours < 12) return d.inHours == 1 ? 'an hour ago' : '${d.inHours} hours ago';
  return 'on ${DateFormat('d MMM, h:mm a').format(t)}';
}

class _DoubleSheet extends StatelessWidget {
  final TransactionModel entry;
  final String symbol;
  const _DoubleSheet({required this.entry, required this.symbol});

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxxl)),
        ),
        padding: EdgeInsets.fromLTRB(20, 24, 20, 12 + MediaQuery.of(context).padding.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Already added', style: AppText.screenTitle),
              const SizedBox(height: 6),
              Text(
                'Espere added this payment by itself ${_ago(entry.date.toLocal())}. Is it the same one?',
                style: AppText.rowSub.copyWith(fontSize: 13.5, height: 1.4),
              ),
              const SizedBox(height: 16),
              TransactionTile(transaction: entry, currencySymbol: symbol),
              const SizedBox(height: 18),
              SpringPress(
                haptic: HapticKind.confirm,
                onTap: () => Navigator.pop(context, true),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 54),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(27)),
                  child: const Text('Same payment, keep one',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
              ),
              SpringPress(
                onTap: () => Navigator.pop(context, false),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 50),
                  alignment: Alignment.center,
                  color: Colors.transparent,
                  child: const Text('Different payment, add it too',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.dark)),
                ),
              ),
            ],
          ),
        ),
      );
}
