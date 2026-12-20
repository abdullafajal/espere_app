/// Home's board: number tiles (small or wide, like phone widgets) and cards laid out two to a
/// row, small tiles filling the gaps; and the frame a tile or card wears while editing.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/rendering.dart';

import '../services/home_layout.dart';
import '../services/home_stats.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'home_charts.dart';
import 'ui_kit.dart';

/// One number tile: icon and name, the number, a line saying what it is; on the wide size
/// a little bar chart beside it, on the large size a bigger chart under it.
class HomeTileCard extends StatelessWidget {
  final HomeTileSpec spec;
  final TileValue value;
  final bool wide;
  final bool large;
  const HomeTileCard({super.key, required this.spec, required this.value, this.wide = false, this.large = false});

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
              fontSize: large ? 32 : 24,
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
            large
                ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    text,
                    if (value.series.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 86,
                        child: CustomPaint(painter: TileSparkPainter(value: value, onLime: lime, fill: true)),
                      ),
                    ],
                  ],
                )
                : wide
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

  /// Spread the bars across the whole width (the large tile) instead of packing them right.
  final bool fill;
  TileSparkPainter({required this.value, this.onLime = false, this.fill = false});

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
    final w = ((size.width - gap * (n - 1)) / n).clamp(2.0, fill ? 40.0 : 16.0);
    final used = w * n + gap * (n - 1);
    var x = size.width - used;
    final base = onLime ? AppColors.dark.withValues(alpha: 0.18) : KitColors.track;
    final strong = onLime || value.ink ? AppColors.dark : AppColors.accent;
    for (var i = 0; i < n; i++) {
      final h = (s[i] / top * size.height).clamp(3.0, size.height);
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - h, w, h),
        Radius.circular(w < 8 ? w / 2 : (fill ? 6 : 4)),
      );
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
  bool shouldRepaint(TileSparkPainter o) => o.value != value || o.onLime != onLime || o.fill != fill;
}

/// The board: small tiles two to a row (a later small tile fills a gap left before a wide
/// one), wide tiles and cards across the whole row.
///
/// With [onMove] set, anything on it can be picked up: press and hold, and it lifts and follows
/// the finger while the others slide out of its way (a dashed spot shows where it lands; near
/// the top or bottom edge the page scrolls). [onLift] says which item was picked up, so Home
/// can start editing.
class HomeBoard extends StatefulWidget {
  final List<HomeItem> items;
  final Widget Function(HomeItem item, int index) builder;

  /// What the lifted item looks like under the finger (defaults to [builder]).
  final Widget Function(HomeItem item, int index)? liftBuilder;
  final double gap;
  final bool editing;
  final ValueChanged<int>? onLift;
  final void Function(int from, int to)? onMove;

  /// True while something is being dragged (Home hides its edit bar meanwhile).
  final ValueChanged<bool>? onDragging;
  const HomeBoard({
    super.key,
    required this.items,
    required this.builder,
    this.liftBuilder,
    this.gap = 10,
    this.editing = false,
    this.onLift,
    this.onMove,
    this.onDragging,
  });

  @override
  State<HomeBoard> createState() => _HomeBoardState();
}

class _HomeBoardState extends State<HomeBoard> with TickerProviderStateMixin {
  final _keys = <String, GlobalKey<_SlotState>>{};
  final _drags = <String, GlobalKey>{};

  /// The item being dragged (its index in [HomeBoard.items]) and where it would land.
  int? _from;
  int _to = 0;
  Offset? _pointer;

  /// Where the finger was when the item was picked up. The page scrolls at an edge only once
  /// the finger has moved toward it, so picking up an item near the bottom doesn't run the
  /// page away.
  Offset? _pickup;

  /// Scrolls the page near the top or bottom edge while dragging, once per frame.
  late final Ticker _scroll = createTicker(_autoScroll);
  Duration _lastTick = Duration.zero;

  GlobalKey<_SlotState> _key(String id) => _keys.putIfAbsent(id, () => GlobalKey<_SlotState>(debugLabel: id));

  /// The items in the order shown (the dragged one moved to where it would land).
  List<int> get _order {
    final n = widget.items.length;
    final base = [for (var i = 0; i < n; i++) i];
    final f = _from;
    if (f == null || f >= n) return base;
    base.remove(f);
    base.insert(_to.clamp(0, base.length), f);
    return base;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _fly?.remove();
    _flyAnim?.dispose();
    super.dispose();
  }

  /// A dropped item on its way from the finger to its place, drawn above everything (inside the
  /// board it would pass under the items after it). Its place on the board stays empty until
  /// it lands.
  OverlayEntry? _fly;
  AnimationController? _flyAnim;
  String? _landing;

  void _land() {
    _fly?.remove();
    _fly = null;
    _flyAnim?.dispose();
    _flyAnim = null;
    if (mounted && _landing != null) setState(() => _landing = null);
  }

  void _flyHome(HomeItem it, int i, Offset from) {
    _land();
    final overlay = Overlay.maybeOf(context);
    final box = _keys[it.id]?.currentContext?.findRenderObject();
    if (overlay == null || box is! RenderBox || !box.hasSize) return;
    final over = overlay.context.findRenderObject() as RenderBox;
    final size = box.size;
    final start = over.globalToLocal(from);
    final anim = AnimationController.unbounded(vsync: this, value: 0);
    Offset? to;
    final lift = widget.liftBuilder ?? widget.builder;
    final child = lift(it, i);
    _flyAnim = anim;
    _landing = it.id;
    _fly = OverlayEntry(
      builder:
          (_) => AnimatedBuilder(
            animation: anim,
            builder: (_, c) {
              final t = anim.value;
              final at = Offset.lerp(start, to ?? start, t)!;
              final k = _Lifted.scale + (1 - _Lifted.scale) * t;
              return Positioned(
                left: at.dx,
                top: at.dy,
                width: size.width,
                height: size.height,
                child: IgnorePointer(
                  child: Transform.scale(
                    scale: k,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.dark.withValues(alpha: (0.26 * (1 - t)).clamp(0.0, 0.26)),
                            blurRadius: 28,
                            offset: const Offset(0, 14),
                          ),
                        ],
                      ),
                      child: c,
                    ),
                  ),
                ),
              );
            },
            child: Material(type: MaterialType.transparency, child: child),
          ),
    );
    overlay.insert(_fly!);
    // Where it lands is known once the board has laid out the new order.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_flyAnim != anim) return;
      final b = _keys[it.id]?.currentContext?.findRenderObject();
      if (b is! RenderBox || !b.hasSize) return _land();
      to = over.globalToLocal(b.localToGlobal(Offset.zero));
      anim.animateWith(SpringSimulation(AppMotion.move, 0, 1, 0)).whenCompleteOrCancel(() {
        if (_flyAnim == anim) _land();
      });
    });
  }

  Rect? _rect(int i) {
    final box = _keys[widget.items[i].id]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Right after an item is lifted: Home adds the editing frames above it, so scroll by as
  /// much to keep its spot under the finger. (Sliding is done while painting, see [_RenderSlide].)
  void _keepUnderFinger() {
    if (!mounted) return;
    final anchor = _anchor;
    final f = _from;
    _anchor = null;
    if (anchor == null || f == null) return;
    final now = _rect(f)?.top;
    final sc = Scrollable.maybeOf(context);
    if (now != null && sc != null && (now - anchor).abs() > 0.5) {
      final p = sc.position;
      p.jumpTo((p.pixels + now - anchor).clamp(p.minScrollExtent, p.maxScrollExtent));
    }
  }

  /// Where the lifted item's spot was when it was picked up: Home adds the editing frames
  /// around everything, and the page scrolls by as much so the spot stays under the finger.
  double? _anchor;

  void _start(int i) {
    _hover = null;
    _pointer = null;
    _pickup = null;
    _anchor = widget.editing ? null : _rect(i)?.top;
    setState(() {
      _from = i;
      _to = i;
    });
    widget.onLift?.call(i);
    widget.onDragging?.call(true);
    if (_scroll.isActive) _scroll.stop();
    _lastTick = Duration.zero;
    _scroll.start();
  }

  /// What the finger was last over (an item and which half), and when the board last changed.
  String? _hover;
  Duration _moved = Duration.zero;

  Duration get _clock => SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// Finds where the dragged item would land: before the item under the finger when it's on
  /// that item's first half (top, or left for a tile sharing a row), after it on the second.
  void _over(Offset g) {
    _pointer = g;
    _pickup ??= g;
    final f = _from;
    if (f == null) return;
    final order = _order;
    for (var pos = 0; pos < order.length; pos++) {
      final i = order[pos];
      if (i == f) continue;
      final r = _rect(i);
      if (r == null || !r.inflate(widget.gap / 2).contains(g)) continue;
      final board = (context.findRenderObject() as RenderBox?)?.size.width ?? r.width;
      final half = r.width < board * 0.75;
      final after = half ? g.dx > r.center.dx : g.dy > r.center.dy;
      final hover = '${widget.items[i].id}:$after';
      // Act once per item and half, and not while things are still sliding into place.
      if (hover == _hover || _moved != Duration.zero && (_clock - _moved).inMilliseconds < 120) return;
      _hover = hover;
      final to = after ? (pos > _to ? pos : pos + 1) : (pos < _to ? pos : pos - 1);
      if (to != _to && to >= 0 && to < order.length) {
        AppHaptics.tap();
        _moved = _clock;
        setState(() => _to = to);
      }
      return;
    }
    _hover = null;
  }

  void _autoScroll(Duration now) {
    // Speed per second, so it moves the same on 60 and 120 Hz screens.
    final dt = _lastTick == Duration.zero ? 1 / 60 : (now - _lastTick).inMicroseconds / 1e6;
    _lastTick = now;
    final g = _pointer;
    final from = _pickup;
    final sc = Scrollable.maybeOf(context);
    if (g == null || from == null || sc == null) return;
    final box = sc.context.findRenderObject();
    if (box is! RenderBox) return;
    final view = box.localToGlobal(Offset.zero) & box.size;
    const zone = 72.0;
    // Only toward where the finger went: down by a little for the bottom, up for the top.
    const toward = 24.0;
    final bottom = view.bottom - MediaQuery.paddingOf(context).bottom - 140;
    double by = 0;
    // Faster the deeper the finger is in the edge zone (eased, up to ~840 px a second).
    double speed(double into) => Curves.easeIn.transform((into / zone).clamp(0.0, 1.0)) * 840 * dt;
    if (g.dy < view.top + zone && from.dy - g.dy > toward) by = -speed(view.top + zone - g.dy);
    if (g.dy > bottom - zone && g.dy - from.dy > toward) by = speed(g.dy - (bottom - zone));
    if (by == 0) return;
    final p = sc.position;
    final to = (p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent);
    if (to == p.pixels) return;
    p.jumpTo(to);
    _over(g);
  }

  void _end(DraggableDetails d) {
    _scroll.stop();
    _pointer = null;
    _pickup = null;
    final f = _from;
    if (f == null) return;
    AppHaptics.land();
    final to = _to;
    final it = widget.items[f];
    // Its place takes it as it is now, without sliding there inside the board; the item flies
    // there from the finger, above everything.
    _keys[it.id]?.currentState?.snapNext();
    _flyHome(it, f, d.offset);
    widget.onDragging?.call(false);
    setState(() => _from = null);
    if (to != f) widget.onMove?.call(f, to);
  }

  Widget _slot(int i) {
    final it = widget.items[i];
    final key = _key(it.id);
    final child = widget.builder(it, i);
    final lifted = _from == i || _landing == it.id;
    final animate = widget.editing;
    if (widget.onMove == null) return _Slot(key: key, lifted: false, animate: animate, child: child);
    final lift = widget.liftBuilder ?? widget.builder;
    return LongPressDraggable<int>(
      // Keyed so a lifted item keeps its drag as it moves between rows.
      key: _drags.putIfAbsent(it.id, () => GlobalKey(debugLabel: 'drag-${it.id}')),
      data: i,
      delay: Duration(milliseconds: widget.editing ? 200 : 420),
      hapticFeedbackOnStart: false,
      feedback: _Lifted(slot: key, child: lift(it, i)),
      childWhenDragging: _Slot(key: key, lifted: true, animate: animate, child: child),
      onDragStarted: () {
        AppHaptics.confirm();
        _start(i);
      },
      onDragUpdate: (d) => _over(d.globalPosition),
      onDragEnd: _end,
      child: _Slot(key: key, lifted: lifted, animate: animate, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    _keys.removeWhere((id, _) => !items.any((it) => it.id == id));
    _drags.removeWhere((id, _) => !items.any((it) => it.id == id));
    if (_anchor != null) WidgetsBinding.instance.addPostFrameCallback((_) => _keepUnderFinger());
    final order = _order;
    final shown = [for (final i in order) items[i]];
    final gap = widget.gap;
    // Its own layer: what's inside paints at the same offsets however the page scrolls, so a
    // slot can tell when it has moved.
    return RepaintBoundary(
      child: HomeBoardScope(
        rect: () {
          final b = context.findRenderObject();
          return b is RenderBox && b.hasSize ? b.localToGlobal(Offset.zero) & b.size : null;
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final r in HomeBoardRows.of(shown))
              Padding(
                padding: EdgeInsets.only(top: gap),
                child:
                    r.length == 2 || (shown[r.first].isTile && !shown[r.first].big)
                        ? IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: _slot(order[r.first])),
                              SizedBox(width: gap),
                              Expanded(child: r.length == 2 ? _slot(order[r[1]]) : const SizedBox()),
                            ],
                          ),
                        )
                        : _slot(order[r.first]),
              ),
          ],
        ),
      ),
    );
  }
}

/// Tells a frame on the board where the board is (so a resize outline stays inside it).
class HomeBoardScope extends InheritedWidget {
  final Rect? Function() rect;
  const HomeBoardScope({super.key, required this.rect, required super.child});

  static HomeBoardScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<HomeBoardScope>();

  @override
  bool updateShouldNotify(HomeBoardScope old) => false;
}

/// One place on the board. When the board changes around it (something moved, picked up or
/// resized) it slides from where it was, and a resized item grows into its new size; while its
/// item is lifted it shows a dashed spot where it will land.
class _Slot extends StatefulWidget {
  final Widget child;
  final bool lifted;

  /// Slide and grow (only while editing).
  final bool animate;
  const _Slot({super.key, required this.child, required this.lifted, this.animate = false});

  @override
  State<_Slot> createState() => _SlotState();
}

class _SlotState extends State<_Slot> with TickerProviderStateMixin {
  late final _move = AnimationController.unbounded(vsync: this, value: 0);
  late final _size = AnimationController.unbounded(vsync: this, value: 0);
  Offset _from = Offset.zero;
  Size? _fromSize;
  bool _grew = false;

  /// Set on a drop: take the new place without sliding (the dropped item flies there itself).
  bool snap = false;

  void snapNext() {
    snap = true;
    _from = Offset.zero;
    _move.stop();
  }

  Offset get offset => _from * _move.value;

  void _slideFrom(Offset d) {
    if (!mounted) return;
    _from = d;
    _move.value = 1;
    _move.animateWith(SpringSimulation(AppMotion.move, 1, 0, 0));
  }

  void _resizeFrom(Size from, bool grew) {
    if (!mounted) return;
    _fromSize = from;
    _grew = grew;
    _size.value = 1;
    _size.animateWith(SpringSimulation(AppMotion.move, 1, 0, 0));
  }

  @override
  void dispose() {
    _move.dispose();
    _size.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _SlideBox(
    state: this,
    animate: widget.animate,
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        AnimatedOpacity(
          opacity: widget.lifted ? 0 : 1,
          // Fades out as it lifts; back at once on a drop, so it never blinks out while it
          // slides from the finger to its place.
          duration: Duration(milliseconds: widget.lifted ? 120 : 0),
          child: widget.child,
        ),
        if (widget.lifted)
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _SpotPainter(AppColors.accent, KitColors.light(3)))),
          ),
      ],
    ),
  );
}

class _SlideBox extends SingleChildRenderObjectWidget {
  final _SlotState state;
  final bool animate;
  const _SlideBox({required this.state, required this.animate, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSlide(state, animate);

  @override
  void updateRenderObject(BuildContext context, _RenderSlide r) =>
      r
        ..state = state
        ..animate = animate;
}

/// Moves and grows its child where it is painted, so a slide starts in the same frame as the
/// change (no frame at the new place first). Offsets are the board layer's, so scrolling
/// doesn't count as moving.
class _RenderSlide extends RenderProxyBox {
  _RenderSlide(this._state, this.animate);

  _SlotState _state;
  set state(_SlotState v) {
    if (v == _state) return;
    if (attached) _unlisten();
    _state = v;
    if (attached) _listen();
  }

  bool animate;
  Offset? _last;
  Size? _lastSize;

  void _listen() {
    _state._move.addListener(markNeedsPaint);
    _state._size.addListener(markNeedsPaint);
  }

  void _unlisten() {
    _state._move.removeListener(markNeedsPaint);
    _state._size.removeListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen();
  }

  @override
  void detach() {
    _unlisten();
    super.detach();
  }

  void _later(VoidCallback f) => SchedulerBinding.instance.addPostFrameCallback((_) => f());

  @override
  void paint(PaintingContext context, Offset offset) {
    final st = _state;
    var shift = st.offset;
    final last = _last, lastSize = _lastSize;
    _last = offset;
    _lastSize = size;
    if (st.snap) {
      st.snap = false;
      shift = Offset.zero;
    } else if (animate && last != null && (last - offset).distance > 0.5) {
      final d = last + shift - offset;
      shift = d;
      _later(() => st._slideFrom(d));
    }
    var t = st._size.value;
    var from = st._fromSize;
    var grew = st._grew;
    if (animate &&
        lastSize != null &&
        ((lastSize.width - size.width).abs() + (lastSize.height - size.height).abs()) > 12) {
      grew = size.width * size.height > lastSize.width * lastSize.height;
      from = lastSize;
      t = 1;
      final f = lastSize, g = grew;
      _later(() => st._resizeFrom(f, g));
    }
    final o = offset + shift;
    if (from != null && t.abs() > 0.002) {
      if (grew) {
        // Bigger: the new look is revealed from the old size outwards.
        final w = (size.width + (from.width - size.width) * t).clamp(0.0, size.width + 40);
        final h = (size.height + (from.height - size.height) * t).clamp(0.0, size.height + 40);
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(26));
        layer = context.pushClipRRect(
          needsCompositing,
          o,
          r.outerRect,
          r,
          super.paint,
          oldLayer: layer is ClipRRectLayer ? layer as ClipRRectLayer : null,
        );
      } else {
        // Smaller: it settles in with a little give.
        final k = 1 + 0.035 * t;
        layer = context.pushTransform(
          needsCompositing,
          o,
          Matrix4.diagonal3Values(k, k, 1),
          super.paint,
          oldLayer: layer is TransformLayer ? layer as TransformLayer : null,
        );
      }
      return;
    }
    layer = null;
    super.paint(context, o);
  }
}

/// Where a lifted item will land: a soft accent fill with a dashed edge.
class _SpotPainter extends CustomPainter {
  final Color fill;
  final Color edge;
  _SpotPainter(this.fill, this.edge);

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius((Offset.zero & size).deflate(2), const Radius.circular(24));
    canvas.drawRRect(r, Paint()..color = fill.withValues(alpha: 0.18));
    final p =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = AppColors.dark.withValues(alpha: 0.35);
    for (final m in (Path()..addRRect(r)).computeMetrics()) {
      for (var t = 0.0; t < m.length; t += 10) {
        canvas.drawPath(m.extractPath(t, t + 5), p);
      }
    }
  }

  @override
  bool shouldRepaint(_SpotPainter o) => o.fill != fill || o.edge != edge;
}

/// The item under the finger: the size it had on the board, a little bigger, with a shadow.
class _Lifted extends StatelessWidget {
  /// How much bigger it is under the finger.
  static const scale = 1.04;

  final GlobalKey slot;
  final Widget child;
  const _Lifted({required this.slot, required this.child});

  @override
  Widget build(BuildContext context) {
    final box = slot.currentContext?.findRenderObject();
    final size = box is RenderBox && box.hasSize ? box.size : const Size(160, 120);
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: scale),
        duration: const Duration(milliseconds: 200),
        curve: AppMotion.easeOut,
        builder:
            (context, k, child) => Transform.scale(
              scale: k,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.dark.withValues(alpha: 0.10 + (k - 1) * 4),
                      blurRadius: 28,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: child,
              ),
            ),
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
  }
}

/// One size a tile or card can take: its name and what it shows.
typedef HomeSize = ({String name, String what});

/// Where the resize handle sits, which is the way the item grows: [side] (right edge, wider),
/// [bottom] (taller) or [corner] (both: wider or taller).
enum HomeHandle { side, bottom, corner }

/// A tile or card while Home is being edited, like a phone's quick panel in edit mode: a soft
/// ring around it, a minus in the top-left corner to take it off ([onRemove]), an "Edit" chip
/// in the middle for its options ([onEdit]) and a resize handle drawn on the ring where the item
/// grows ([handle]), shaped like the outline there: a straight line on a straight side, an arc
/// that bends with a corner.
///
/// Pull the handle out (right or down) and an outline stretches with the finger, saying the size
/// it will take ("Wide · Whole row, with a chart"); let go and it takes that size. Push it in for
/// smaller. A tap on the handle gives the next size. Anything that starts on the handle is a
/// resize (the page doesn't scroll and the item isn't picked up).
class HomeSelectFrame extends StatefulWidget {
  final Widget child;
  final String label;
  final List<HomeSize> sizes;
  final int size;
  final ValueChanged<int>? onSize;
  final HomeHandle handle;

  /// The item's own corner radius, so the ring and a corner handle follow its shape.
  final double radius;
  final VoidCallback? onRemove;
  final VoidCallback? onEdit;

  /// Extra actions for screen readers (Move up, Move down).
  final Map<CustomSemanticsAction, VoidCallback> actions;
  const HomeSelectFrame({
    super.key,
    required this.child,
    required this.label,
    this.sizes = const [],
    this.size = 0,
    this.onSize,
    this.handle = HomeHandle.bottom,
    this.radius = 24,
    this.onRemove,
    this.onEdit,
    this.actions = const {},
  });

  /// How far to pull (right plus down) for one size step.
  static const step = 48.0;

  /// Room around the item for the ring, the minus and the handle.
  static const pad = 7.0;

  @override
  State<HomeSelectFrame> createState() => _HomeSelectFrameState();
}

class _HomeSelectFrameState extends State<HomeSelectFrame> {
  final _ghost = OverlayPortalController();
  Offset? _down;
  Offset _pull = Offset.zero;
  bool _pulling = false;
  int _target = 0;
  Timer? _tagTimer;
  bool _showSize = false;

  bool get _canSize => widget.onSize != null && widget.sizes.length > 1;

  @override
  void dispose() {
    _tagTimer?.cancel();
    super.dispose();
  }

  void _flashSize() {
    _tagTimer?.cancel();
    setState(() => _showSize = true);
    _tagTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _showSize = false);
    });
  }

  /// Only the way the item grows counts.
  /// Cards and the top card only grow taller, so only down counts. A tile's handle takes right
  /// and down both: a tile at the right edge of the screen has no room to be pulled right.
  Offset _along(Offset p) => switch (widget.handle) {
    HomeHandle.bottom => Offset(0, p.dy),
    HomeHandle.side || HomeHandle.corner => p,
  };

  /// Right or down is bigger, left or up smaller, one size per [HomeSelectFrame.step].
  int _targetFor(Offset p) {
    final d = p.dx + p.dy;
    final steps = (d.abs() / HomeSelectFrame.step).floor() * (d < 0 ? -1 : 1);
    return (widget.size + steps).clamp(0, widget.sizes.length - 1);
  }

  void _start(PointerDownEvent e) {
    _down = e.position;
    _pull = Offset.zero;
    _target = widget.size;
    setState(() => _pulling = true);
  }

  void _move(PointerMoveEvent e) {
    final d = _down;
    if (d == null) return;
    _pull = _along(e.position - d);
    if (!_ghost.isShowing && _pull.distance > 6) _ghost.show();
    final t = _targetFor(_pull);
    if (t != _target) {
      _target = t;
      AppHaptics.tap();
    }
    setState(() {});
  }

  void _end(PointerUpEvent e) {
    if (_down == null) return;
    final moved = _pull.distance > 6;
    final to = moved ? _target : (widget.size + 1) % widget.sizes.length;
    _stop();
    if (to == widget.size) return;
    if (!moved) AppHaptics.tap();
    widget.onSize!(to);
    _flashSize();
  }

  void _stop() {
    _down = null;
    if (_ghost.isShowing) _ghost.hide();
    setState(() {
      _pulling = false;
      _pull = Offset.zero;
    });
  }

  /// The touch area over the handle (the handle itself is drawn by [_FramePainter]).
  Widget _handle() {
    final at = widget.size;
    final next = (at + 1) % widget.sizes.length;
    final touch = Semantics(
      button: true,
      label: 'Size: ${widget.sizes[at].name}. Tap for ${widget.sizes[next].name}',
      excludeSemantics: true,
      child: RawGestureDetector(
        key: const ValueKey('home-size-handle'),
        behavior: HitTestBehavior.opaque,
        // Wins straight away: no scrolling or picking up from here.
        gestures: {
          EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
            EagerGestureRecognizer.new,
            (_) {},
          ),
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _start,
          onPointerMove: _move,
          onPointerUp: _end,
          onPointerCancel: (_) => _stop(),
          child: switch (widget.handle) {
            HomeHandle.side => const SizedBox(width: 36, height: 72),
            HomeHandle.bottom => const SizedBox(width: 84, height: 36),
            HomeHandle.corner => const SizedBox(width: 52, height: 52),
          },
        ),
      ),
    );
    return switch (widget.handle) {
      HomeHandle.side => Positioned(top: 0, bottom: 0, right: -14, child: Center(child: touch)),
      HomeHandle.bottom => Positioned(left: 0, right: 0, bottom: -14, child: Center(child: touch)),
      HomeHandle.corner => Positioned(right: -14, bottom: -14, child: touch),
    };
  }

  Widget _minus() => Positioned(
    left: 0,
    top: 0,
    child: Semantics(
      container: true,
      button: true,
      label: 'Hide ${widget.label}',
      excludeSemantics: true,
      child: SpringPress(
        onTap: widget.onRemove,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(color: AppColors.card, shape: BoxShape.circle, boxShadow: AppShadows.soft),
          child: const Icon(Icons.remove_rounded, size: 18, color: AppColors.dark),
        ),
      ),
    ),
  );

  Widget _editChip() => Positioned.fill(
    child: Center(
      child: Semantics(
        container: true,
        button: true,
        label: 'Edit ${widget.label}',
        excludeSemantics: true,
        child: SpringPress(
          onTap: widget.onEdit,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.dark.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(99),
            ),
            child: const Text('Edit', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ),
      ),
    ),
  );

  /// The outline that stretches with the finger, above everything, with the size it will take.
  Widget _ghostView(BuildContext overlayContext) {
    final box = context.findRenderObject();
    final over = Overlay.of(context).context.findRenderObject();
    if (box is! RenderBox || over is! RenderBox || !box.hasSize) return const SizedBox.shrink();
    final rect = (over.globalToLocal(box.localToGlobal(Offset.zero)) & box.size).deflate(HomeSelectFrame.pad);
    final b = HomeBoardScope.maybeOf(context)?.rect();
    final board =
        b != null
            ? Rect.fromPoints(
              over.globalToLocal(b.topLeft),
              over.globalToLocal(b.bottomRight),
            ).deflate(HomeSelectFrame.pad)
            : null;
    final maxRight = board?.right ?? over.size.width - 16;
    final s = widget.sizes[_target];
    final same = _target == widget.size;
    final bottom = (rect.bottom + _pull.dy).clamp(rect.top + 56, over.size.height - 24);
    Rect g;
    if (!same && board != null && widget.handle != HomeHandle.bottom) {
      // A tile changing size: show where it will be. Wide and Large take the whole row (a small
      // tile on the right moves down to the next line); Small takes half of it.
      const gap = 12.0;
      final full = _target >= 1;
      final onRight = rect.left > board.left + 4;
      final top = full && widget.size == 0 && onRight ? rect.bottom + gap + 2 * HomeSelectFrame.pad : rect.top;
      final w = full ? board.width : (board.width - gap - 2 * HomeSelectFrame.pad) / 2;
      g = Rect.fromLTWH(full ? board.left : rect.left, top, w, math.max(56.0, bottom - rect.top));
    } else {
      g = Rect.fromLTRB(
        rect.left,
        rect.top,
        (rect.right + _pull.dx).clamp(rect.left + 72, math.max(maxRight, rect.right)),
        bottom,
      );
    }
    return AnimatedPositioned.fromRect(
      duration: const Duration(milliseconds: 180),
      curve: AppMotion.easeOut,
      rect: g,
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: CustomPaint(painter: _SpotPainter(AppColors.accent, KitColors.light(3)))),
            Positioned(
              top: -14,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.dark,
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: AppShadows.soft,
                ),
                child: Text(
                  same ? '${s.name} · let go to keep' : '${s.name} · ${s.what}',
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: same ? AppColors.darkMuted : AppColors.accent,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const p = HomeSelectFrame.pad;
    return OverlayPortal(
      controller: _ghost,
      overlayChildBuilder: _ghostView,
      child: Semantics(
        container: true,
        label: widget.label,
        customSemanticsActions: widget.actions,
        child: Stack(
          // Passes the row's height on, so a tile next to a taller one fills its place too.
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: const EdgeInsets.all(p),
              // The card's own buttons are off while editing (IgnorePointer), but the touch still
              // has to land on the item, or holding it would never pick it up to move it.
              child: Listener(
                behavior: HitTestBehavior.opaque,
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    // Faded with a light wash on top (cheap to paint while things slide, unlike Opacity).
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        color: AppColors.background.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(widget.radius),
                      ),
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _FramePainter(
                    radius: widget.radius + p,
                    handle: _canSize ? widget.handle : null,
                    handleColor: _pulling ? AppColors.accent : AppColors.dark,
                  ),
                ),
              ),
            ),
            if (widget.onEdit != null) _editChip(),
            if (_canSize) _handle(),
            if (widget.onRemove != null) _minus(),
            Positioned(
              top: -6,
              left: 40,
              right: 40,
              child: Center(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _showSize ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    curve: AppMotion.easeOut,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(99)),
                      child: Text(
                        _canSize ? '${widget.sizes[widget.size].name} · ${widget.sizes[widget.size].what}' : '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.accent),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The ring around an item while editing, and its resize handle drawn on the ring where the
/// item grows: a straight line on a straight side, an arc that bends with a corner.
class _FramePainter extends CustomPainter {
  /// The frame's outer corner radius.
  final double radius;
  final HomeHandle? handle;
  final Color handleColor;
  _FramePainter({required this.radius, this.handle, required this.handleColor});

  static const _ring = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = _ring / 2;
    final box = (Offset.zero & size).deflate(inset);
    final r = math.min(math.max(radius - inset, 0.0), box.shortestSide / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, Radius.circular(r)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _ring
        ..color = KitColors.light(3).withValues(alpha: 0.75),
    );
    final h = handle;
    if (h == null) return;
    final p =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 4.5
          ..color = handleColor;
    switch (h) {
      case HomeHandle.side:
        final half = math.min(18.0, box.height / 2 - r);
        final c = box.centerRight;
        if (half > 4) {
          canvas.drawLine(c.translate(0, -half), c.translate(0, half), p);
        } else {
          // A short item: its side is all curve, so the handle bends with it.
          canvas.drawArc(
            Rect.fromCircle(center: c.translate(-r, 0), radius: r),
            -0.22 * math.pi,
            0.44 * math.pi,
            false,
            p,
          );
        }
      case HomeHandle.bottom:
        final half = math.min(20.0, box.width / 2 - r);
        final c = box.bottomCenter;
        canvas.drawLine(c.translate(-half, 0), c.translate(half, 0), p);
      case HomeHandle.corner:
        final c = Offset(box.right - r, box.bottom - r);
        canvas.drawArc(Rect.fromCircle(center: c, radius: r), 0.08 * math.pi, 0.34 * math.pi, false, p);
    }
  }

  @override
  bool shouldRepaint(_FramePainter o) => o.radius != radius || o.handle != handle || o.handleColor != handleColor;
}
