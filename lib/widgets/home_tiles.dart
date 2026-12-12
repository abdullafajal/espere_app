/// Home's board: number tiles (small or wide, like phone widgets) and cards laid out two to a
/// row, small tiles filling the gaps; and the frame a tile or card wears while editing.
library;

import 'package:flutter/material.dart';

import '../services/home_layout.dart';
import '../services/home_stats.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'home_charts.dart';
import 'ui_kit.dart';

/// One number tile: icon and name, the number, a line saying what it is, and on the wide
/// size a little bar chart.
class HomeTileCard extends StatelessWidget {
  final HomeTileSpec spec;
  final TileValue value;
  final bool wide;
  const HomeTileCard({super.key, required this.spec, required this.value, this.wide = false});

  @override
  Widget build(BuildContext context) {
    final lime = spec.lime && value.value != '—';
    final sub = lime ? AppColors.dark : AppColors.muted;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: lime ? Colors.white.withValues(alpha: 0.55) : KitColors.plate,
                shape: BoxShape.circle,
              ),
              child: Icon(spec.icon, size: 15, color: AppColors.dark),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                spec.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sub, height: 1.2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: value.value),
                if (value.unit.isNotEmpty)
                  TextSpan(
                    text: value.unit,
                    style: TextStyle(fontSize: 13, letterSpacing: -0.2, fontWeight: FontWeight.w700, color: sub),
                  ),
              ],
            ),
            maxLines: 1,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
              height: 1.15,
              color: value.value == '—' ? AppColors.mutedLight : AppColors.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value.words,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, height: 1.35, color: sub),
        ),
      ],
    );
    return Semantics(
      container: true,
      label: '${spec.name}: ${value.value}${value.unit}. ${value.words}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        decoration: BoxDecoration(
          color: lime ? AppColors.accent : AppColors.card,
          borderRadius: BorderRadius.circular(22),
          boxShadow: AppShadows.soft,
        ),
        child:
            wide
                ? Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: text),
                    if (value.series.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 128,
                        height: 58,
                        child: CustomPaint(painter: TileSparkPainter(value: value, onLime: lime)),
                      ),
                    ],
                  ],
                )
                : text,
      ),
    );
  }
}

/// A tile's little chart: round-topped bars, one drawn strong, and a dashed average line.
class TileSparkPainter extends CustomPainter {
  final TileValue value;
  final bool onLime;
  TileSparkPainter({required this.value, this.onLime = false});

  @override
  void paint(Canvas canvas, Size size) {
    final s = value.series;
    if (s.isEmpty) return;
    var top = value.avg ?? 0;
    for (final v in s) {
      if (v > top) top = v;
    }
    if (top <= 0) top = 1;
    top *= 1.08;
    const gap = 3.0;
    final n = s.length;
    final w = ((size.width - gap * (n - 1)) / n).clamp(2.0, 16.0);
    final used = w * n + gap * (n - 1);
    var x = size.width - used;
    final base = onLime ? AppColors.dark.withValues(alpha: 0.18) : KitColors.track;
    final strong = onLime || value.ink ? AppColors.dark : AppColors.accent;
    for (var i = 0; i < n; i++) {
      final h = (s[i] / top * size.height).clamp(3.0, size.height);
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, w, h), Radius.circular(w < 8 ? w / 2 : 4));
      canvas.drawRRect(r, Paint()..color = i == value.hi ? strong : base);
      x += w + gap;
    }
    final avg = value.avg;
    if (avg != null && avg > 0) {
      final y = size.height - avg / top * size.height;
      dashedLine(
        canvas,
        Offset(size.width - used, y),
        Offset(size.width, y),
        Paint()
          ..color = onLime ? AppColors.dark : AppColors.mutedLight
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(TileSparkPainter o) => o.value != value || o.onLime != onLime;
}

/// The board: small tiles two to a row (a later small tile fills a gap left before a wide
/// one), wide tiles and cards across the whole row.
class HomeBoard extends StatelessWidget {
  final List<HomeItem> items;
  final Widget Function(HomeItem item, int index) builder;
  final double gap;
  const HomeBoard({super.key, required this.items, required this.builder, this.gap = 10});

  @override
  Widget build(BuildContext context) {
    final list = HomeBoardRows.of(items);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in list)
          Padding(
            padding: EdgeInsets.only(top: gap),
            child:
                r.length == 2 || (items[r.first].isTile && !items[r.first].big)
                    ? IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: builder(items[r.first], r.first)),
                          SizedBox(width: gap),
                          Expanded(child: r.length == 2 ? builder(items[r[1]], r[1]) : const SizedBox()),
                        ],
                      ),
                    )
                    : builder(items[r.first], r.first),
          ),
      ],
    );
  }
}

/// A tile or card while Home is being edited: a dashed outline, ink and a little "Editing"
/// tag once picked. What's inside can't be pressed; a tap picks it.
class HomeSelectFrame extends StatelessWidget {
  final Widget child;
  final bool selected;
  final VoidCallback onTap;
  final String label;
  const HomeSelectFrame({
    super.key,
    required this.child,
    required this.selected,
    required this.onTap,
    required this.label,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: 'Edit $label',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        AppHaptics.tap();
        onTap();
      },
      child: AnimatedScale(
        scale: selected ? 0.98 : 1,
        duration: const Duration(milliseconds: 220),
        curve: AppMotion.easeOut,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.passthrough,
            children: [
              IgnorePointer(child: ExcludeSemantics(child: child)),
              Positioned(
                left: -4,
                top: -4,
                right: -4,
                bottom: -4,
                child: IgnorePointer(child: CustomPaint(painter: _FramePainter(selected))),
              ),
              Positioned(
                top: -12,
                right: 12,
                child: AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  curve: AppMotion.easeOut,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(99)),
                    child: Text(
                      'Editing',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.accent),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _FramePainter extends CustomPainter {
  final bool selected;
  _FramePainter(this.selected);

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius((Offset.zero & size).deflate(1.25), const Radius.circular(26));
    final p =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = selected ? 2.5 : 2
          ..color = selected ? AppColors.dark : KitColors.light(3);
    if (selected) {
      canvas.drawRRect(r, p);
      return;
    }
    for (final m in (Path()..addRRect(r)).computeMetrics()) {
      for (var t = 0.0; t < m.length; t += 10) {
        canvas.drawPath(m.extractPath(t, t + 5), p);
      }
    }
  }

  @override
  bool shouldRepaint(_FramePainter o) => o.selected != selected;
}
