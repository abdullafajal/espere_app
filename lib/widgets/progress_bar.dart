/// The app's progress bar: one smooth bar with round ends, filled to the exact share.
/// Used for every budget, limit and share, so progress reads the same everywhere.
/// (Bars with several parts, like spending by category, use ShareBar in ui_kit.dart,
/// which draws the same way.)
///
/// [mark] is the time-gone tick (how much of the month, week or day has passed), the
/// same grey line every bar in the app carries; on the last day it sits at the end.
library;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class ProgressBar extends StatelessWidget {
  /// How much is used: 0-1 (more than 1 fills the bar).
  final double value;
  final Color? color;
  final Color? track;
  final double height;

  /// How much of the period has gone (0-1), drawn as a grey tick; null for none.
  final double? mark;

  const ProgressBar({super.key, required this.value, this.color, this.track, this.height = 7, this.mark});

  /// Share of [month] that has gone: today's day ÷ days in the month for this month,
  /// null for any other month (a past or future month has no tick).
  static double? monthGone(DateTime month) {
    final now = DateTime.now();
    if (now.year != month.year || now.month != month.month) return null;
    return now.day / DateUtils.getDaysInMonth(now.year, now.month);
  }

  @override
  Widget build(BuildContext context) {
    // Lime while within the limit, ink once over it.
    final fill = color ?? (value > 1 ? AppColors.dark : AppColors.accent);
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: Container(
        height: height,
        color: track ?? AppColors.surface,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: value.clamp(0.0, 1.0),
          heightFactor: 1,
          child: Container(decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(height))),
        ),
      ),
    );
    if (mark == null) return bar;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final x = (mark!.clamp(0.0, 1.0) * w).clamp(1.5, w - 1.5);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            bar,
            Positioned(
              left: x - 1.5,
              top: -4,
              bottom: -4,
              width: 3,
              child: Container(
                decoration: BoxDecoration(color: AppColors.mutedLight, borderRadius: BorderRadius.circular(2)),
              ),
            ),
          ],
        );
      },
    );
  }
}
