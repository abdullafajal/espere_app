/// Home's "Keep more" cards: the kept jar, days under your share, and a saving goal.
/// They praise what wasn't spent and turn it into something people want, so the next
/// skip feels worth it. Numbers come from [KeepMore] (lib/services/keep_more.dart).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/keep_more.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../utils/app_toast.dart';
import 'progress_bar.dart';
import 'ui_kit.dart';

String _money(double v, String symbol) =>
    '$symbol${NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: 0).format(v.round())}';

/// A buy offered as a one-tap skip: what it is, how much, its category icon.
class SkipOption {
  final String label;
  final double amount;
  final IconData icon;
  const SkipOption(this.label, this.amount, this.icon);
}

/// The top of every keep-more card: round icon, topic, an optional badge on the right.
class _Top extends StatelessWidget {
  final IconData icon;
  final String topic;
  final String? badge;
  final bool dark;
  const _Top({required this.icon, required this.topic, this.badge, this.dark = false});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: dark ? AppColors.darkCardRaised : KitColors.plate, shape: BoxShape.circle),
          child: Icon(icon, size: 17, color: dark ? AppColors.accent : AppColors.text),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            topic.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: .7,
              color: dark ? AppColors.darkMuted : AppColors.muted,
            ),
          ),
        ),
        if (badge != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(8)),
            child: Text(
              badge!,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.dark),
            ),
          ),
      ],
    );
  }
}

BoxDecoration _cardDeco(bool dark) => BoxDecoration(
  color: dark ? AppColors.dark : AppColors.card,
  borderRadius: BorderRadius.circular(26),
  boxShadow: dark ? AppShadows.elevated : AppShadows.soft,
);

Widget _big(String value, String? unit, {bool dark = false}) => Text.rich(
  TextSpan(
    children: [
      TextSpan(text: value),
      if (unit != null)
        TextSpan(
          text: '  $unit',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
            color: dark ? AppColors.darkMuted : AppColors.muted,
          ),
        ),
    ],
  ),
  style: TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w800,
    letterSpacing: -1,
    height: 1.1,
    color: dark ? Colors.white : AppColors.text,
    fontFeatures: const [FontFeature.tabularFigures()],
  ),
);

TextStyle _why(bool dark) => TextStyle(
  fontSize: 12.5,
  height: 1.45,
  fontWeight: FontWeight.w500,
  color: dark ? KitColors.paper : AppColors.muted,
);
TextStyle _em(bool dark) => TextStyle(fontWeight: FontWeight.w800, color: dark ? AppColors.accent : AppColors.text);

// ─── The kept jar ──────────────────────────────────────────────────────────

/// What was kept under the daily share this month, as a jar filling toward a fifth of
/// the income, with one-tap skips for the things bought most.
class KeepJarCard extends StatelessWidget {
  final KeepStats stats;
  final double income;
  final int daysInMonth;
  final String symbol;
  final List<SkipOption> options;

  /// Labels skipped today, and every skip this month (label, amount).
  final Set<String> skippedToday;
  final List<(int, String, double)> skips;
  final ValueChanged<SkipOption> onSkip;

  const KeepJarCard({
    super.key,
    required this.stats,
    required this.income,
    required this.daysInMonth,
    required this.symbol,
    required this.options,
    required this.skippedToday,
    required this.skips,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final target = income * 0.2;
    final fill = target > 0 ? (stats.kept / target).clamp(0.0, 1.0) : 0.0;
    final pace = stats.kept + stats.perDay * math.max(0, daysInMonth - stats.counted);
    final skipped = skips.fold<double>(0, (a, s) => a + s.$3);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDeco(false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Top(
            icon: Icons.savings_rounded,
            topic: 'Kept this month',
            badge: stats.counted > 0 ? '+${_money(stats.perDay, symbol)} a day' : null,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _Jar(fill: fill),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _big(_money(stats.kept, symbol), null),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        children:
                            stats.counted == 0
                                ? [const TextSpan(text: 'Days you stay under your daily share fill the jar.')]
                                : [
                                  TextSpan(
                                    text:
                                        'Under your daily share in ${stats.counted} ${stats.counted == 1 ? 'day' : 'days'}. ',
                                  ),
                                  if (stats.kept >= target && target > 0)
                                    TextSpan(text: 'Past 20% of your income. Lovely.', style: _em(false))
                                  else ...[
                                    const TextSpan(text: 'At this pace: '),
                                    TextSpan(text: _money(pace, symbol), style: _em(false)),
                                    const TextSpan(text: ' by the end of the month.'),
                                  ],
                                ],
                      ),
                      style: _why(false),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (options.isNotEmpty) ...[
            const SizedBox(height: 12),
            Plate(
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    skips.isEmpty
                        ? 'Skip one of these today'
                        : 'Skipped ${skips.length} ${skips.length == 1 ? 'buy' : 'buys'} this month · ${_money(skipped, symbol)} not spent',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.muted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final o in options) _skipChip(o, skippedToday.contains(o.label))],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _skipChip(SkipOption o, bool done) => SpringPress(
    haptic: HapticKind.none,
    onTap: done ? null : () => onSkip(o),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: AppMotion.easeOut,
      padding: const EdgeInsets.fromLTRB(5, 5, 10, 5),
      decoration: BoxDecoration(
        color: done ? AppColors.accent : AppColors.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: done ? AppColors.card.withValues(alpha: .5) : KitColors.plate,
              shape: BoxShape.circle,
            ),
            child: Icon(o.icon, size: 13, color: AppColors.text),
          ),
          const SizedBox(width: 6),
          Text(
            '${done ? 'Skipped' : 'Skip'} ${o.label} ${_money(o.amount, symbol)}',
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.text),
          ),
        ],
      ),
    ),
  );
}

/// A jar that fills with the accent, on the app's spring.
class _Jar extends StatelessWidget {
  final double fill;
  const _Jar({required this.fill});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 62,
      height: 76,
      decoration: BoxDecoration(
        color: KitColors.plate,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(14), bottom: Radius.circular(18)),
        border: Border.all(color: KitColors.track, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.bottomCenter,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: fill),
        duration: const Duration(milliseconds: 900),
        curve: Curves.elasticOut,
        builder:
            (context, f, _) => FractionallySizedBox(
              heightFactor: f.clamp(0.0, 1.0),
              widthFactor: 1,
              child: Container(color: AppColors.accent),
            ),
      ),
    );
  }
}

// ─── Days under your share ─────────────────────────────────────────────────

/// A dot for each day of the month: accent when it stayed under the daily share.
class StreakCard extends StatelessWidget {
  final KeepStats stats;
  final int day;
  final int daysInMonth;
  final double share;
  final String symbol;

  const StreakCard({
    super.key,
    required this.stats,
    required this.day,
    required this.daysInMonth,
    required this.share,
    required this.symbol,
  });

  @override
  Widget build(BuildContext context) {
    final s = stats.streak;
    final toBeat = stats.best - s;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDeco(false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Top(
            icon: Icons.local_fire_department_rounded,
            topic: 'Under your share',
            badge: stats.best > 0 ? 'Best: ${stats.best} ${stats.best == 1 ? 'day' : 'days'}' : null,
          ),
          const SizedBox(height: 10),
          _big('$s ${s == 1 ? 'day' : 'days'}', 'in a row'),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              const cols = 10, gap = 6.0;
              final size = (box.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (var d = 1; d <= daysInMonth; d++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      curve: AppMotion.easeOut,
                      width: size,
                      height: math.min(size, 18),
                      decoration: BoxDecoration(
                        color:
                            stats.underDays.contains(d)
                                ? AppColors.accent
                                : d <= stats.counted
                                ? AppColors.mutedLight
                                : KitColors.track,
                        borderRadius: BorderRadius.circular(9),
                        border: d == day ? Border.all(color: AppColors.dark, width: 2) : null,
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children:
                  stats.counted == 0
                      ? [TextSpan(text: 'Stay under ${_money(share, symbol)} today to start a run.')]
                      : s >= stats.best && s > 0
                      ? [
                        const TextSpan(text: 'Your best run this month. '),
                        TextSpan(text: 'Keep it going today.', style: _em(false)),
                      ]
                      : [
                        TextSpan(text: '$toBeat more', style: _em(false)),
                        TextSpan(text: ' to beat your best run. Stay under ${_money(share, symbol)} today.'),
                      ],
            ),
            style: _why(false),
          ),
        ],
      ),
    );
  }
}

// ─── A saving goal ─────────────────────────────────────────────────────────

/// What the person is saving for: how far, how many days away at the pace they keep
/// money, and how much sooner one skip makes it.
class GoalCard extends StatelessWidget {
  final SavingGoal? goal;
  final KeepStats stats;
  final String symbol;

  /// A buy to put aside instead (the biggest of the usual ones), if any.
  final SkipOption? suggestion;
  final VoidCallback onEdit;
  final VoidCallback onPutAside;

  const GoalCard({
    super.key,
    required this.goal,
    required this.stats,
    required this.symbol,
    required this.suggestion,
    required this.onEdit,
    required this.onPutAside,
  });

  @override
  Widget build(BuildContext context) {
    final g = goal;
    if (g == null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: _cardDeco(false),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Top(icon: Icons.flag_rounded, topic: 'Saving for'),
            const SizedBox(height: 10),
            _big('Something you want', null),
            const SizedBox(height: 4),
            Text(
              'A trip, a phone, a gift. Name it and Espere shows how close it is, and how much sooner each skip makes it.',
              style: _why(false),
            ),
            const SizedBox(height: 12),
            CardAction(label: 'Set a goal', icon: Icons.add_rounded, onTap: onEdit),
          ],
        ),
      );
    }
    final reached = g.saved >= g.amount;
    final perDay = stats.perDay;
    final daysAway = perDay > 0 ? (g.left / perDay).ceil() : null;
    final sooner = suggestion != null && perDay > 0 ? math.max(1, (suggestion!.amount / perDay).round()) : null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDeco(true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpringPress(
            haptic: HapticKind.none,
            onTap: onEdit,
            child: _Top(
              icon: Icons.flag_rounded,
              topic: 'Saving for',
              badge:
                  reached
                      ? 'Reached'
                      : daysAway != null
                      ? '$daysAway ${daysAway == 1 ? 'day' : 'days'} away'
                      : null,
              dark: true,
            ),
          ),
          const SizedBox(height: 10),
          _big(g.name, null, dark: true),
          const SizedBox(height: 2),
          Text(
            '${_money(g.saved, symbol)} of ${_money(g.amount, symbol)}',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.darkMuted),
          ),
          const SizedBox(height: 10),
          ProgressBar(value: g.saved / g.amount, height: 10, color: AppColors.accent, track: AppColors.darkCardRaised),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children:
                  reached
                      ? [const TextSpan(text: 'You saved it all. '), TextSpan(text: 'Enjoy it.', style: _em(true))]
                      : suggestion != null && sooner != null
                      ? [
                        TextSpan(
                          text: 'Skip one ${suggestion!.label} (${_money(suggestion!.amount, symbol)}) and it\'s ',
                        ),
                        TextSpan(text: '$sooner ${sooner == 1 ? 'day' : 'days'} sooner', style: _em(true)),
                        const TextSpan(text: '.'),
                      ]
                      : [TextSpan(text: '${_money(g.left, symbol)} to go. Every skip you put aside brings it closer.')],
            ),
            style: _why(true),
          ),
          if (!reached && suggestion != null) ...[
            const SizedBox(height: 12),
            CardAction(
              label: 'Put ${_money(suggestion!.amount, symbol)} aside for ${g.name}',
              icon: Icons.arrow_forward_rounded,
              onTap: onPutAside,
              onDark: true,
            ),
          ],
        ],
      ),
    );
  }
}

/// Set, change or remove the saving goal. Pops a [SavingGoal], or `false` to remove.
class GoalSheet extends StatefulWidget {
  final SavingGoal? current;
  final String symbol;
  const GoalSheet({super.key, required this.current, required this.symbol});

  @override
  State<GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends State<GoalSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.current?.name ?? '');
  late final TextEditingController _amount = TextEditingController(
    text: widget.current != null ? widget.current!.amount.round().toString() : '',
  );
  late final TextEditingController _saved = TextEditingController(
    text: widget.current != null && widget.current!.saved > 0 ? widget.current!.saved.round().toString() : '',
  );

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _saved.dispose();
    super.dispose();
  }

  InputDecoration _deco(String label, {String? prefix}) => InputDecoration(labelText: label, prefixText: prefix);

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(24, 20, 24, MediaQuery.of(context).viewInsets.bottom + 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Saving for', style: AppText.section)),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, color: AppColors.muted),
              ),
            ],
          ),
          const Text('Name it and say how much it costs.', style: AppText.rowSub),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: _deco('What for (e.g. Goa trip)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            decoration: _deco('How much', prefix: widget.symbol),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _saved,
            keyboardType: TextInputType.number,
            decoration: _deco('Already put aside (optional)', prefix: widget.symbol),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              if (widget.current != null) ...[
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Remove')),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: () {
                      final name = _name.text.trim();
                      final amount = double.tryParse(_amount.text.replaceAll(',', '')) ?? 0;
                      final saved = double.tryParse(_saved.text.replaceAll(',', '')) ?? 0;
                      if (name.isEmpty || amount <= 0) {
                        AppToast.info(context, 'Add a name and an amount.');
                        return;
                      }
                      Navigator.pop(context, SavingGoal(name: name, amount: amount, saved: math.min(saved, amount)));
                    },
                    child: const Text('Save'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── After "Done for today" ────────────────────────────────────────────────

/// Before a new expense for today is saved: if the person said they were done for
/// today, ask once, gently, whether to add it anyway. Returns true to go ahead (and
/// then clears "done", since today is no longer done); false keeps their word.
/// Spending on another day, income, and edits never ask.
Future<bool> confirmSpendAfterDone(
  BuildContext context, {
  required double amount,
  required String symbol,
  DateTime? date,
}) async {
  if (date != null && !DateUtils.isSameDay(date, DateTime.now())) return true;
  if (!await KeepMore.isDoneToday()) return true;
  if (!context.mounted) return true;
  AppHaptics.warn();
  final add = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (_) => _DoneSheet(amount: amount, symbol: symbol),
  );
  if (add == true) {
    await KeepMore.setDoneToday(false);
    return true;
  }
  return false;
}

class _DoneSheet extends StatelessWidget {
  final double amount;
  final String symbol;
  const _DoneSheet({required this.amount, required this.symbol});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(24, 22, 24, MediaQuery.of(context).padding.bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
            child: const Icon(Icons.savings_rounded, color: AppColors.dark),
          ),
          const SizedBox(height: 14),
          const Text('You said you\'re done for today', style: AppText.section),
          const SizedBox(height: 6),
          Text(
            amount > 0
                ? 'Adding ${_money(amount, symbol)} now comes out of what you kept today. Still add it?'
                : 'Adding this now comes out of what you kept today. Still add it?',
            style: AppText.rowSub,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: OutlinedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add anyway')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Keep my word'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
