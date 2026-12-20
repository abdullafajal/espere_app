/// After Save on Quick Add, the slip flies to its new row on Home and turns into it.
///
/// Quick Add takes a picture of its slip and hands it here as it closes ([AddedFlight.start]): the
/// picture shows at once above everything, exactly where the slip was, so nothing blinks while
/// the Quick Add screen fades. Home then finds the new row and calls [AddedFlight.flyTo]: the slip
/// glides there on one smooth curve, shrinks to the row's size, goes from ink to white and its
/// picture gives way to the real row. If Home can't show the row (another tab, an older month,
/// the row is off screen), [AddedFlight.away] just fades it out; with no answer it fades by itself.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/transaction.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import 'morph_text.dart';

class AddedFlight {
  /// How long the slip takes to reach its row: slow and soft, so the eye can follow it.
  static const flightTime = Duration(milliseconds: 1050);

  /// The move: starts gently, glides, and settles slowly into the row.
  static const glide = Cubic(0.35, 0.05, 0.1, 1);

  AddedFlight._(this.amount, this.notes, this.when, this._picture, this._from, this.editedId);

  /// Set when an entry was changed (not added): the row it flies back into.
  final int? editedId;

  /// What was saved, to find its row (its id can change once it syncs).
  final double amount;
  final String notes;
  final DateTime when;

  final ui.Image? _picture;
  final Rect _from;
  OverlayEntry? _entry;
  final _state = GlobalKey<_FlightState>();
  Timer? _giveUp;

  static AddedFlight? _pending;

  /// The flight waiting for Home, if any. Taking it means Home will answer.
  static AddedFlight? take() {
    final f = _pending;
    _pending = null;
    f?._giveUp?.cancel();
    return f;
  }

  /// Shows the slip's picture at [from] (global) above everything.
  static void start(
    BuildContext context, {
    required ui.Image? picture,
    required Rect from,
    required double amount,
    required String notes,
    required DateTime when,
    int? editedId,
  }) {
    _pending?.away();
    final f = AddedFlight._(amount, notes, when, picture, from, editedId);
    final overlay = Overlay.of(context, rootOverlay: true);
    f._entry = OverlayEntry(builder: (_) => _Flight(key: f._state, flight: f));
    overlay.insert(f._entry!);
    _pending = f;
    // Nobody claimed it (Quick Add opened from a widget or a notification): fade away.
    f._giveUp = Timer(const Duration(milliseconds: 900), () {
      if (identical(_pending, f)) {
        _pending = null;
        f.away();
      }
    });
  }

  /// Glides to [to] (the new row, global) and becomes [row]; [onLanded] when it is there.
  void flyTo(Rect to, {required Widget row, VoidCallback? onLanded}) {
    final s = _state.currentState;
    if (s == null) {
      onLanded?.call();
      _remove();
      return;
    }
    s.fly(to, row, () {
      onLanded?.call();
      _remove();
    });
  }

  /// Fades out where it is.
  void away() {
    final s = _state.currentState;
    if (s == null) {
      _remove();
      return;
    }
    s.fade(_remove);
  }

  void _remove() {
    _entry?.remove();
    _entry = null;
    _picture?.dispose();
  }
}

class _Flight extends StatefulWidget {
  final AddedFlight flight;
  const _Flight({super.key, required this.flight});

  @override
  State<_Flight> createState() => _FlightState();
}

class _FlightState extends State<_Flight> with TickerProviderStateMixin {
  late final AnimationController _fly = AnimationController(vsync: this, duration: AddedFlight.flightTime);
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  Rect? _to;
  Widget? _row;


  void fly(Rect to, Widget row, VoidCallback done) {
    setState(() {
      _to = to;
      _row = row;
    });
    _fly.forward().whenComplete(() {
      if (mounted) AppHaptics.land();
      done();
    });
  }

  void fade(VoidCallback done) => _fade.forward().whenComplete(done);

  @override
  void dispose() {
    _fly.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final from = widget.flight._from;
    final picture = widget.flight._picture;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: Listenable.merge([_fly, _fade]),
        builder: (context, _) {
          final t = _fly.value;
          final move = AddedFlight.glide.transform(t);
          final to = _to ?? from;
          final rect = Rect.lerp(from, to, move)!;
          // Ink to white in the middle of the trip; the slip's picture leaves first, the row
          // arrives last, so there is never a moment with both half there.
          final ink = Curves.easeInOut.transform(const Interval(0.15, 0.7).transform(t));
          final slip = 1 - const Interval(0.05, 0.5, curve: Curves.easeInOut).transform(t);
          final row = const Interval(0.5, 0.92, curve: Curves.easeInOut).transform(t);
          final lift = (t < 0.5 ? t / 0.5 : (1 - t) / 0.5).clamp(0.0, 1.0); // shadow peaks mid-way
          final radius = ui.lerpDouble(22, 0, Curves.easeInOut.transform(t))!;
          final fadeOut = 1 - _fade.value;
          return Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: Transform.scale(
                  scale: 1 - 0.05 * _fade.value,
                  child: FadeTransition(
                    opacity: AlwaysStoppedAnimation(fadeOut),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color.lerp(AppColors.dark, AppColors.card, ink),
                        borderRadius: BorderRadius.circular(radius),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.dark.withValues(alpha: 0.18 * lift),
                            blurRadius: 28 * lift,
                            offset: Offset(0, 14 * lift),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(radius),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (picture != null && slip > 0)
                              FadeTransition(
                                opacity: AlwaysStoppedAnimation(slip),
                                child: FittedBox(
                                  fit: BoxFit.cover,
                                  alignment: const Alignment(0, -0.35), // keeps the amount in view
                                  child: RawImage(image: picture, filterQuality: FilterQuality.medium),
                                ),
                              ),
                            if (_row != null && row > 0)
                              FadeTransition(
                                opacity: AlwaysStoppedAnimation(row),
                                child: OverflowBox(
                                  alignment: Alignment.topLeft,
                                  minWidth: to.width,
                                  maxWidth: to.width,
                                  minHeight: to.height,
                                  maxHeight: to.height,
                                  child: Material(type: MaterialType.transparency, child: _row),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A light in the accent passes over the new row twice, after it lands.
class LandedSweep extends StatefulWidget {
  final Widget child;
  const LandedSweep({super.key, required this.child});

  @override
  State<LandedSweep> createState() => _LandedSweepState();
}

class _LandedSweepState extends State<LandedSweep> with SingleTickerProviderStateMixin {
  /// The light passes twice, so the new row is easy to spot.
  static const passes = 2;
  int _pass = 0;
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1250))
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && ++_pass < passes) _c.forward(from: 0);
    })
    ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                if (_c.isCompleted && _pass >= passes) return const SizedBox.shrink();
                final x = AppMotion.easeInOut.transform(_c.value);
                return FractionalTranslation(
                  translation: Offset(-1 + 3.4 * x, 0),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: 0.42,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          AppColors.accent.withValues(alpha: 0),
                          AppColors.accent.withValues(alpha: 0.32),
                          AppColors.accent.withValues(alpha: 0),
                        ]),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}


/// What a screen with a list of entries (Home's Recent, Activity) needs so a new entry's slip
/// can fly into it: the new row opens from nothing (the rows below glide down), stays hidden
/// until the slip lands on it, then gets one light pass ([LandedSweep]).
///
/// Use [enterRow] around each row, then call [landFlight] after the list has the new entry.
mixin LandsNewEntry<T extends StatefulWidget> on State<T> {
  int? _hiddenId;
  int? _enteringId;

  /// A slip is on its way: a background refresh now would change the row under it (and play
  /// the dust out of sight). The flight's own reload comes right after it lands.
  bool get flightBusy => _hiddenId != null || _enteringId != null;

  /// Not saved after all: show the row as it is now.
  void unfreezeRow(int id) {
    if (_frozen.remove(id) != null && mounted) setState(() {});
  }
  int? _landedId;
  AnimationController? _enterC;
  final Map<int, GlobalKey> _rowKeys = {};
  final Map<int, Widget Function()> _rowLooks = {};

  AnimationController get _enter =>
      _enterC ??= AnimationController(vsync: this as TickerProvider, duration: AddedFlight.flightTime);

  @override
  void dispose() {
    _enterC?.dispose();
    super.dispose();
  }

  /// Entries being edited: shown as they were until their slip lands back on them.
  final Map<int, TransactionModel> _frozen = {};

  /// Call before opening an entry in Quick Add: its row keeps its old words until the edit
  /// lands, even if a sync refreshes the list meanwhile.
  void freezeRow(TransactionModel txn) => _frozen[txn.id] = txn;

  /// The row for [txn]: [tile] draws an entry (also used for the flying slip's end), [wrap] adds
  /// what only the list has around it (swipe-to-delete, its keys).
  Widget enterRow(TransactionModel txn, Widget Function(TransactionModel t) tile, {Widget Function(Widget)? wrap}) {
    final shown = _frozen[txn.id] ?? txn;
    _rowLooks[txn.id] = () => tile(shown);
    Widget row = wrap == null ? tile(shown) : wrap(tile(shown));
    if (_landedId == txn.id) row = LandedSweep(key: ValueKey('landed-${txn.id}'), child: row);
    // Always the same shape (keyed, then Visibility), so the row keeps its state when it is
    // hidden or shown again: its words can then dust from old to new.
    final keyed = KeyedSubtree(
      key: _rowKeys.putIfAbsent(txn.id, GlobalKey.new),
      child: Visibility(
        visible: _hiddenId != txn.id && _enteringId != txn.id,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: row,
      ),
    );
    if (_enteringId != txn.id) return keyed;
    return SizeTransition(
      sizeFactor: CurvedAnimation(parent: _enter, curve: AddedFlight.glide),
      alignment: Alignment.topCenter,
      child: keyed,
    );
  }

  /// Finds [f]'s entry in [rows], brings it into view and flies the slip there; fades the slip
  /// away when the entry isn't shown.
  Future<void> landFlight(AddedFlight? f, Iterable<TransactionModel> rows) async {
    if (f == null) return;
    if (!mounted) return f.away();
    TransactionModel? txn;
    for (final t in rows) {
      final amount = double.tryParse(t.amount) ?? -1;
      if ((amount - f.amount).abs() < 0.005 &&
          t.notes.trim() == f.notes &&
          t.date.toLocal().difference(f.when).inMinutes.abs() <= 2) {
        txn = t;
        break;
      }
    }
    if (txn == null) return f.away();
    final id = txn.id;
    _enter.value = 0;
    setState(() {
      _enteringId = id;
      _landedId = null;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return f.away();
    // The row may be further down: bring it into view first, slowly, while the slip waits.
    final rowContext = _rowKeys[id]?.currentContext;
    if (rowContext != null && rowContext.mounted) {
      final box = rowContext.findRenderObject() as RenderBox?;
      final screen = MediaQuery.sizeOf(context);
      final top = box != null && box.attached ? box.localToGlobal(Offset.zero).dy : 0.0;
      if (top < 80 || top > screen.height * 0.62) {
        await Scrollable.ensureVisible(
          rowContext,
          alignment: 0.42,
          duration: const Duration(milliseconds: 650),
          curve: AppMotion.easeInOut,
        );
        if (!mounted) return f.away();
      }
    }
    final box = _rowKeys[id]?.currentContext?.findRenderObject() as RenderBox?;
    final look = _rowLooks[id];
    final screen = MediaQuery.sizeOf(context);
    Rect? rect;
    if (box != null && box.attached && box.hasSize) rect = box.localToGlobal(Offset.zero) & box.size;
    if (rect == null || look == null || rect.top > screen.height - 60 || rect.bottom < 0) {
      f.away();
      setState(() => _enteringId = null);
      return;
    }
    _enter.forward(from: 0);
    f.flyTo(rect, row: look(), onLanded: () {
      if (mounted) {
        setState(() {
          _enteringId = null;
          _landedId = id;
        });
      }
    });
  }

  /// After an entry was changed in Quick Add: its slip flies back onto its row (which keeps its
  /// old words meanwhile); once it lands, [reload] brings the new values and the edit ("dust")
  /// animation turns the old words into the new ones.
  Future<void> landEdit(AddedFlight? f, int id, Future<void> Function() reload) async {
    if (f == null || !mounted) {
      f?.away();
      _frozen.remove(id);
      await reload();
      return;
    }
    await reload(); // the list knows the new values; the row still shows the old ones (frozen)
    if (!mounted) return f.away();
    setState(() {
      _hiddenId = id;
      _landedId = null;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return f.away();
    final rowContext = _rowKeys[id]?.currentContext;
    if (rowContext != null && rowContext.mounted) {
      final box = rowContext.findRenderObject() as RenderBox?;
      final screen = MediaQuery.sizeOf(context);
      final top = box != null && box.attached ? box.localToGlobal(Offset.zero).dy : 0.0;
      if (top < 80 || top > screen.height * 0.62) {
        await Scrollable.ensureVisible(
          rowContext,
          alignment: 0.42,
          duration: const Duration(milliseconds: 650),
          curve: AppMotion.easeInOut,
        );
        if (!mounted) return f.away();
      }
    }
    final box = _rowKeys[id]?.currentContext?.findRenderObject() as RenderBox?;
    final look = _rowLooks[id];
    final screen = MediaQuery.sizeOf(context);
    Rect? rect;
    if (box != null && box.attached && box.hasSize) rect = box.localToGlobal(Offset.zero) & box.size;
    if (rect == null || look == null || rect.top > screen.height - 60 || rect.bottom < 0) {
      f.away();
      _frozen.remove(id);
      setState(() => _hiddenId = null);
      await reload();
      return;
    }
    f.flyTo(rect, row: look(), onLanded: () async {
      if (!mounted) return;
      // The words change only now, so the dust plays where the eye already is.
      EditAnimation.arm();
      _frozen.remove(id);
      setState(() => _hiddenId = null);
      await reload();
    });
  }
}
