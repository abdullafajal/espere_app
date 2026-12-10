/// Charts drawn on Home cards: the month's running total against an even pace, and the
/// month's days as bars against the daily share. Charts, not progress bars.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'ui_kit.dart';

/// A dashed line from [a] to [b].
void dashedLine(Canvas c, Offset a, Offset b, Paint p) {
  final len = (b - a).distance;
  if (len <= 0) return;
  final dir = (b - a) / len;
  for (var t = 0.0; t < len; t += 8) {
    c.drawLine(a + dir * t, a + dir * math.min(t + 4, len), p);
  }
}

/// The month as a running total: this month (accent), last month (grey) and an even pace
/// (dashed) up to the income. Colours default to the dark card.
class PaceLinePainter extends CustomPainter {
  final List<double> daily;
  final int day;
  final double income;
  final List<double>? last;
  final bool even;
  final Color accent;
  PaceLinePainter({
    required this.daily,
    required this.day,
    required this.income,
    required this.last,
    required this.even,
    required this.accent,
    this.faint = AppColors.darkFaint,
    this.lastColor,
    this.hole = AppColors.dark,
  });

  final Color faint;
  final Color? lastColor;
  final Color hole;

  List<double> _cum(List<double> a) {
    var s = 0.0;
    return [for (final v in a) s += v];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = daily.length;
    final mine = _cum(daily.take(day).toList());
    final prev = last == null ? null : _cum(last!);
    final top =
        [income, if (mine.isNotEmpty) mine.last, if (prev != null && prev.isNotEmpty) prev.last].reduce(math.max) *
        1.04;
    if (top <= 0) return;
    double x(double frac) => frac * size.width;
    double y(double v) => size.height - v / top * size.height;
    if (even) {
      dashedLine(
        canvas,
        Offset(0, size.height),
        Offset(size.width, y(income)),
        Paint()
          ..color = faint
          ..strokeWidth = 1.5,
      );
    }
    Path path(List<double> v, int count) {
      final p = Path();
      for (var i = 0; i < v.length; i++) {
        final pt = Offset(x(count <= 1 ? 0 : i / (count - 1)), y(v[i]));
        i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
      }
      return p;
    }

    if (prev != null && prev.length > 1) {
      canvas.drawPath(
        path(prev, prev.length),
        Paint()
          ..color = lastColor ?? KitColors.dark(3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    if (mine.isNotEmpty) {
      final p =
          mine.length == 1
              ? (Path()
                ..moveTo(0, y(mine.first))
                ..lineTo(x(1 / math.max(1, n - 1)), y(mine.first)))
              : path(mine, n);
      canvas.drawPath(
        p,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      final end = Offset(x(n <= 1 ? 0 : (mine.length - 1) / (n - 1)), y(mine.last));
      canvas.drawCircle(end, 5, Paint()..color = accent);
      canvas.drawCircle(end, 2, Paint()..color = hole);
    }
  }

  @override
  bool shouldRepaint(PaceLinePainter o) =>
      o.daily != daily || o.day != day || o.income != income || o.last != last || o.even != even || o.accent != accent;
}

/// Each day of the month as a bar against the daily share (dashed); days to come are
/// flat (or last month's, when given). Colours default to the dark card.
class DayBarsPainter extends CustomPainter {
  final List<double> daily;
  final int day;
  final double share;
  final List<double>? last;
  final bool even;
  final Color accent;
  DayBarsPainter({
    required this.daily,
    required this.day,
    required this.share,
    required this.last,
    required this.even,
    required this.accent,
    this.over = Colors.white,
    this.ahead = AppColors.darkCardRaised,
    this.faint = AppColors.darkFaint,
  });

  final Color over;
  final Color ahead;
  final Color faint;

  @override
  void paint(Canvas canvas, Size size) {
    final n = daily.length;
    if (n == 0) return;
    final future = [for (var i = day; i < n; i++) last != null && i < last!.length ? last![i] : 0.0];
    final top = [share * 1.6, ...daily.take(day), ...future].reduce(math.max);
    if (top <= 0) return;
    const gap = 2.0;
    final w = (size.width - gap * (n - 1)) / n;
    for (var i = 0; i < n; i++) {
      final past = i < day;
      final v = past ? daily[i] : future[i - day];
      final h = math.max(3.0, v / top * size.height);
      final color = past ? (v > share ? over : accent) : ahead;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * (w + gap), size.height - h, w, h),
        Radius.circular(math.min(4, w / 2)),
      );
      canvas.drawRRect(r, Paint()..color = color);
    }
    if (even && share > 0) {
      final yy = size.height - share / top * size.height;
      dashedLine(
        canvas,
        Offset(0, yy),
        Offset(size.width, yy),
        Paint()
          ..color = faint
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(DayBarsPainter o) =>
      o.daily != daily || o.day != day || o.share != share || o.last != last || o.even != even || o.accent != accent;
}
