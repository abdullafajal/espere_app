/// The app's progress bar: one smooth bar with round ends, filled to the exact share.
/// Used for every budget, limit and share, so progress reads the same everywhere.
/// (Bars with several parts, like spending by category, use ShareBar in ui_kit.dart,
/// which draws the same way.)
library;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class ProgressBar extends StatelessWidget {
  /// How much is used: 0-1 (more than 1 fills the bar).
  final double value;
  final Color? color;
  final Color? track;
  final double height;

  const ProgressBar({super.key, required this.value, this.color, this.track, this.height = 7});

  @override
  Widget build(BuildContext context) {
    // Lime while within the limit, ink once over it.
    final fill = color ?? (value > 1 ? AppColors.dark : AppColors.accent);
    return ClipRRect(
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
  }
}
