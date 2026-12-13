/// A stack of cards you swipe through, the same feel as the Budgets deck: the front card
/// follows the finger, tilts a little and flies off; the next card is already coming
/// forward behind it and lands on the app's spring. It loops, peeks the next two cards
/// above, and shows a swipe icon, dots and "Swipe" underneath. The first time it scrolls
/// into view (once per app run) the front card slides a little to show it swipes.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/app_theme.dart';
import '../theme/motion.dart';

class SwipeDeck extends StatefulWidget {
  final int count;

  /// Builds card [index]; [front] is true for the card on top.
  final Widget Function(BuildContext context, int index, bool front) itemBuilder;

  /// The height of one card; the deck adds room for the cards peeking above.
  final double cardHeight;

  /// What one card is called in the screen reader label ("Card 2 of 4").
  final String noun;

  const SwipeDeck({
    super.key,
    required this.count,
    required this.itemBuilder,
    required this.cardHeight,
    this.noun = 'Card',
  });

  @override
  State<SwipeDeck> createState() => _SwipeDeckState();
}

class _SwipeDeckState extends State<SwipeDeck> with TickerProviderStateMixin {
  /// The front card's sideways offset; only the card transforms listen to it.
  late final AnimationController _dx = AnimationController.unbounded(vsync: this);
  late final AnimationController _land = AnimationController.unbounded(vsync: this, value: 1);
  double _width = 300;
  int _index = 0;
  bool _flying = false;
  bool _passed = false;
  bool _touched = false;

  static bool _nudged = false;
  ScrollPosition? _scroll;

  static const _spring = AppMotion.move;
  static const _peek = 18.0;

  int get _n => widget.count;
  double get _t => (_dx.value.abs() / (_width * 0.9)).clamp(0.0, 1.0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_nudged || _n < 2) return;
    _scroll?.removeListener(_checkInView);
    _scroll = Scrollable.maybeOf(context)?.position;
    _scroll?.addListener(_checkInView);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkInView());
  }

  /// Nudges once, the first time the deck is well inside the screen.
  void _checkInView() {
    if (_nudged || !mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    if (box.localToGlobal(Offset.zero).dy > MediaQuery.of(context).size.height - 240) return;
    _nudged = true;
    _scroll?.removeListener(_checkInView);
    Future.delayed(const Duration(milliseconds: 400), () async {
      if (!mounted || _touched || _flying || _dx.isAnimating) return;
      await _dx.animateTo(-54, duration: const Duration(milliseconds: 260), curve: AppMotion.easeOut);
      if (!mounted || _touched || _flying) return;
      await _dx.animateWith(SpringSimulation(_spring, _dx.value, 0, 0));
    });
  }

  @override
  void didUpdateWidget(SwipeDeck old) {
    super.didUpdateWidget(old);
    if (_index >= _n) _index = 0;
  }

  @override
  void dispose() {
    _scroll?.removeListener(_checkInView);
    _dx.dispose();
    _land.dispose();
    super.dispose();
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (_flying) return;
    _touched = true;
    _dx.stop();
    _dx.value += _n < 2 ? d.delta.dx * 0.25 : d.delta.dx;
    final past = _dx.value.abs() > _width * 0.28;
    if (past != _passed) {
      _passed = past;
      if (past) AppHaptics.tap();
    }
  }

  void _dragEnd(DragEndDetails d) {
    if (_flying) return;
    final v = d.primaryVelocity ?? 0;
    final x = _dx.value;
    _passed = false;
    if (_n >= 2 && (x.abs() > _width * 0.28 || (v.abs() > 700 && v.sign == x.sign))) {
      _flyOut(x < 0 ? 1 : -1, v);
    } else {
      _dx.animateWith(SpringSimulation(_spring, x, 0, v));
    }
  }

  Future<void> _flyOut(int dir, [double velocity = 0]) async {
    _flying = true;
    final target = -dir * _width * 1.15;
    final speed = math.max(velocity.abs(), 1600.0);
    final ms = ((target - _dx.value).abs() / speed * 1000).clamp(120, 320).round();
    await _dx.animateTo(target, duration: Duration(milliseconds: ms), curve: Curves.easeOutCubic);
    if (!mounted) return;
    setState(() => _index = (_index + dir + _n) % _n);
    _dx.value = 0;
    _land.value = 0.97;
    _land.animateWith(SpringSimulation(_spring, 0.97, 1, 0.6));
    _flying = false;
  }

  @override
  Widget build(BuildContext context) {
    final n = _n;
    if (n == 0) return const SizedBox.shrink();
    final i = _index.clamp(0, n - 1);
    Widget card(int k, bool front) =>
        RepaintBoundary(child: SizedBox(height: widget.cardHeight, child: widget.itemBuilder(context, k, front)));
    final front = card(i, true);
    final next = n > 1 ? card((i + 1) % n, false) : null;
    final prev = n > 1 ? card((i - 1 + n) % n, false) : null;
    final next2 = n > 2 ? card((i + 2) % n, false) : null;
    final prev2 = n > 2 ? card((i - 2 + n) % n, false) : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            _width = box.maxWidth;
            return SizedBox(
              height: widget.cardHeight + _peek,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: _dragUpdate,
                onHorizontalDragEnd: _dragEnd,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_dx, _land]),
                  builder: (context, _) {
                    final x = _dx.value;
                    final t = _t;
                    final b1 = x > 0 ? prev : next;
                    final b2 = x > 0 ? prev2 : next2;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (b2 != null) _placed(IgnorePointer(child: b2), depth: 2 - t),
                        if (b1 != null) _placed(IgnorePointer(child: b1), depth: 1 - t),
                        _placed(
                          Transform.translate(
                            offset: Offset(x, x.abs() * 0.04),
                            child: Transform.rotate(
                              angle: x / (_width * 6),
                              child: Transform.scale(scale: _land.value, child: front),
                            ),
                          ),
                          depth: 0,
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        if (n > 1) _indicator(n, i) else const SizedBox(height: 4),
      ],
    );
  }

  /// Depth 0 is the front; 1 and 2 peek behind (higher, smaller, fainter).
  Widget _placed(Widget card, {required double depth}) {
    final d = depth.clamp(0.0, 2.0);
    return Positioned(
      left: 0,
      right: 0,
      top: _peek - 9.0 * d,
      child: Transform.scale(
        scale: 1 - 0.06 * d,
        alignment: Alignment.topCenter,
        // Fainter by a wash of the page colour on top, not Opacity: Opacity draws the whole card
        // into a layer of its own on every frame, which made Home stutter while scrolling.
        child: d <= 0
            ? card
            : Stack(
                children: [
                  card,
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(color: AppColors.background.withValues(alpha: (0.28 * d).clamp(0.0, 1.0))),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _indicator(int n, int i) {
    final dots = n <= 8;
    return Semantics(
      label: '${widget.noun} ${i + 1} of $n. Swipe the card for the next one.',
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.swipe_rounded, size: 16, color: AppColors.muted),
          const SizedBox(width: 6),
          if (dots)
            for (var k = 0; k < n; k++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: AppMotion.easeOut,
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                width: k == i ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: k == i ? AppColors.dark : AppColors.mutedLight,
                  borderRadius: BorderRadius.circular(3),
                ),
              )
          else
            Text('${i + 1} of $n', style: AppText.rowSub.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          Text('Swipe', style: AppText.rowSub.copyWith(fontSize: 11.5)),
        ],
      ),
    );
  }
}
