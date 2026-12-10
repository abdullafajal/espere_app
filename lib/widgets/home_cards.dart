/// Home cards a person can add: Month pace, This week and Month calendar. Each one takes
/// the same data as the top card ([HomeLensData]) and a [HomeCardConfig] that says its
/// style and which pieces of data it shows.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/home_layout.dart';
import '../theme/app_theme.dart';
import 'home_charts.dart';
import 'home_lens.dart';
import 'progress_bar.dart';
import 'ui_kit.dart';

String _m(double v, String symbol) {
  final f = NumberFormat.decimalPatternDigits(locale: 'en_IN', decimalDigits: 0);
  return '$symbol${f.format(v.abs().round())}';
}

const _tab = [FontFeature.tabularFigures()];

double _on(Map<DateTime, double> byDate, DateTime d) => byDate[DateTime(d.year, d.month, d.day)] ?? 0;

/// A small rounded label: accent for good news, grey (or raised ink on dark) otherwise.
class HomeChip extends StatelessWidget {
  final String text;
  final IconData? icon;
  final bool lime;
  final bool onDark;
  const HomeChip(this.text, {super.key, this.icon, this.lime = false, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final bg = lime ? AppColors.accent : (onDark ? AppColors.darkCardRaised : AppColors.surface);
    final fg = lime ? AppColors.dark : (onDark ? KitColors.paper : AppColors.text);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: lime ? AppColors.dark : (onDark ? AppColors.accent : AppColors.dark)),
            const SizedBox(width: 4),
          ],
          Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg, fontFeatures: _tab)),
        ],
      ),
    );
  }
}

/// The white (or ink) card body every Home card sits in.
class HomeCardBody extends StatelessWidget {
  final Widget child;
  final bool dark;
  final EdgeInsets padding;
  const HomeCardBody({super.key, required this.child, this.dark = false, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: dark ? AppColors.dark : AppColors.card,
      borderRadius: BorderRadius.circular(AppRadius.xxl),
      boxShadow: dark ? null : AppShadows.soft,
    ),
    child: child,
  );
}

Widget _noIncome(String text, {bool dark = false}) => HomeCardBody(
  dark: dark,
  child: Text(text, style: TextStyle(fontSize: 13, height: 1.45, color: dark ? AppColors.darkMuted : AppColors.muted)),
);

Widget _legend(List<(Color, String)> items, {bool dark = false}) => Wrap(
  spacing: 12,
  runSpacing: 4,
  children: [
    for (final it in items)
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: it.$1,
              shape: BoxShape.circle,
              border: Border.all(color: dark ? Colors.transparent : AppColors.border),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            it.$2,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: dark ? AppColors.darkMuted : AppColors.muted,
            ),
          ),
        ],
      ),
  ],
);

/// "How the month is going": your spending against an even pace (and last month).
class PaceCard extends StatelessWidget {
  final HomeLensData data;
  final HomeCardConfig config;
  const PaceCard({super.key, required this.data, required this.config});

  @override
  Widget build(BuildContext context) {
    final d = data;
    final name = DateFormat('MMMM').format(d.month);
    final prev = DateTime(d.month.year, d.month.month - 1);
    final prevName = DateFormat('MMM').format(prev);
    final body =
        d.income <= 0 ? _noIncome('Add $name\'s income to see your pace.', dark: true) : _body(d, prev, prevName);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const SectionHeader('Month pace'), body]);
  }

  Widget _body(HomeLensData d, DateTime prev, String prevName) {
    final sym = d.symbol;
    final daily = [for (var i = 1; i <= d.days; i++) _on(d.byDate, DateTime(d.month.year, d.month.month, i))];
    final prevDays = DateUtils.getDaysInMonth(prev.year, prev.month);
    final prevDaily = [for (var i = 1; i <= prevDays; i++) _on(d.byDate, DateTime(prev.year, prev.month, i))];
    final hasLast = prevDaily.any((v) => v > 0);
    final pace = d.share * d.day - d.spent;
    final last = d.lastMonthSameDay;
    final chips = <Widget>[
      if (config.on('pace'))
        HomeChip(
          '${_m(pace, sym)} ${pace >= 0 ? 'under' : 'over'} pace',
          icon: pace >= 0 ? Icons.trending_down_rounded : Icons.trending_up_rounded,
          lime: pace >= 0,
          onDark: true,
        ),
      if (config.on('vs') && last != null && last > 0)
        HomeChip('${_m(last - d.spent, sym)} ${last >= d.spent ? 'less' : 'more'} than $prevName', onDark: true),
    ];
    final showLast = config.on('last') && hasLast;
    final even = config.on('even');
    final avg = d.day > 0 ? d.spent / d.day : 0.0;
    final endLeft = d.income - avg * d.days;
    final style = config.style;
    return HomeCardBody(
      dark: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (style == 'summary') ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  _m(d.spent, sym),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                    color: Colors.white,
                    fontFeatures: _tab,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'spent in ${d.day} ${d.day == 1 ? 'day' : 'days'}',
                  style: const TextStyle(fontSize: 12, color: AppColors.darkMuted),
                ),
              ],
            ),
            if (chips.isNotEmpty) ...[const SizedBox(height: 10), Wrap(spacing: 6, runSpacing: 6, children: chips)],
            if (even) ...[
              const SizedBox(height: 10),
              _line('Spending evenly you\'d be at ', _m(d.share * d.day, sym), ' by now.'),
            ],
            if (showLast && last != null) ...[
              const SizedBox(height: 6),
              _line('$prevName by this day: ', _m(last, sym), '.'),
            ],
          ] else ...[
            if (chips.isNotEmpty) ...[Wrap(spacing: 6, runSpacing: 6, children: chips), const SizedBox(height: 14)],
            SizedBox(
              height: style == 'bars' ? 84 : 120,
              width: double.infinity,
              child: CustomPaint(
                painter:
                    style == 'bars'
                        ? DayBarsPainter(
                          daily: daily,
                          day: d.day,
                          share: d.share,
                          last: showLast ? prevDaily : null,
                          even: even,
                          accent: AppColors.accent,
                        )
                        : PaceLinePainter(
                          daily: daily,
                          day: d.day,
                          income: d.income,
                          last: showLast ? prevDaily : null,
                          even: even,
                          accent: AppColors.accent,
                        ),
              ),
            ),
            const SizedBox(height: 10),
            _legend(
              style == 'bars'
                  ? [
                    (AppColors.accent, 'Under your share'),
                    (Colors.white, 'Over'),
                    if (showLast) (AppColors.darkCardRaised, '$prevName, days to come'),
                  ]
                  : [
                    (AppColors.accent, DateFormat('MMMM').format(d.month)),
                    if (even) (AppColors.darkFaint, 'Even pace'),
                    if (showLast) (KitColors.dark(3), DateFormat('MMMM').format(prev)),
                  ],
              dark: true,
            ),
          ],
          if (config.on('forecast') && d.isThisMonth) ...[
            const SizedBox(height: 10),
            endLeft >= 0
                ? _line('Keep this pace and you\'ll have ', _m(endLeft, sym), ' left on the ${d.days}${_th(d.days)}.')
                : _line('Keep this pace and you\'ll be ', _m(endLeft, sym), ' over by the ${d.days}${_th(d.days)}.'),
          ],
        ],
      ),
    );
  }

  static String _th(int n) => n == 31 ? 'st' : 'th';

  Widget _line(String a, String b, String c) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: a),
        TextSpan(text: b, style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.accent)),
        TextSpan(text: c),
      ],
    ),
    style: const TextStyle(fontSize: 12.5, height: 1.45, color: AppColors.darkMuted),
  );
}

/// The last seven days, each against the daily share.
class WeekCard extends StatelessWidget {
  final HomeLensData data;
  final HomeCardConfig config;
  const WeekCard({super.key, required this.data, required this.config});

  @override
  Widget build(BuildContext context) {
    final d = data;
    final now = DateUtils.dateOnly(DateTime.now());
    final end = d.isThisMonth ? now : DateTime(d.month.year, d.month.month, d.days);
    final dates = [for (var i = 6; i >= 0; i--) end.subtract(Duration(days: i))];
    final vals = [for (final x in dates) _on(d.byDate, x)];
    final sum = vals.fold<double>(0, (a, v) => a + v);
    final before = [
      for (var i = 13; i >= 7; i--) _on(d.byDate, end.subtract(Duration(days: i))),
    ].fold<double>(0, (a, v) => a + v);
    final share = d.share;
    final sym = d.symbol;
    final range =
        dates.first.month == dates.last.month
            ? '${dates.first.day} – ${DateFormat('d MMM').format(dates.last)}'
            : '${DateFormat('d MMM').format(dates.first)} – ${DateFormat('d MMM').format(dates.last)}';
    final Widget body;
    if (share <= 0) {
      body = _noIncome('Add ${DateFormat('MMMM').format(d.month)}\'s income to see your week against your share.');
    } else {
      final under = vals.where((v) => v <= share).length;
      body = HomeCardBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(range, style: AppText.rowSub)),
                if (config.on('vs') && before > 0)
                  HomeChip(
                    '${_m(before - sum, sym)} ${sum <= before ? 'less' : 'more'} than the week before',
                    lime: sum <= before,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  _m(sum, sym),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                    fontFeatures: _tab,
                  ),
                ),
                const SizedBox(width: 6),
                Text('of ${_m(share * 7, sym)} share', style: AppText.rowSub),
              ],
            ),
            const SizedBox(height: 12),
            if (config.style == 'bar') ...[
              ProgressBar(value: sum / (share * 7), mark: 1, height: 9),
              const SizedBox(height: 6),
              PlateLabels(
                sum <= share * 7
                    ? '${_m(share * 7 - sum, sym)} left of the week\'s share'
                    : '${_m(sum - share * 7, sym)} over',
                '7 of 7 days',
              ),
            ] else if (config.style == 'dots') ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < 7; i++)
                    Column(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: vals[i] <= share ? AppColors.accent : KitColors.track,
                            shape: BoxShape.circle,
                            border: i == 6 ? Border.all(color: AppColors.dark, width: 2) : null,
                          ),
                          child:
                              vals[i] <= share
                                  ? const Icon(Icons.check_rounded, size: 16, color: AppColors.dark)
                                  : null,
                        ),
                        const SizedBox(height: 4),
                        Text(DateFormat('EEEEE').format(dates[i]), style: _dayLabel(i == 6)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$under of 7',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.text),
                    ),
                    TextSpan(
                      text:
                          config.on('share') ? ' days under your ${_m(share, sym)} a day.' : ' days under your share.',
                    ),
                  ],
                ),
                style: AppText.rowSub,
              ),
            ] else
              _bars(vals, dates, share, config.on('share')),
          ],
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const SectionHeader('This week'), body]);
  }

  static TextStyle _dayLabel(bool today) =>
      TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: today ? AppColors.text : AppColors.mutedLight);

  Widget _bars(List<double> vals, List<DateTime> dates, double share, bool line) {
    const h = 58.0;
    final top = [share * 1.6, ...vals].reduce(math.max);
    return SizedBox(
      height: h + 20,
      child: Stack(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          height: math.max(4, vals[i] / top * h),
                          decoration: BoxDecoration(
                            color: vals[i] > share ? AppColors.dark : AppColors.accent,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(DateFormat('EEEEE').format(dates[i]), style: _dayLabel(i == 6)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (line)
            Positioned(
              left: 0,
              right: 0,
              bottom: 18 + share / top * h,
              child: CustomPaint(size: const Size(double.infinity, 1.5), painter: _HLine()),
            ),
        ],
      ),
    );
  }
}

class _HLine extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => dashedLine(
    canvas,
    Offset.zero,
    Offset(size.width, 0),
    Paint()
      ..color = KitColors.light(1)
      ..strokeWidth = 1.5,
  );

  @override
  bool shouldRepaint(_HLine o) => false;
}

/// Every day of the month: under or over the share, or shaded by how much was spent.
class CalendarCard extends StatelessWidget {
  final HomeLensData data;
  final HomeCardConfig config;
  const CalendarCard({super.key, required this.data, required this.config});

  @override
  Widget build(BuildContext context) {
    final d = data;
    final share = d.share;
    final byAmount = config.style == 'amount' || share <= 0;
    final vals = [for (var i = 1; i <= d.days; i++) _on(d.byDate, DateTime(d.month.year, d.month.month, i))];
    final past = vals.take(d.day).toList();
    final top = past.isEmpty ? 0.0 : past.reduce(math.max);
    final under = share > 0 ? past.where((v) => v <= share).length : 0;
    final first = (DateTime(d.month.year, d.month.month, 1).weekday + 6) % 7; // Monday first
    final cells = <Widget>[
      for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
        Center(
          child: Text(
            w,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.mutedLight),
          ),
        ),
      for (var i = 0; i < first; i++) const SizedBox.shrink(),
      for (var day = 1; day <= d.days; day++) _cell(day, vals[day - 1], d, byAmount, top),
    ];
    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      final row = cells.sublist(i, math.min(i + 7, cells.length));
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 5),
          child: Row(
            children: [
              for (var k = 0; k < 7; k++) ...[
                if (k > 0) const SizedBox(width: 5),
                Expanded(
                  child:
                      k < row.length
                          ? (i == 0 ? row[k] : AspectRatio(aspectRatio: 1, child: row[k]))
                          : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    final legend =
        byAmount
            ? (share > 0
                ? 'Darker means more spent. $under of ${d.day} days under your share.'
                : 'Darker means more spent. Add ${DateFormat('MMMM').format(d.month)}\'s income to see days under your share.')
            : 'Lime: under your share. Ink: over. $under of ${d.day} days under.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(DateFormat('MMMM').format(d.month)),
        HomeCardBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...rows,
              if (config.on('legend')) ...[
                const SizedBox(height: 10),
                Text(legend, style: AppText.rowSub.copyWith(height: 1.4)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _cell(int day, double v, HomeLensData d, bool byAmount, double top) {
    final done = day <= d.day;
    final today = d.isThisMonth && day == d.day;
    Color bg = KitColors.track;
    Color fg = AppColors.mutedLight;
    if (done) {
      if (byAmount) {
        final level = v <= 0 || top <= 0 ? -1 : math.min(3, (v / top * 4).floor());
        if (level >= 0) {
          bg = KitColors.light(3 - level);
          fg = level >= 2 ? Colors.white : AppColors.dark;
        }
      } else if (v <= d.share) {
        bg = AppColors.accent;
        fg = AppColors.dark;
      } else {
        bg = AppColors.dark;
        fg = AppColors.accent;
      }
    }
    return Container(
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: today ? Border.all(color: AppColors.dark, width: 2) : null,
      ),
      alignment: Alignment.center,
      child:
          config.on('dates')
              ? Text('$day', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: fg, fontFeatures: _tab))
              : null,
    );
  }
}
