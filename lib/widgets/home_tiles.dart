/// Home's board: number tiles (small or wide, like phone widgets) and cards laid out two to a
/// row, small tiles filling the gaps; and the frame a tile or card wears while editing.
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/rendering.dart' show CustomSemanticsAction;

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
  const HomeBoard({
    super.key,
    required this.items,
    required this.builder,
    this.liftBuilder,
    this.gap = 10,
    this.editing = false,
    this.onLift,
    this.onMove,
  });

  @override
  State<HomeBoard> createState() => _HomeBoardState();
}

class _HomeBoardState extends State<HomeBoard> {
  final _keys = <String, GlobalKey<_SlotState>>{};
  final _drags = <String, GlobalKey>{};
  final _last = <String, Offset>{};
  Offset? _dropAt;

  /// The item being dragged (its index in [HomeBoard.items]) and where it would land.
  int? _from;
  int _to = 0;
  Offset? _pointer;
  Timer? _scroll;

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
    _scroll?.cancel();
    super.dispose();
  }

  Rect? _rect(int i) {
    final box = _keys[widget.items[i].id]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// After each layout: anything that moved slides from where it was (only while editing).
  void _slide() {
    if (!mounted) return;
    final board = context.findRenderObject();
    if (board is! RenderBox || !board.hasSize) return;
    final drop = _dropAt;
    _dropAt = null;
    final anchor = _anchor;
    final f = _from;
    _anchor = null;
    if (anchor != null && f != null) {
      final now = _rect(f)?.top;
      final sc = Scrollable.maybeOf(context);
      if (now != null && sc != null && (now - anchor).abs() > 0.5) {
        final p = sc.position;
        p.jumpTo((p.pixels + now - anchor).clamp(p.minScrollExtent, p.maxScrollExtent));
      }
    }
    for (final it in widget.items) {
      final st = _keys[it.id]?.currentState;
      final box = _keys[it.id]?.currentContext?.findRenderObject();
      if (st == null || box is! RenderBox || !box.hasSize) continue;
      final pos = box.localToGlobal(Offset.zero, ancestor: board);
      final prev = _last[it.id];
      _last[it.id] = pos;
      if (!widget.editing) continue;
      if (drop != null && st.dropped) {
        st.dropped = false;
        st.slideFrom(board.globalToLocal(drop) - pos);
      } else if (prev != null && (prev - pos).distance > 0.5) {
        st.slideFrom(prev + st.offset - pos);
      }
    }
  }

  /// Where the lifted item's spot was when it was picked up: Home adds the editing frames
  /// around everything, and the page scrolls by as much so the spot stays under the finger.
  double? _anchor;

  void _start(int i) {
    _hover = null;
    _anchor = widget.editing ? null : _rect(i)?.top;
    setState(() {
      _from = i;
      _to = i;
    });
    widget.onLift?.call(i);
    _scroll?.cancel();
    _scroll = Timer.periodic(const Duration(milliseconds: 16), (_) => _autoScroll());
  }

  /// What the finger was last over (an item and which half), and when the board last changed.
  String? _hover;
  Duration _moved = Duration.zero;

  Duration get _clock => SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// Finds where the dragged item would land: before the item under the finger when it's on
  /// that item's first half (top, or left for a tile sharing a row), after it on the second.
  void _over(Offset g) {
    _pointer = g;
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
      if (hover == _hover || _moved != Duration.zero && (_clock - _moved).inMilliseconds < 180) return;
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

  void _autoScroll() {
    final g = _pointer;
    final sc = Scrollable.maybeOf(context);
    if (g == null || sc == null) return;
    final box = sc.context.findRenderObject();
    if (box is! RenderBox) return;
    final view = box.localToGlobal(Offset.zero) & box.size;
    const zone = 90.0;
    final bottom = view.bottom - MediaQuery.paddingOf(context).bottom - 140;
    double by = 0;
    if (g.dy < view.top + zone) by = -(view.top + zone - g.dy) / zone * 14;
    if (g.dy > bottom - zone) by = (g.dy - (bottom - zone)) / zone * 14;
    if (by == 0) return;
    final p = sc.position;
    final to = (p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent);
    if (to == p.pixels) return;
    p.jumpTo(to);
    _over(g);
  }

  void _end(DraggableDetails d) {
    _scroll?.cancel();
    final f = _from;
    if (f == null) return;
    AppHaptics.land();
    final to = _to;
    final id = widget.items[f].id;
    _keys[id]?.currentState?.dropped = true;
    _dropAt = d.offset;
    setState(() => _from = null);
    if (to != f) widget.onMove?.call(f, to);
  }

  Widget _slot(int i) {
    final it = widget.items[i];
    final key = _key(it.id);
    final child = widget.builder(it, i);
    final lifted = _from == i;
    if (widget.onMove == null) return _Slot(key: key, lifted: false, child: child);
    final lift = widget.liftBuilder ?? widget.builder;
    return LongPressDraggable<int>(
      // Keyed so a lifted item keeps its drag as it moves between rows.
      key: _drags.putIfAbsent(it.id, () => GlobalKey(debugLabel: 'drag-${it.id}')),
      data: i,
      delay: Duration(milliseconds: widget.editing ? 200 : 420),
      hapticFeedbackOnStart: false,
      feedback: _Lifted(slot: key, child: lift(it, i)),
      childWhenDragging: _Slot(key: key, lifted: true, child: child),
      onDragStarted: () {
        AppHaptics.confirm();
        _start(i);
      },
      onDragUpdate: (d) => _over(d.globalPosition),
      onDragEnd: _end,
      child: _Slot(key: key, lifted: lifted, child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    _keys.removeWhere((id, _) => !items.any((it) => it.id == id));
    _drags.removeWhere((id, _) => !items.any((it) => it.id == id));
    WidgetsBinding.instance.addPostFrameCallback((_) => _slide());
    final order = _order;
    final shown = [for (final i in order) items[i]];
    final gap = widget.gap;
    return Column(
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
    );
  }
}

/// One place on the board. Slides from where it was when the board moves around it, and
/// while its item is lifted shows a dashed spot where it will land.
class _Slot extends StatefulWidget {
  final Widget child;
  final bool lifted;
  const _Slot({super.key, required this.child, required this.lifted});

  @override
  State<_Slot> createState() => _SlotState();
}

class _SlotState extends State<_Slot> with SingleTickerProviderStateMixin {
  late final _t = AnimationController.unbounded(vsync: this, value: 0);
  Offset _from = Offset.zero;
  bool dropped = false;

  Offset get offset => _from * _t.value;

  void slideFrom(Offset d) {
    _from = d;
    _t.value = 1;
    _t.animateWith(SpringSimulation(AppMotion.move, 1, 0, 0));
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    builder: (context, child) => Transform.translate(offset: offset, child: child),
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        AnimatedOpacity(
          opacity: widget.lifted ? 0 : 1,
          duration: const Duration(milliseconds: 120),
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
  final GlobalKey slot;
  final Widget child;
  const _Lifted({required this.slot, required this.child});

  @override
  Widget build(BuildContext context) {
    final box = slot.currentContext?.findRenderObject();
    final size = box is RenderBox && box.hasSize ? box.size : const Size(160, 120);
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 1.04),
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

/// A tile or card while Home is being edited: a dashed outline, ink and a little tag once
/// picked. What's inside can't be pressed; a tap picks it.
///
/// Once picked, a lime handle sits on its edge (the right edge with [Axis.horizontal], the
/// bottom with [Axis.vertical]): pull it out to make it bigger, push it in for smaller, or tap
/// it for the next size. The tag shows the size while it changes.
class HomeSelectFrame extends StatefulWidget {
  final Widget child;
  final bool selected;
  final VoidCallback onTap;
  final String label;
  final List<HomeSize> sizes;
  final int size;
  final ValueChanged<int>? onSize;
  final Axis axis;

  /// Extra actions for screen readers (Move up, Move down).
  final Map<CustomSemanticsAction, VoidCallback> actions;
  const HomeSelectFrame({
    super.key,
    required this.child,
    required this.selected,
    required this.onTap,
    required this.label,
    this.sizes = const [],
    this.size = 0,
    this.onSize,
    this.axis = Axis.horizontal,
    this.actions = const {},
  });

  /// How far to pull the handle for one size step.
  static const step = 44.0;

  @override
  State<HomeSelectFrame> createState() => _HomeSelectFrameState();
}

class _HomeSelectFrameState extends State<HomeSelectFrame> {
  double _pull = 0;
  bool _pulling = false;
  Timer? _tagTimer;
  bool _showSize = false;

  bool get _canSize => widget.onSize != null && widget.sizes.length > 1;

  @override
  void dispose() {
    _tagTimer?.cancel();
    super.dispose();
  }

  void _set(int size) {
    if (size == widget.size || size < 0 || size >= widget.sizes.length) return;
    AppHaptics.tap();
    widget.onSize!(size);
    _flashSize();
  }

  void _flashSize() {
    _tagTimer?.cancel();
    setState(() => _showSize = true);
    _tagTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted && !_pulling) setState(() => _showSize = false);
    });
  }

  void _drag(double d) {
    _pull += d;
    var at = widget.size;
    while (_pull > HomeSelectFrame.step && at < widget.sizes.length - 1) {
      _pull -= HomeSelectFrame.step;
      at++;
    }
    while (_pull < -HomeSelectFrame.step && at > 0) {
      _pull += HomeSelectFrame.step;
      at--;
    }
    if (at != widget.size) _set(at);
    setState(() {});
  }

  void _release() {
    _pulling = false;
    _flashSize();
    setState(() => _pull = 0);
  }

  Widget _handle() {
    final h = widget.axis == Axis.horizontal;
    final at = widget.size;
    final next = (at + 1) % widget.sizes.length;
    // Follows the finger a little, with a stop: the size itself changes in steps.
    final give = (_pull * 0.45).clamp(-14.0, 14.0);
    final pill = AnimatedScale(
      scale: _pulling ? 1.12 : 1,
      duration: const Duration(milliseconds: 160),
      curve: AppMotion.easeOut,
      child: Container(
        width: h ? 16 : 54,
        height: h ? 54 : 16,
        decoration: BoxDecoration(
          color: AppColors.accent,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: AppColors.dark, width: 2),
          boxShadow: AppShadows.soft,
        ),
        child: Center(
          child: Flex(
            direction: h ? Axis.horizontal : Axis.vertical,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var k = 0; k < 2; k++) ...[
                if (k > 0) const SizedBox(width: 2.5, height: 2.5),
                Container(
                  width: h ? 2 : 18,
                  height: h ? 18 : 2,
                  decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(2)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    final touch = Semantics(
      button: true,
      label: 'Size: ${widget.sizes[at].name}. Tap for ${widget.sizes[next].name}',
      excludeSemantics: true,
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        // Held a moment then pulled: the handle takes it before the board would lift the tile.
        gestures: {
          LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 100)),
            (r) {
              Offset last = Offset.zero;
              r
                ..onLongPressStart = (_) {
                  last = Offset.zero;
                  setState(() => _pulling = true);
                }
                ..onLongPressMoveUpdate = (d) {
                  final by = d.offsetFromOrigin - last;
                  last = d.offsetFromOrigin;
                  _drag(h ? by.dx : by.dy);
                }
                ..onLongPressEnd = ((_) => _release())
                ..onLongPressCancel = () {
                  if (_pulling) _release();
                };
            },
          ),
        },
        child: GestureDetector(
          key: const ValueKey('home-size-handle'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _set(next),
          onHorizontalDragStart: h ? (_) => setState(() => _pulling = true) : null,
          onHorizontalDragUpdate: h ? (d) => _drag(d.delta.dx) : null,
          onHorizontalDragEnd: h ? (_) => _release() : null,
          onHorizontalDragCancel: h ? _release : null,
          onVerticalDragStart: h ? null : (_) => setState(() => _pulling = true),
          onVerticalDragUpdate: h ? null : (d) => _drag(d.delta.dy),
          onVerticalDragEnd: h ? null : (_) => _release(),
          onVerticalDragCancel: h ? null : _release,
          child: SizedBox(
            width: h ? 34 : 96,
            height: h ? 72 : 34,
            child: Align(
              alignment: h ? Alignment.centerRight : Alignment.bottomCenter,
              child: Transform.translate(offset: h ? Offset(give, 0) : Offset(0, give), child: pill),
            ),
          ),
        ),
      ),
    );
    return h
        ? Positioned(top: 0, bottom: 0, right: -3, child: Center(child: touch))
        : Positioned(left: 0, right: 0, bottom: -3, child: Center(child: touch));
  }

  @override
  Widget build(BuildContext context) {
    final sized = _canSize && widget.selected;
    final tag =
        sized && (_showSize || _pulling)
            ? '${widget.sizes[widget.size].name} · ${widget.sizes[widget.size].what}'
            : 'Editing';
    return Semantics(
      button: true,
      selected: widget.selected,
      label: 'Edit ${widget.label}',
      customSemanticsActions: widget.actions,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AppHaptics.tap();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: widget.selected ? 0.98 : 1,
          duration: const Duration(milliseconds: 220),
          curve: AppMotion.easeOut,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.passthrough,
              children: [
                IgnorePointer(child: ExcludeSemantics(child: widget.child)),
                Positioned(
                  left: -4,
                  top: -4,
                  right: -4,
                  bottom: -4,
                  child: IgnorePointer(child: CustomPaint(painter: _FramePainter(widget.selected))),
                ),
                Positioned(
                  top: -12,
                  right: 12,
                  left: 12,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: AnimatedOpacity(
                      opacity: widget.selected ? 1 : 0,
                      duration: const Duration(milliseconds: 180),
                      curve: AppMotion.easeOut,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(99)),
                        child: AnimatedSize(
                          duration: const Duration(milliseconds: 180),
                          curve: AppMotion.easeOut,
                          child: Text(
                            tag,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.accent),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (sized) _handle(),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
