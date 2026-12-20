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

import '../theme/app_theme.dart';
import '../theme/motion.dart';

class AddedFlight {
  AddedFlight._(this.amount, this.notes, this.when, this._picture, this._from);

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
  }) {
    _pending?.away();
    final f = AddedFlight._(amount, notes, when, picture, from);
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
  late final AnimationController _fly =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 640));
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Rect? _to;
  Widget? _row;

  // One long, soft curve for the move: quick to leave, slow and gentle to land.
  static const _glide = Cubic(0.2, 0.85, 0.25, 1);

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
          final move = _glide.transform(t);
          final to = _to ?? from;
          final rect = Rect.lerp(from, to, move)!;
          // Ink to white in the middle of the trip; the slip's picture leaves first, the row
          // arrives last, so there is never a moment with both half there.
          final ink = Curves.easeInOut.transform(const Interval(0.12, 0.62).transform(t));
          final slip = 1 - const Interval(0.0, 0.42, curve: Curves.easeOut).transform(t);
          final row = const Interval(0.48, 0.9, curve: Curves.easeOut).transform(t);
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
                                  child: RawImage(image: picture),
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

/// A light in the accent passes over the new row once, after it lands.
class LandedSweep extends StatefulWidget {
  final Widget child;
  const LandedSweep({super.key, required this.child});

  @override
  State<LandedSweep> createState() => _LandedSweepState();
}

class _LandedSweepState extends State<LandedSweep> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 950))..forward();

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
                if (_c.isCompleted) return const SizedBox.shrink();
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
