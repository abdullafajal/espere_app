/// The shared pieces every screen is built from, so Home, Activity, Budgets, Split and
/// Reports look and behave the same:
///
/// - [SectionHeader]: a title with an optional count and a small "See all ›" pill.
/// - [Plate]: the soft panel a picture sits on inside a card (dark inside dark cards).
/// - [ShareBar]: one smooth round-ended bar split into parts (spent by category, left in
///   lime), with an optional month-gone mark.
/// - [MiniBar]: the thin budget bar under a row, with the same mark.
/// - [InsightCard]: topic, one big number, one line of why, a picture, one action.
/// - [CategoryUsageRow]: round icon, name, budget bar, amount and share; taps open the
///   category's biggest entries in place.
/// - [DayHeader]: "TODAY · −₹801", above a day's entries.
/// - [CardAction]: the full-width button at the bottom of a card.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'morph_text.dart';

/// Greys for categories, darkest first: on white cards, and on the dark hero card.
class KitColors {
  KitColors._();
  static const onLight = [
    Color(0xFF141414),
    Color(0xFF5B6058),
    Color(0xFF8E938A),
    Color(0xFFB9BDB5),
    Color(0xFFD5D7CF),
  ];
  static const onDark = [Color(0xFFF1F2EC), Color(0xFFB9BDB5), Color(0xFF8E938A), Color(0xFF6D7268), Color(0xFF4A4E45)];
  static const plate = Color(0xFFF2F3EE);
  static const plateDark = Color(0xFF1E201C);
  static const track = Color(0xFFE3E5DD);
  static const paper = Color(0xFFF1F2EC);
  static const divider = Color(0xFFF0F1EC);

  static Color light(int i) => onLight[i.clamp(0, onLight.length - 1)];
  static Color dark(int i) => onDark[i.clamp(0, onDark.length - 1)];
}

/// A section title, with an optional count badge and a small action pill.
class SectionHeader extends StatelessWidget {
  final String title;
  final int? count;
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsets padding;

  const SectionHeader(
    this.title, {
    super.key,
    this.count,
    this.action,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(4, 22, 4, 10),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
              color: AppColors.text,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(8)),
              child: Text(
                '$count',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.accent),
              ),
            ),
          ],
          const Spacer(),
          if (action != null)
            Semantics(
              button: true,
              label: action,
              excludeSemantics: true,
              child: SpringPress(
                haptic: HapticKind.tap,
                onTap: onAction,
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.only(left: 11, right: 6),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [BoxShadow(color: Color(0x0A141414), blurRadius: 8, offset: Offset(0, 2))],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        action!,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.text),
                      ),
                      const Icon(Icons.chevron_right_rounded, size: 16, color: AppColors.text),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The soft panel a picture sits on inside a card.
class Plate extends StatelessWidget {
  final Widget child;
  final bool dark;
  final EdgeInsets padding;

  const Plate({
    super.key,
    required this.child,
    this.dark = false,
    this.padding = const EdgeInsets.fromLTRB(12, 10, 12, 10),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: dark ? KitColors.plateDark : KitColors.plate,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }
}

/// A part of a [ShareBar].
class BarPart {
  final double value;
  final Color color;
  const BarPart(this.value, this.color);
}

/// Paints progress the app's way: one smooth bar with round ends (never blocks or a
/// hairline), filled to the exact share. [parts] are (from, to, colour) in 0–1 and sit side
/// by side with a hair-thin gap; [mark] is an optional tick (how much of the month has gone).
class BarPainter extends CustomPainter {
  final List<(double, double, Color)> parts;
  final Color track;
  final double reveal;
  final double? mark;
  final Color markColor;
  final Color markRing;
  final double gap;

  BarPainter({
    required this.parts,
    required this.track,
    this.reveal = 1,
    this.mark,
    this.markColor = Colors.white,
    this.markRing = AppColors.dark,
    this.gap = 2,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height, w = size.width;
    final whole = RRect.fromLTRBR(0, 0, w, h, Radius.circular(h / 2));
    canvas.drawRRect(whole, Paint()..color = track);
    canvas.save();
    canvas.clipRRect(whole);
    final upTo = reveal.clamp(0.0, 1.0);
    for (var i = 0; i < parts.length; i++) {
      final (a, b, c) = parts[i];
      final e = math.min(b, upTo);
      if (e <= a) continue;
      // A hair-thin gap after each part except the last one showing.
      final last = i == parts.length - 1 || parts[i + 1].$1 >= upTo;
      final right = e * w - (last ? 0 : gap);
      if (right <= a * w) continue;
      canvas.drawRRect(RRect.fromLTRBR(a * w, 0, right, h, Radius.circular(h / 2)), Paint()..color = c);
    }
    canvas.restore();
    if (mark != null) {
      final mx = (mark!.clamp(0.0, 1.0) * w).clamp(1.5, w - 1.5);
      final line = RRect.fromLTRBR(mx - 1.5, -5, mx + 1.5, h + 5, const Radius.circular(2));
      canvas.drawRRect(line.inflate(2.5), Paint()..color = markRing);
      canvas.drawRRect(line, Paint()..color = markColor);
    }
  }

  @override
  bool shouldRepaint(BarPainter old) =>
      old.reveal != reveal || old.mark != mark || old.parts != parts || old.track != track;
}

/// One bar made of parts (spent by category, then what's left), as one smooth bar, with
/// an optional mark for how much of the month has gone. Grows in from the left once.
class ShareBar extends StatelessWidget {
  final List<BarPart> parts;
  final double height;
  final double? mark;
  final Color track;
  final Color markRing;
  final Color markColor;

  const ShareBar({
    super.key,
    required this.parts,
    this.height = 12,
    this.mark,
    this.track = KitColors.track,
    this.markRing = AppColors.dark,
    this.markColor = Colors.white,
  });

  /// The plain grey time-gone tick used on light cards (no ring), like [MiniBar]'s.
  const ShareBar.light({super.key, required this.parts, this.height = 12, this.mark, this.track = KitColors.track})
    : markRing = Colors.transparent,
      markColor = AppColors.mutedLight;

  @override
  Widget build(BuildContext context) {
    final total = parts.fold<double>(0, (a, p) => a + p.value);
    final spans = <(double, double, Color)>[];
    var at = 0.0;
    for (final p in parts) {
      if (total <= 0 || p.value <= 0) continue;
      final f = p.value / total;
      spans.add((at, at + f, p.color));
      at += f;
    }
    return SizedBox(
      height: height + 12,
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: AppMotion.easeOut,
          builder:
              (context, t, _) => CustomPaint(
                size: Size(double.infinity, height),
                painter: BarPainter(
                  parts: spans,
                  track: track,
                  reveal: t,
                  mark: mark,
                  markRing: markRing,
                  markColor: markColor,
                ),
              ),
        ),
      ),
    );
  }
}

/// The thin bar under a row: spent of a budget (lime, or ink when over), with a grey mark
/// for how much of the month has gone.
class MiniBar extends StatelessWidget {
  final double fraction;
  final bool over;
  final double? mark;
  final double height;

  const MiniBar({super.key, required this.fraction, this.over = false, this.mark, this.height = 6});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height + 8,
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 700),
          curve: AppMotion.easeOut,
          builder:
              (context, f, _) => CustomPaint(
                size: Size(double.infinity, height),
                painter: BarPainter(
                  parts: [(0, f, over ? AppColors.dark : AppColors.accent)],
                  track: KitColors.plate,
                  mark: mark,
                  // No ring on row bars: the same grey tick reads on the track, on lime and
                  // on ink, and doesn't cut the bar (which left a stub after it when over).
                  markColor: AppColors.mutedLight,
                  markRing: Colors.transparent,
                ),
              ),
        ),
      ),
    );
  }
}

/// The full-width button at the bottom of a card: label on the left, an icon on the right.
class CardAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool onDark;

  const CardAction({
    super.key,
    required this.label,
    this.icon = Icons.chevron_right_rounded,
    this.onTap,
    this.onDark = false,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: SpringPress(
        haptic: HapticKind.tap,
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.only(left: 14, right: 7),
          decoration: BoxDecoration(
            color: onDark ? AppColors.accent : KitColors.plate,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.text),
                ),
              ),
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: onDark ? const Color(0x1A141414) : AppColors.card,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 18, color: AppColors.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One "worth knowing" card: topic, one big number, one line of why, a picture on a
/// plate, one action. The most urgent one is [dark].
class InsightCard extends StatelessWidget {
  final IconData icon;
  final String topic;
  final String? badge;
  final String value;
  final String? unit;
  final InlineSpan why;
  final Widget picture;
  final String action;
  final IconData actionIcon;
  final VoidCallback? onAction;
  final bool dark;
  final double? width;

  const InsightCard({
    super.key,
    required this.icon,
    required this.topic,
    this.badge,
    required this.value,
    this.unit,
    required this.why,
    required this.picture,
    required this.action,
    this.actionIcon = Icons.chevron_right_rounded,
    this.onAction,
    this.dark = false,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final muted = dark ? AppColors.darkMuted : AppColors.muted;
    return Container(
      width: width,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark ? AppColors.dark : AppColors.card,
        borderRadius: BorderRadius.circular(26),
        boxShadow: dark ? AppShadows.elevated : AppShadows.soft,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: dark ? AppColors.accent : KitColors.plate, shape: BoxShape.circle),
                child: Icon(icon, size: 16, color: AppColors.dark),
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
                    letterSpacing: 0.8,
                    color: dark ? AppColors.darkMuted : AppColors.mutedLight,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(9)),
                  child: Text(
                    badge!.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: AppColors.dark,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.1,
                    height: 1,
                    color: dark ? Colors.white : AppColors.text,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (unit != null) ...[
                  const SizedBox(width: 6),
                  Text(unit!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: muted)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: Text.rich(
              why,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, height: 1.4, fontWeight: FontWeight.w600, color: muted),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(height: 72, child: Plate(dark: dark, child: Center(child: picture))),
          const SizedBox(height: 8),
          CardAction(label: action, icon: actionIcon, onTap: onAction, onDark: dark),
        ],
      ),
    );
  }
}

/// Two labels at the ends of a bar on a plate.
class PlateLabels extends StatelessWidget {
  final String left;
  final String right;
  final bool dark;
  final bool strongRight;

  const PlateLabels(this.left, this.right, {super.key, this.dark = false, this.strongRight = false});

  @override
  Widget build(BuildContext context) {
    final faint = dark ? AppColors.darkMuted : AppColors.mutedLight;
    return Row(
      children: [
        Expanded(
          child: Text(
            left,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: faint),
          ),
        ),
        Text(
          right,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: strongRight ? (dark ? AppColors.accent : AppColors.text) : faint,
          ),
        ),
      ],
    );
  }
}

/// A category's month: round icon (with its colour dot), name, budget bar, amount and
/// share. Tap to show its biggest entries in place.
class CategoryUsageRow extends StatefulWidget {
  final IconData icon;
  final Color dot;
  final String name;
  final String amount;
  final String share;
  final String? note;
  final double? budgetFraction; // spent ÷ budget (null: no budget)
  final double? mark;
  final List<(String, String)> top;

  const CategoryUsageRow({
    super.key,
    required this.icon,
    required this.dot,
    required this.name,
    required this.amount,
    required this.share,
    this.note,
    this.budgetFraction,
    this.mark,
    this.top = const [],
  });

  @override
  State<CategoryUsageRow> createState() => _CategoryUsageRowState();
}

class _CategoryUsageRowState extends State<CategoryUsageRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final over = (widget.budgetFraction ?? 0) > 1;
    return Semantics(
      button: widget.top.isNotEmpty,
      expanded: widget.top.isEmpty ? null : _open,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap:
            widget.top.isEmpty
                ? null
                : () {
                  AppHaptics.tap();
                  setState(() => _open = !_open);
                },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          decoration: const BoxDecoration(color: AppColors.categoryFill, shape: BoxShape.circle),
                          child: Center(child: Icon(widget.icon, size: 18, color: AppColors.categoryInk)),
                        ),
                        Positioned(
                          right: -1,
                          bottom: -1,
                          child: Container(
                            width: 11,
                            height: 11,
                            decoration: BoxDecoration(
                              color: widget.dot,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.card, width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.text,
                                ),
                              ),
                            ),
                            if (over) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.dark,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  'OVER',
                                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.accent),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (widget.budgetFraction != null) ...[
                          const SizedBox(height: 4),
                          MiniBar(fraction: widget.budgetFraction!, over: over, mark: widget.mark),
                        ],
                        if (widget.note != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            widget.note!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        widget.amount,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.share,
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppColors.muted),
                          ),
                          if (widget.top.isNotEmpty)
                            AnimatedRotation(
                              turns: _open ? 0.5 : 0,
                              duration: const Duration(milliseconds: 200),
                              curve: AppMotion.easeOut,
                              child: const Icon(Icons.expand_more_rounded, size: 16, color: AppColors.mutedLight),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: AppMotion.easeOut,
                alignment: Alignment.topCenter,
                child:
                    !_open
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                          padding: const EdgeInsets.only(left: 46, top: 8),
                          child: Column(
                            children: [
                              for (final (label, value) in widget.top)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.muted,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        value,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.text,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "TODAY · −₹801" above a day's entries.
class DayHeader extends StatelessWidget {
  final String label;
  final String? total;
  final EdgeInsets padding;

  /// When set, the total plays the edit ("dust") animation when it changes.
  final Object? morphId;

  const DayHeader(
    this.label, {
    super.key,
    this.total,
    this.morphId,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 2),
  });

  @override
  Widget build(BuildContext context) {
    const totalStyle = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w800,
      color: AppColors.text,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: AppColors.mutedLight,
              ),
            ),
          ),
          if (total != null)
            morphId != null ? MorphText(id: morphId!, total!, style: totalStyle) : Text(total!, style: totalStyle),
        ],
      ),
    );
  }
}

/// A tab switch that looks and moves like the bottom nav bar: a dark track, and the
/// accent pill rides the app's spring ([AppMotion.move]) to the picked tab. The picked
/// tab widens and shows its icon and label in a row; the others show a muted icon over a
/// small label. One light tick when the pill lands.
class SegmentTabs extends StatefulWidget {
  final List<String> labels;
  final List<IconData> icons;
  final int index;
  final ValueChanged<int> onChanged;
  final double height;

  /// The track colour; defaults to ink. Inside a dark card, pass [KitColors.plateDark].
  final Color? track;

  const SegmentTabs({
    super.key,
    required this.labels,
    required this.icons,
    required this.index,
    required this.onChanged,
    this.height = 56,
    this.track,
  }) : assert(labels.length == icons.length);

  @override
  State<SegmentTabs> createState() => _SegmentTabsState();
}

class _SegmentTabsState extends State<SegmentTabs> with SingleTickerProviderStateMixin {
  late final AnimationController _pos = AnimationController.unbounded(vsync: this, value: widget.index.toDouble());
  bool _landed = true;

  @override
  void initState() {
    super.initState();
    _pos.addListener(() {
      if (!_landed && (_pos.value - widget.index).abs() < 0.08) {
        _landed = true;
        AppHaptics.land();
      }
    });
  }

  @override
  void didUpdateWidget(SegmentTabs old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _landed = false;
      _pos.animateWith(SpringSimulation(AppMotion.move, _pos.value, widget.index.toDouble(), _pos.velocity));
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.labels.length;
    return Container(
      height: widget.height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: widget.track ?? AppColors.dark,
        borderRadius: BorderRadius.circular(widget.height / 2),
      ),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.1,
        child: AnimatedBuilder(
          animation: _pos,
          builder: (context, _) {
            final p = _pos.value;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (var i = 0; i < n; i++) _item(i, (1 - (p - i).abs()).clamp(0.0, 1.0))],
            );
          },
        ),
      ),
    );
  }

  /// `a` (0-1): how much of the pill is on this tab, exactly like a nav bar slot.
  Widget _item(int i, double a) {
    final label = widget.labels[i];
    final icon = widget.icons[i];
    final selected = i == widget.index;
    return Expanded(
      flex: (1000 + 900 * a).round(),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: SpringPress(
          haptic: HapticKind.none,
          onTap: selected ? null : () => widget.onChanged(i),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (a > 0)
                Positioned.fill(
                  child: Opacity(
                    opacity: a,
                    child: Transform.scale(
                      scale: 0.82 + 0.18 * a,
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(widget.height / 2),
                        ),
                      ),
                    ),
                  ),
                ),
              if (a < 1)
                Opacity(
                  opacity: 1 - a,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 19, color: AppColors.darkMuted),
                        const SizedBox(height: 1),
                        Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontFamily,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: AppColors.darkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (a > 0)
                Opacity(
                  opacity: a,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 19, color: AppColors.dark),
                          const SizedBox(width: 5),
                          Text(
                            label,
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontFamily,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.dark,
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
      ),
    );
  }
}
