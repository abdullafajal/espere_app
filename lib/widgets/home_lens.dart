/// Home's top card: one yardstick (the month's income) at three zoom levels.
///
/// - Month: what's left of the month's income, a bar of the income (each category's
///   share of what was spent, the rest in lime) with a mark for how much of the month has
///   gone, one sentence on the pace, and Spent / Earned / vs last month.
/// - Week: seven days against the daily share (income ÷ days); tap a day to read it; go
///   back week by week.
/// - Today: today against today's share and today's entries.
///
/// Swipe the card or tap the tabs. An earlier month shows only the Month view.
///
/// Everything on it can be set in Customise Home ([HomeTopConfig]): ink or white,
/// full or compact, which tabs, Month's big number, picture and tiles, and what Week
/// and Today show.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/home_layout.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'home_charts.dart';
import 'progress_bar.dart';
import 'ui_kit.dart';

/// A category's spending in the month (largest first).
class LensCategory {
  final String name;
  final IconData icon;
  final double spent;
  const LensCategory(this.name, this.icon, this.spent);
}

/// One of today's entries, or a usual buy offered as a chip.
class LensEntry {
  final IconData icon;
  final String label;
  final String sub;
  final double amount;

  /// When it happened (today's entries, for the day's timeline).
  final DateTime? at;
  const LensEntry(this.icon, this.label, this.sub, this.amount, [this.at]);
}

class HomeLensData {
  final DateTime month;
  final bool isThisMonth;

  /// Today's day of the month (this month), or the month's length (an earlier one).
  final int day;
  final int days;
  final double income;
  final double spent;
  final List<LensCategory> categories;

  /// Spending by date (day only) — for the week view, which can cross into last month.
  final Map<DateTime, double> byDate;

  /// What was spent last month by the same day (null when unknown).
  final double? lastMonthSameDay;
  final List<LensEntry> today;
  final List<LensEntry> usual;
  final String symbol;

  /// The person said they're done spending for today (Today shows what that keeps).
  final bool doneToday;

  /// Kept under the daily share on the days that are over (Keep more's jar).
  final double keptSoFar;

  const HomeLensData({
    required this.month,
    required this.isThisMonth,
    required this.day,
    required this.days,
    required this.income,
    required this.spent,
    required this.categories,
    required this.byDate,
    required this.lastMonthSameDay,
    required this.today,
    required this.usual,
    required this.symbol,
    this.doneToday = false,
    this.keptSoFar = 0,
  });

  double get share => income > 0 ? income / days : 0;
  double get left => income - spent;
  double get todaySpent => today.fold<double>(0, (a, e) => a + e.amount);
}

/// The colours of the top card: ink (as it comes) or white.
class LensInk {
  final bool white;
  const LensInk(this.white);

  Color get bg => white ? AppColors.card : AppColors.dark;
  Color get text => white ? AppColors.text : Colors.white;
  Color get muted => white ? AppColors.muted : AppColors.darkMuted;
  Color get faint => white ? AppColors.mutedLight : AppColors.darkFaint;
  Color get plate => white ? KitColors.plate : KitColors.plateDark;
  Color get raised => white ? KitColors.track : AppColors.darkCardRaised;
  Color get paper => white ? AppColors.text : KitColors.paper;

  /// Amounts that should stand out: the accent on ink, ink on white (lime text can't be
  /// read on white).
  Color get money => white ? AppColors.dark : AppColors.accent;

  /// A day over its share in a chart.
  Color get over => white ? AppColors.dark : Colors.white;
  Color part(int i) => white ? KitColors.light(i + 1) : KitColors.dark(i);
  List<BoxShadow> get shadow => white ? AppShadows.soft : AppShadows.elevated;
}

class HomeLensCard extends StatefulWidget {
  final HomeLensData data;
  final VoidCallback onPickMonth;
  final ValueChanged<int> onUsual;

  /// "Done for today" on the Today view; null hides the button.
  final VoidCallback? onDoneToday;

  /// The view it opens on (0 Month, 1 Week, 2 Today), as set in Customise Home.
  final int initialLens;

  /// How the person set the card up (colour, size, tabs, what each view shows).
  final HomeTopConfig config;

  const HomeLensCard({
    super.key,
    required this.data,
    required this.onPickMonth,
    required this.onUsual,
    this.onDoneToday,
    this.initialLens = 0,
    this.config = const HomeTopConfig(),
  });

  @override
  State<HomeLensCard> createState() => _HomeLensCardState();
}

class _HomeLensCardState extends State<HomeLensCard> {
  int _lens = 0;
  int _forward = 1; // which way the content slides when the lens changes
  int _weeksBack = 0;
  int? _weekDay;
  int? _todayPick;

  HomeLensData get d => widget.data;
  HomeTopConfig get c => widget.config;
  LensInk get k => LensInk(c.white);

  /// The views this card has: the person's tabs this month, only Month for another.
  List<int> get _views => d.isThisMonth ? c.views : const [0];

  @override
  void initState() {
    super.initState();
    _lens = _views.contains(widget.initialLens) ? widget.initialLens : _views.first;
  }

  @override
  void didUpdateWidget(HomeLensCard old) {
    super.didUpdateWidget(old);
    if (!_views.contains(_lens)) _lens = _views.first;
  }

  /// Splits [text] so each amount (symbol + digits) stands out, so the plan reads at a
  /// glance.
  List<TextSpan> _withMoney(String text) {
    final money = RegExp('${RegExp.escape(d.symbol)}[\\d,]+');
    final spans = <TextSpan>[];
    var at = 0;
    for (final m in money.allMatches(text)) {
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      spans.add(TextSpan(text: m[0], style: TextStyle(color: k.money, fontWeight: FontWeight.w800)));
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return spans;
  }

  String _m(double v) {
    final f = NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: 0);
    return '${v < 0 ? '−' : ''}${d.symbol}${f.format(v.abs().round())}';
  }

  void _show(int l) {
    if (l == _lens || !_views.contains(l)) return;
    setState(() {
      _forward = l > _lens ? 1 : -1;
      _lens = l;
    });
  }

  Widget _pane(int l) => switch (l) {
    1 => _week(),
    2 => _today(),
    _ => _month(),
  };

  TextStyle get _label => TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: k.muted);

  @override
  Widget build(BuildContext context) {
    final views = _views;
    final tabs = views.length > 1;
    final at = views.indexOf(_lens);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd:
          !tabs
              ? null
              : (e) {
                final v = e.primaryVelocity ?? 0;
                if (v.abs() <= 250) return;
                final i = at + (v < 0 ? 1 : -1);
                if (i >= 0 && i < views.length) _show(views[i]);
              },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: AppMotion.easeOut,
        padding: EdgeInsets.fromLTRB(16, 14, 16, c.compact ? 16 : 14),
        decoration: BoxDecoration(
          color: k.bg,
          borderRadius: BorderRadius.circular(AppRadius.xxxl),
          boxShadow: k.shadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (tabs)
                  Expanded(child: _tabs(views))
                else
                  Expanded(
                    child: Text(
                      d.isThisMonth && views.first == 1
                          ? 'This week'
                          : d.isThisMonth && views.first == 2
                          ? 'Today'
                          : DateFormat('MMMM yyyy').format(d.month),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: k.text),
                    ),
                  ),
                const SizedBox(width: 8),
                _monthChip(),
              ],
            ),
            const SizedBox(height: 14),
            // The card keeps the height of its tallest view, so switching Month / Week /
            // Today never moves anything below it. The other views are laid out
            // invisibly only to take up their room.
            Stack(
              alignment: Alignment.topLeft,
              children: [
                for (final i in views)
                  if (i != _lens)
                    Visibility(
                      visible: false,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: ExcludeSemantics(child: _pane(i)),
                    ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: AppMotion.easeOut,
                  switchOutCurve: Curves.easeOut,
                  layoutBuilder:
                      (current, previous) =>
                          Stack(alignment: Alignment.topLeft, children: [...previous, if (current != null) current]),
                  transitionBuilder: (child, anim) {
                    final incoming = child.key == ValueKey(_lens);
                    final dx = (incoming ? 1 : -1) * _forward * 0.06;
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween(begin: Offset(dx, 0), end: Offset.zero).animate(anim),
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(key: ValueKey(_lens), child: _pane(_lens)),
                ),
              ],
            ),
            if (tabs && !c.compact) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final i in views)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 260),
                      curve: AppMotion.easeOut,
                      margin: const EdgeInsets.symmetric(horizontal: 2.5),
                      width: i == _lens ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == _lens ? k.muted : k.raised,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static const _names = ['Month', 'Week', 'Today'];
  static const _icons = [Icons.calendar_month_rounded, Icons.view_week_rounded, Icons.today_rounded];

  Widget _tabs(List<int> views) => SegmentTabs(
    labels: [for (final i in views) _names[i]],
    icons: [for (final i in views) _icons[i]],
    index: views.indexOf(_lens),
    onChanged: (i) => _show(views[i]),
    height: 52,
    track: c.white ? AppColors.dark : KitColors.plateDark,
  );

  Widget _monthChip() {
    final now = DateTime.now();
    final label = d.month.year == now.year ? DateFormat('MMM').format(d.month) : DateFormat('MMM yy').format(d.month);
    return Semantics(
      button: true,
      label: 'Month: ${DateFormat('MMMM yyyy').format(d.month)}. Change month',
      excludeSemantics: true,
      child: SpringPress(
        haptic: HapticKind.none,
        onTap: widget.onPickMonth,
        child: Container(
          height: 52,
          padding: const EdgeInsets.only(left: 11, right: 7),
          decoration: BoxDecoration(
            color: c.white ? AppColors.dark : KitColors.plateDark,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
              const Icon(Icons.expand_more_rounded, size: 17, color: AppColors.darkMuted),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Month ────────────────────────────────────────────────────────────────

  List<double> _daily(DateTime month, int days) => [
    for (var i = 1; i <= days; i++) d.byDate[DateTime(month.year, month.month, i)] ?? 0.0,
  ];

  /// "10 of 31 days gone", the bar of the income (each category's share of what was
  /// spent, the rest in lime) with the time-gone tick, and Spent % / Left %.
  Widget _shareBar(List<BarPart> parts, double used, double? time, {double height = 20, bool ends = true}) {
    final bar = parts.isEmpty ? [BarPart(1, k.raised)] : parts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (time != null)
          Align(
            alignment: Alignment((time * 2 - 1).clamp(-1.0, 1.0), 0),
            child: Text(
              '${d.day} of ${d.days} days gone',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: k.muted),
            ),
          ),
        c.white
            ? ShareBar.light(parts: bar, height: height, mark: time)
            : ShareBar(parts: bar, height: height, mark: time, track: AppColors.darkCardRaised),
        if (ends && d.income > 0)
          Row(
            children: [
              Text(
                'Spent ${(used * 100).round()}%',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: k.paper),
              ),
              const Spacer(),
              Text(
                d.left > 0 ? 'Left ${(100 - used * 100).round()}%' : 'Nothing left',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: k.money),
              ),
            ],
          ),
      ],
    );
  }

  Widget _month() {
    final name = DateFormat('MMMM').format(d.month);
    final hasIncome = d.income > 0;
    final time = d.isThisMonth ? d.day / d.days : null;
    final cats = d.categories;
    final parts = <BarPart>[
      for (var i = 0; i < cats.length; i++) BarPart(cats[i].spent, k.part(i)),
      if (hasIncome && d.left > 0) BarPart(d.left, AppColors.accent),
    ];
    final used = hasIncome ? d.spent / d.income : 0.0;
    final daysLeft = d.days - d.day + 1;
    if (hasIncome && d.isThisMonth && d.left >= 0) return _monthPlan(name, parts, used, time!, daysLeft);
    final String sentence;
    if (!hasIncome) {
      sentence = 'Add $name\'s income to see what\'s left and your daily share.';
    } else if (d.left < 0) {
      sentence = 'You\'ve spent ${_m(-d.left)} more than $name\'s income.';
    } else {
      sentence = 'You kept ${(d.left / d.income * 100).round()}% of $name\'s income.';
    }
    final vsLast = d.lastMonthSameDay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          !hasIncome
              ? 'Spent in $name'
              : d.left < 0
              ? 'Over $name\'s income'
              : 'Left from $name\'s income',
          style: _label,
        ),
        const SizedBox(height: 4),
        _bigNumber(hasIncome ? d.left.abs() : d.spent, hasIncome ? 'of ${_m(d.income)}' : null),
        const SizedBox(height: 14),
        _shareBar(parts, used, time, height: c.compact ? 12 : 20),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(children: _withMoney(sentence)),
          style: TextStyle(fontSize: 13, height: 1.45, fontWeight: FontWeight.w600, color: k.paper),
        ),
        if (!c.compact) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _tile('Spent', _m(d.spent))),
              const SizedBox(width: 6),
              Expanded(child: _tile(hasIncome ? 'Earned' : 'Per day', hasIncome ? _m(d.income) : _m(d.spent / d.day))),
              const SizedBox(width: 6),
              Expanded(
                child: _tile(
                  'Vs ${DateFormat('MMMM').format(DateTime(d.month.year, d.month.month - 1))}',
                  vsLast == null ? '—' : _m(d.spent - vsLast),
                  good: vsLast != null && d.spent < vsLast,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// Month, this month: the number the person picked leads; how the month is going
  /// (left, pace) sits in chips; then the picture and the tiles they picked.
  Widget _monthPlan(String name, List<BarPart> parts, double used, double time, int daysLeft) {
    final perDay = d.left / daysLeft;
    final pace = d.income * time - d.spent; // > 0: spent less than the days gone allow
    final avg = d.spent / math.max(1, d.day);
    final byEnd = d.income - avg * d.days;
    final prev = DateTime(d.month.year, d.month.month - 1);
    final vsLast = d.lastMonthSameDay;
    final freeToday = d.share - d.todaySpent;

    final Widget lead = switch (c.number) {
      'left' => _lead('Left from $name\'s income', d.left, small: 'of ${_m(d.income)}'),
      'today' =>
        freeToday >= 0
            ? _lead('Still free today', freeToday, small: 'of today\'s ${_m(d.share)}')
            : _lead('Over today\'s share', -freeToday, small: 'of ${_m(d.share)}', money: false),
      'spent' => _lead('Spent in $name', d.spent, small: 'of ${_m(d.income)} income', money: false),
      'kept' => _lead('Kept this month', d.keptSoFar, small: 'under your daily share'),
      _ => _lead(
        'You can spend',
        perDay,
        suffix: ' a day',
        small: daysLeft == 1 ? 'today, the last day' : 'for the next $daysLeft days',
      ),
    };

    final chips = <Widget>[
      if (c.leftChip && c.number != 'left') _chip('${_m(d.left)} left of ${_m(d.income)}'),
      if (c.paceChip)
        _chip(
          pace >= 0 ? '${_m(pace)} under pace' : '${_m(-pace)} over pace',
          icon: pace >= 0 ? Icons.trending_down_rounded : Icons.trending_up_rounded,
          lime: pace >= 0,
        ),
    ];

    Widget? tile(String id) => switch (id) {
      'spent' => _tile('Spent', _m(d.spent)),
      'kept' => _tile('Kept so far', _m(d.keptSoFar), good: d.keptSoFar > 0),
      'byend' => _tile('By ${d.days} ${DateFormat('MMM').format(d.month)}', _m(byEnd), good: byEnd > 0),
      'left' => _tile('Left', _m(d.left), good: d.left > 0),
      'avg' => _tile('Daily average', _m(avg)),
      'vs' => _tile(
        'Vs ${DateFormat('MMMM').format(prev)}',
        vsLast == null ? '—' : '${_m((vsLast - d.spent).abs())} ${d.spent <= vsLast ? 'less' : 'more'}',
        good: vsLast != null && d.spent < vsLast,
      ),
      'income' => _tile('Income', _m(d.income)),
      _ => null,
    };
    final tiles = [for (final id in c.tiles) tile(id)].whereType<Widget>().toList();

    Widget? picture;
    if (c.compact) {
      picture = _shareBar(parts, used, time, height: 12, ends: false);
    } else {
      switch (c.picture) {
        case 'share':
          picture = _shareBar(parts, used, time);
        case 'line':
          final prevDays = DateUtils.getDaysInMonth(prev.year, prev.month);
          final last = _daily(prev, prevDays);
          final hasLast = last.any((v) => v > 0);
          picture = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 96,
                width: double.infinity,
                child: CustomPaint(
                  painter: PaceLinePainter(
                    daily: _daily(d.month, d.days),
                    day: d.day,
                    income: d.income,
                    last: hasLast ? last : null,
                    even: true,
                    accent: c.white ? AppColors.dark : AppColors.accent,
                    faint: k.faint,
                    lastColor: c.white ? KitColors.light(3) : null,
                    hole: k.bg,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '$name so far · dashed: an even pace${hasLast ? ' · grey: ${DateFormat('MMMM').format(prev)}' : ''}',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: k.muted),
              ),
            ],
          );
        case 'bars':
          picture = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 72,
                width: double.infinity,
                child: CustomPaint(
                  painter: DayBarsPainter(
                    daily: _daily(d.month, d.days),
                    day: d.day,
                    share: d.share,
                    last: null,
                    even: true,
                    accent: AppColors.accent,
                    over: k.over,
                    ahead: k.raised,
                    faint: k.faint,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Each day · dashed: your ${_m(d.share)} a day',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: k.muted),
              ),
            ],
          );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        lead,
        if (chips.isNotEmpty) ...[const SizedBox(height: 10), Wrap(spacing: 6, runSpacing: 6, children: chips)],
        if (picture != null) ...[const SizedBox(height: 12), picture],
        if (!c.compact && tiles.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(child: tiles[i]),
              ],
            ],
          ),
        ],
      ],
    );
  }

  /// The label, then the big number (with an optional " a day") and a few words after it.
  Widget _lead(String label, double v, {String? suffix, String? small, bool money = true}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: _label),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: v),
              duration: const Duration(milliseconds: 700),
              curve: AppMotion.easeOut,
              builder:
                  (context, x, _) => Text(
                    _m(x),
                    style: TextStyle(
                      fontSize: 38,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.5,
                      height: 1,
                      color: money ? k.money : k.text,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
            ),
            if (suffix != null)
              Text(
                suffix,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.8, color: k.text),
              ),
            if (small != null) ...[const SizedBox(width: 6), Text(small, style: _label)],
          ],
        ),
      ),
    ],
  );

  /// A small rounded chip on the card; [lime] for good news.
  Widget _chip(String text, {IconData? icon, bool lime = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: lime ? AppColors.accent : k.raised, borderRadius: BorderRadius.circular(99)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 14, color: lime ? AppColors.dark : k.money), const SizedBox(width: 4)],
        Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: lime ? AppColors.dark : k.paper,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );

  Widget _bigNumber(double v, String? small) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: v),
            duration: const Duration(milliseconds: 700),
            curve: AppMotion.easeOut,
            builder:
                (context, x, _) => Text(
                  _m(x),
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.6,
                    height: 1,
                    color: k.text,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
          ),
          if (small != null) ...[
            const SizedBox(width: 6),
            Text(small, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: k.muted)),
          ],
        ],
      ),
    );
  }

  Widget _tile(String label, String value, {bool good = false}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: k.plate, borderRadius: BorderRadius.circular(15)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: k.muted),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: good ? k.money : k.text,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Week ─────────────────────────────────────────────────────────────────

  /// Room on the left of the week chart for the daily share's amount.
  static const _gutter = 66.0;

  Widget _week() {
    final today = DateUtils.dateOnly(DateTime.now());
    final end = today.subtract(Duration(days: 7 * _weeksBack));
    final dates = List.generate(7, (i) => end.subtract(Duration(days: 6 - i)));
    final vals = [for (final x in dates) d.byDate[x] ?? 0.0];
    final share = d.share;
    final total = vals.fold<double>(0, (a, b) => a + b);
    // The seven days before these, to compare.
    var prevWeek = 0.0;
    for (var k = 1; k <= 7; k++) {
      prevWeek += d.byDate[dates.first.subtract(Duration(days: k))] ?? 0;
    }
    final sel = _weekDay;
    final range = '${DateFormat('d MMM').format(dates.first)} – ${DateFormat('d MMM').format(dates.last)}';
    final String label;
    final double big;
    final String? small;
    if (sel == null) {
      label = _weeksBack == 0 ? 'This week · $range' : range;
      big = total;
      small = share > 0 ? 'of ${_m(share * 7)} share' : 'spent';
    } else {
      final x = vals[sel];
      label = dates[sel] == today ? 'Today' : DateFormat('EEEE, d MMM').format(dates[sel]);
      big = x;
      small =
          share <= 0
              ? 'spent'
              : x > share
              ? '${_m(x - share)} over ${_m(share)}'
              : '${_m(share - x)} under ${_m(share)}';
    }
    final under = vals.where((x) => x <= share).length;
    void pick(int i) {
      AppHaptics.tap();
      setState(() => _weekDay = _weekDay == i ? null : i);
    }

    final vsChip =
        c.weekVs && share > 0 && prevWeek > 0
            ? _chip(
              total <= prevWeek
                  ? '${_m(prevWeek - total)} less than the week before'
                  : '${_m(total - prevWeek)} more than the week before',
              icon: Icons.compare_arrows_rounded,
              lime: total <= prevWeek,
            )
            : null;
    final weekBar =
        share > 0 && (c.weekBar || c.compact)
            // The 7 days shown always end on or before today, so all of them have gone.
            ? ProgressBar(
              value: total / (share * 7),
              height: 8,
              color: c.white ? null : KitColors.paper,
              track: k.raised,
              mark: 1,
            )
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: _label)),
            _round(
              Icons.chevron_left_rounded,
              _weeksBack < 7,
              () => setState(() {
                _weeksBack++;
                _weekDay = null;
              }),
            ),
            const SizedBox(width: 6),
            _round(
              Icons.chevron_right_rounded,
              _weeksBack > 0,
              () => setState(() {
                _weeksBack--;
                _weekDay = null;
              }),
            ),
          ],
        ),
        const SizedBox(height: 4),
        _bigNumber(big, small),
        if (c.compact) ...[
          if (vsChip != null) ...[const SizedBox(height: 10), vsChip],
          if (weekBar != null) ...[const SizedBox(height: 12), weekBar],
        ] else ...[
          const SizedBox(height: 14),
          if (c.weekStyle == 'dots')
            _weekDots(dates, vals, sel, today, pick)
          else
            _weekBars(dates, vals, sel, today, pick),
          if (weekBar != null) ...[const SizedBox(height: 10), weekBar],
          const SizedBox(height: 10),
          if (share > 0)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (c.weekStyle != 'dots')
                      for (final x in vals)
                        Container(
                          width: 9,
                          height: 9,
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: x <= share ? AppColors.accent : k.raised,
                            shape: BoxShape.circle,
                          ),
                        ),
                    const SizedBox(width: 2),
                    Text(
                      c.weekShare ? '$under of 7 days under ${_m(share)}' : '$under of 7 days under',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: k.muted),
                    ),
                  ],
                ),
                if (vsChip != null) vsChip,
              ],
            )
          else
            Text(
              'Add this month\'s income to see a daily share.',
              style: TextStyle(fontSize: 13, height: 1.45, fontWeight: FontWeight.w600, color: k.paper),
            ),
        ],
      ],
    );
  }

  /// The week as bars against the daily share (a dashed line with its amount).
  Widget _weekBars(List<DateTime> dates, List<double> vals, int? sel, DateTime today, ValueChanged<int> pick) {
    final share = d.share;
    final line = c.weekShare && share > 0;
    final maxV = math.max(vals.fold<double>(0, math.max), share) * 1.12;
    const chartH = 104.0;
    return SizedBox(
      height: chartH + 18,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The daily share: a dashed line over the bars, its amount in a gutter on
          // the left so it never sits on a bar.
          if (line)
            Positioned(
              left: 0,
              right: 0,
              bottom: 18 + chartH * share / maxV - 8,
              height: 16,
              child: Row(
                children: [
                  SizedBox(
                    width: _gutter - 6,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: c.white ? AppColors.dark : KitColors.paper,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${_m(share)}/day',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: c.white ? Colors.white : AppColors.dark,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: _Dashes(color: k.faint)),
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.only(left: line ? _gutter : 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: sel == i,
                      label: '${DateFormat('EEEE d MMM').format(dates[i])}: ${_m(vals[i])}',
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => pick(i),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 450),
                              curve: AppMotion.easeOut,
                              width: 26,
                              height: maxV <= 0 ? 6 : math.max(6, chartH * vals[i] / maxV),
                              // The tapped day fills with the accent; the rest step back.
                              decoration: BoxDecoration(
                                color:
                                    sel == i
                                        ? AppColors.accent
                                        : sel != null
                                        ? k.raised
                                        : share > 0 && vals[i] > share
                                        ? AppColors.accent
                                        : k.raised,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              DateFormat('E').format(dates[i])[0],
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: sel == i || dates[i] == today ? k.text : k.faint,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The week as seven dots: lime with a tick for a day under the share, grey for one
  /// over (never a warning colour); today has a ring.
  Widget _weekDots(List<DateTime> dates, List<double> vals, int? sel, DateTime today, ValueChanged<int> pick) {
    final share = d.share;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < 7; i++)
          Semantics(
            button: true,
            selected: sel == i,
            label: '${DateFormat('EEEE d MMM').format(dates[i])}: ${_m(vals[i])}',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => pick(i),
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: AppMotion.easeOut,
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: share > 0 && vals[i] <= share ? AppColors.accent : k.raised,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: sel == i || (sel == null && dates[i] == today) ? k.text : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child:
                        share > 0 && vals[i] <= share
                            ? const Icon(Icons.check_rounded, size: 18, color: AppColors.dark)
                            : null,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    DateFormat('E').format(dates[i])[0],
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: sel == i || dates[i] == today ? k.text : k.faint,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _round(IconData icon, bool on, VoidCallback tap) => Semantics(
    button: true,
    enabled: on,
    label: icon == Icons.chevron_left_rounded ? 'Earlier week' : 'Later week',
    excludeSemantics: true,
    child: SpringPress(
      haptic: HapticKind.tap,
      onTap: on ? tap : null,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: on ? 1 : 0.35,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(color: k.plate, shape: BoxShape.circle),
          child: Icon(icon, size: 18, color: k.muted),
        ),
      ),
    ),
  );

  // ─── Today ────────────────────────────────────────────────────────────────

  /// How much of today has gone (0-1): the tick on today's bar.
  static double _dayGone() {
    final now = DateTime.now();
    return (now.hour * 60 + now.minute) / (24 * 60);
  }

  Widget _today() {
    final share = d.share;
    final spent = d.todaySpent;
    final showBar = c.todayBar || c.compact;
    final showLine = c.todayLine && !c.compact && d.today.isNotEmpty;
    final showDone = c.todayDone && spent <= share && d.isThisMonth && !d.doneToday && widget.onDoneToday != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Today · ${DateFormat('d MMM').format(DateTime.now())}', style: _label),
        const SizedBox(height: 4),
        _bigNumber(spent, share > 0 ? 'of ${_m(share)} today\'s share' : 'spent today'),
        if (share > 0) ...[
          if (showBar) ...[
            const SizedBox(height: 14),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: spent / share),
              duration: const Duration(milliseconds: 700),
              curve: AppMotion.easeOut,
              builder:
                  (context, f, _) => ProgressBar(
                    value: f,
                    height: 14,
                    color: c.white ? null : AppColors.accent,
                    track: k.raised,
                    mark: _dayGone(),
                  ),
            ),
          ],
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: spent <= share ? _m(share - spent) : _m(spent - share),
                  style: TextStyle(color: k.money, fontWeight: FontWeight.w800),
                ),
                TextSpan(text: spent <= share ? ' still free today. ' : ' over today\'s share. '),
                if (spent > share || !d.isThisMonth)
                  TextSpan(text: 'Share = income ÷ days (${_m(d.income)} ÷ ${d.days}).')
                else if (d.doneToday)
                  TextSpan(
                    text:
                        d.days - d.day > 0
                            ? 'Done for today: spread over the ${d.days - d.day} days left, that\'s ${_m((share - spent) / (d.days - d.day))} more a day.'
                            : 'Done for today, and for the month.',
                  )
                else
                  const TextSpan(text: 'Stop here and you keep it.'),
              ],
            ),
            style: TextStyle(fontSize: 13, height: 1.45, fontWeight: FontWeight.w600, color: k.paper),
          ),
          if (showDone) ...[
            const SizedBox(height: 10),
            SpringPress(
              haptic: HapticKind.none,
              onTap: widget.onDoneToday,
              child: Container(
                height: 40,
                padding: const EdgeInsets.only(left: 14, right: 6),
                decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Done for today',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.dark),
                      ),
                    ),
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: AppColors.card.withValues(alpha: .45),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(Icons.savings_rounded, size: 16, color: AppColors.dark),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ] else ...[
          const SizedBox(height: 8),
          Text(
            'Add this month\'s income to see today\'s share.',
            style: TextStyle(fontSize: 13, height: 1.45, fontWeight: FontWeight.w600, color: k.paper),
          ),
        ],
        if (showLine) ...[
          const SizedBox(height: 12),
          _DayLine(
            entries: d.today,
            picked: _todayPick,
            ink: k,
            onPick: (i) => setState(() => _todayPick = _todayPick == i ? null : i),
          ),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              children:
                  _todayPick != null && _todayPick! < d.today.length
                      ? [
                        TextSpan(
                          text:
                              '${d.today[_todayPick!].label} at ${DateFormat('h:mm a').format(d.today[_todayPick!].at ?? DateTime.now())}, ',
                        ),
                        TextSpan(
                          text: '−${_m(d.today[_todayPick!].amount)}',
                          style: TextStyle(color: k.money, fontWeight: FontWeight.w800),
                        ),
                        const TextSpan(text: '.'),
                      ]
                      : [
                        TextSpan(
                          text: '${d.today.length} ${d.today.length == 1 ? 'buy' : 'buys'} today. Tap a dot to see it.',
                        ),
                      ],
            ),
            style: TextStyle(fontSize: 12.5, height: 1.4, fontWeight: FontWeight.w600, color: k.paper),
          ),
        ],
      ],
    );
  }
}

/// Today as a line from midnight to midnight: each buy is a dot at its time (bigger for
/// more money), what's gone of the day is lighter, and a mark shows now. Tap a dot.
class _DayLine extends StatelessWidget {
  final List<LensEntry> entries;
  final int? picked;
  final ValueChanged<int> onPick;
  final LensInk ink;
  const _DayLine({required this.entries, required this.picked, required this.onPick, required this.ink});

  static double _hour(DateTime t) => t.hour + t.minute / 60;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final maxAmt = entries.fold<double>(1, (a, e) => math.max(a, e.amount));
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        double x(double h) => (h / 24 * w).clamp(0.0, w);
        return SizedBox(
          height: 58,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(left: 0, right: 0, top: 28, height: 2, child: Container(color: ink.raised)),
              Positioned(left: 0, top: 28, height: 2, width: x(_hour(now)), child: Container(color: ink.faint)),
              for (var i = 0; i < entries.length; i++)
                if (entries[i].at != null)
                  Builder(
                    builder: (context) {
                      final size = 12 + 14 * math.sqrt(entries[i].amount / maxAmt);
                      final on = picked == i;
                      return Positioned(
                        left: x(_hour(entries[i].at!)) - 16,
                        top: 29 - 16,
                        width: 32,
                        height: 32,
                        child: Semantics(
                          button: true,
                          label: '${entries[i].label}, ${entries[i].amount.round()}',
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              AppHaptics.tap();
                              onPick(i);
                            },
                            child: Center(
                              child: AnimatedScale(
                                scale: on ? 1.25 : 1,
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOutBack,
                                child: Container(
                                  width: size,
                                  height: size,
                                  decoration: BoxDecoration(
                                    color: AppColors.accent,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: ink.bg, width: 3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              Positioned(
                left: x(_hour(now)) - 1.5,
                top: 16,
                width: 3,
                height: 26,
                child: Container(decoration: BoxDecoration(color: ink.text, borderRadius: BorderRadius.circular(2))),
              ),
              Positioned(
                left: (x(_hour(now)) - 20).clamp(0.0, w - 40),
                top: 0,
                width: 40,
                child: Text(
                  'Now',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: ink.text),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final h in const ['12am', '6am', '12pm', '6pm', '12am'])
                      Text(h, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: ink.faint)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Dashes extends StatelessWidget {
  final Color color;
  const _Dashes({required this.color});

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(double.infinity, 2), painter: _DashPainter(color));
}

class _DashPainter extends CustomPainter {
  final Color color;
  _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p =
        Paint()
          ..color = color
          ..strokeWidth = 1.5;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 1), Offset(math.min(x + 3.5, size.width), 1), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}
