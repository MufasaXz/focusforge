import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The portrait stays cached while the border animates. Small leaderboard
/// icons use the same artwork as a still, as do locked rewards.
class LevelFrame extends StatefulWidget {
  const LevelFrame({super.key, required this.level, this.animate = true});
  final int level;
  final bool animate;
  @override
  State<LevelFrame> createState() => _LevelFrameState();
}

class _LevelFrameState extends State<LevelFrame>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(LevelFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final play =
        widget.animate &&
        widget.level >= 30 &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (play && !_phase.isAnimating) _phase.repeat();
    if (!play && _phase.isAnimating) _phase.stop();
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(painter: _FrameArt(widget.level, _phase)),
    ),
  );
}

class _FrameArt extends CustomPainter {
  _FrameArt(this.level, this.phase) : super(repaint: phase);
  final int level;
  final Animation<double> phase;
  static const tau = math.pi * 2;
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 100;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    final t = tau * phase.value;
    final (edge, light) = switch (level) {
      >= 50 => (const Color(0xff9251ff), const Color(0xff93faff)),
      >= 45 => (const Color(0xffff4a20), const Color(0xffffdc57)),
      >= 40 => (const Color(0xff4644d8), const Color(0xffebacff)),
      >= 35 => (const Color(0xff00a06c), const Color(0xffc6ff70)),
      >= 30 => (const Color(0xff188be7), const Color(0xffb2fcff)),
      >= 20 => (const Color(0xffb96b13), const Color(0xffffe987)),
      >= 10 => (const Color(0xff6786ac), const Color(0xffeefaff)),
      _ => (const Color(0xffa86141), const Color(0xffffc894)),
    };
    final ink = Paint()..style = PaintingStyle.stroke;
    const bounds = Rect.fromLTWH(-50, -50, 100, 100);
    if (level >= 30) {
      canvas.drawCircle(
        Offset.zero,
        43,
        ink
          ..color = edge.withValues(alpha: .45)
          ..strokeWidth = 7
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
      );
      ink.maskFilter = null;
    }
    ink
      ..strokeWidth = level >= 20 ? 3.2 : 2.2
      ..shader = SweepGradient(
        transform: GradientRotation(t),
        colors: [edge, light, Colors.white, light, edge, light, edge],
        stops: const [0, .16, .21, .26, .46, .76, 1],
      ).createShader(bounds);
    canvas.drawCircle(Offset.zero, 42, ink);
    if (level >= 10) {
      ink.strokeWidth = 1;
      for (var i = 0; i < 4; i++) {
        canvas.drawArc(
          const Rect.fromLTWH(-45, -45, 90, 90),
          i * tau / 4 + .09,
          math.pi / 2 - .18,
          false,
          ink,
        );
      }
    }
    if (level >= 30) {
      final fire = level >= 45;
      for (var i = 0; i < 24; i++) {
        canvas.save();
        canvas.rotate(i * tau / 24);
        final wave = .5 + .5 * math.sin(i * 2.7 - t * 4);
        final h = 2.2 + wave * 4;
        if (fire) {
          // Bent, tapered tongues with a separate incandescent core.
          final flame = Path()
            ..moveTo(-5, -42)
            ..quadraticBezierTo(-1, -43 - h, 4 + wave * 2, -43 - h)
            ..quadraticBezierTo(1, -45, 4, -42)
            ..close();
          canvas.drawPath(
            flame,
            Paint()..color = Color.lerp(edge, light, wave * .68)!,
          );
          canvas.drawPath(
            Path()
              ..moveTo(-2, -42)
              ..lineTo(2, -43 - h * .58)
              ..lineTo(2, -42)
              ..close(),
            Paint()..color = light,
          );
        } else if (i.isEven) {
          final shard = Path()
            ..moveTo(-2.6, -43)
            ..lineTo(0, -43 - h)
            ..lineTo(2.6, -43)
            ..lineTo(0, -41)
            ..close();
          canvas.drawPath(
            shard,
            Paint()..color = Color.lerp(edge, light, wave)!,
          );
        }
        canvas.restore();
      }
    }
    if (level >= 20) {
      canvas.rotate(t);
      final count = level >= 50 ? 6 : 3;
      for (var i = 0; i < count; i++) {
        canvas.rotate(tau / count);
        final r = level < 30 ? 2.8 : 3.8 + math.sin(t * 3 + i);
        final star = Path()
          ..moveTo(0, -43 - r)
          ..lineTo(1, -44)
          ..lineTo(r, -43)
          ..lineTo(1, -42)
          ..lineTo(0, -43 + r)
          ..lineTo(-1, -42)
          ..lineTo(-r, -43)
          ..lineTo(-1, -44)
          ..close();
        canvas.drawPath(star, Paint()..color = Colors.white);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FrameArt oldDelegate) =>
      oldDelegate.level != level || oldDelegate.phase != phase;
}
