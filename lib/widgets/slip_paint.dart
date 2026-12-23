/// The parts every paper slip is made of: Quick Add's receipt, the "Added for you" receipts and
/// the long receipt of checked payments.
library;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/motion.dart';

/// The dotted line under the amount, like a till slip.
class SlipDots extends CustomPainter {
  final Color color;
  const SlipDots({this.color = AppColors.darkCardRaised});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const step = 6.0;
    for (var x = 1.0; x < size.width; x += step) {
      canvas.drawCircle(Offset(x, size.height / 2), 1, paint);
    }
  }

  @override
  bool shouldRepaint(SlipDots old) => old.color != color;
}

/// The torn-off bottom edge of the slip: paper with half circles bitten out of it.
class SlipEdge extends CustomPainter {
  final Color color;
  const SlipEdge({this.color = AppColors.dark});

  @override
  void paint(Canvas canvas, Size size) {
    const r = 6.0;
    const step = 16.0;
    final path = Path()..moveTo(0, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width, size.height - r);
    // Scallops from right to left, so the edge ends where the paper started.
    final n = (size.width / step).ceil();
    final w = size.width / n;
    for (var i = n - 1; i >= 0; i--) {
      final cx = i * w + w / 2;
      path.lineTo(cx + w / 2, size.height - r);
      path.arcToPoint(Offset(cx - w / 2, size.height - r), radius: Radius.circular(w / 2), clockwise: true);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(SlipEdge old) => old.color != color;
}

/// The stamp that lands on a slip (SAVED, CHECKED): comes down a little too big, settles.
class SlipStamp extends StatelessWidget {
  final String label;
  final Animation<double> animation;
  final double fontSize;
  const SlipStamp(this.label, {super.key, required this.animation, this.fontSize = 18});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: animation,
        builder: (context, child) {
          final t = animation.value;
          final scale = t < 0.6
              ? 1.35 - 0.39 * AppMotion.easeOut.transform(t / 0.6)
              : 0.96 + 0.04 * AppMotion.easeOut.transform((t - 0.6) / 0.4);
          return Transform.rotate(
            angle: -0.24,
            child: Transform.scale(
              scale: scale,
              child: FadeTransition(opacity: AlwaysStoppedAnimation((t / 0.4).clamp(0.0, 1.0)), child: child),
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.accent,
            border: Border.all(color: AppColors.dark, width: 3),
            borderRadius: BorderRadius.circular(12),
            boxShadow: AppShadows.elevated,
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: fontSize, fontWeight: FontWeight.w800, letterSpacing: 2, color: AppColors.dark)),
        ),
      );
}
