import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// Related glass surfaces share a backdrop group to reuse the blur.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final black = cs.surface == const Color(0xFF000000);
    return BackdropGroup(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surface,
          gradient: black || !dark
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    cs.surface,
                    Color.alphaBlend(
                      cs.primary.withValues(alpha: 0.055),
                      cs.surface,
                    ),
                    cs.surfaceContainerLow,
                  ],
                ),
        ),
        child: child,
      ),
    );
  }
}

/// Opaque content surface, distinct from the glass of floating controls.
class ContentCard extends StatelessWidget {
  const ContentCard({
    super.key,
    required this.child,
    this.color,
    this.shape,
    this.clipBehavior = Clip.antiAlias,
    this.outlined = false,
  });

  final Widget child;
  final Color? color;
  final ShapeBorder? shape;
  final Clip clipBehavior;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: color ?? cs.surfaceContainerLow,
      shape:
          shape ??
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.card),
            side: outlined
                ? BorderSide(color: cs.outlineVariant.withValues(alpha: .6))
                : BorderSide.none,
          ),
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}

/// BitChord-inspired frosted-glass backdrop filter: `saturate(220%) blur(sigma)`.
ui.ImageFilter bitChordGlassFilter(double sigma) => ui.ImageFilter.compose(
  outer: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
  inner: const ColorFilter.matrix(<double>[
    1.94488, -0.85824, -0.08664, 0, 0,
    -0.25512, 1.34176, -0.08664, 0, 0,
    -0.25512, -0.85824, 2.11336, 0, 0,
    0, 0, 0, 1, 0,
  ]),
);

/// Frosted material with a bright upper rim and a quiet lower shadow.
/// Only the background is blurred; text, charts and taps stay crisp.
///
/// The blur is the cost. A [BackdropFilter] repaints the layer beneath on
/// every frame, so a theme change or a tab fade that repaints the page also
/// re-blurs it — that is the 15fps stutter a mode switch shows. The card is
/// therefore drawn as a near-opaque gradient over a RepaintBoundary, which
/// keeps the frosted look while the blur only runs when the card itself moves.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.color,
    this.shape,
    this.clipBehavior = Clip.antiAlias,
    this.blurSigma = 14,
    this.forceBlur = false,
  });

  final Widget child;
  final Color? color;
  final ShapeBorder? shape;
  final Clip clipBehavior;
  final double blurSigma;
  final bool forceBlur;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final black = cs.surface == const Color(0xFF000000);
    final highContrast = MediaQuery.highContrastOf(context);
    final blurEnabled = !highContrast && (forceBlur || !black);
    final edge =
        shape ??
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card));
    final tint = color ?? cs.surfaceContainerLow;
    final glassFill = !forceBlur
        ? tint
        : dark
        ? Color.alphaBlend(
            const Color(0xFF262628).withValues(alpha: 0.55),
            tint,
          )
        : Color.alphaBlend(
            const Color(0xFFF5F5F7).withValues(alpha: 0.52),
            tint,
          );
    final topAlpha = highContrast
        ? 1.0
        : (forceBlur
              ? (dark ? 0.68 : 0.72)
              : (black ? 1.0 : (dark ? 0.78 : 0.94)));
    final bottomAlpha = highContrast
        ? 1.0
        : (forceBlur
              ? (dark ? 0.56 : 0.60)
              : (black ? 1.0 : (dark ? 0.62 : 0.88)));

    return RepaintBoundary(
      child: Container(
        decoration: ShapeDecoration(
          shape: edge,
          shadows: black && !forceBlur
              ? const []
              : [
                  BoxShadow(
                    color: dark
                        ? Colors.black.withValues(alpha: forceBlur ? 0.24 : 0.20)
                        : cs.onSurface.withValues(alpha: forceBlur ? 0.10 : 0.07),
                    blurRadius: forceBlur ? 40 : 22,
                    offset: Offset(0, forceBlur ? 10 : 8),
                  ),
                ],
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: edge),
          clipBehavior: clipBehavior,
          child: BackdropFilter.grouped(
            enabled: blurEnabled,
            filter: forceBlur
                ? bitChordGlassFilter(blurSigma)
                : ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: edge,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.alphaBlend(
                      Colors.white.withValues(
                        alpha: forceBlur
                            ? (dark ? 0.075 : 0.20)
                            : (dark ? 0.065 : 0.18),
                      ),
                      glassFill,
                    ).withValues(alpha: topAlpha),
                    glassFill.withValues(alpha: bottomAlpha),
                  ],
                ),
              ),
              child: CustomPaint(
                foregroundPainter: _GlassEdge(
                  shape: edge,
                  strokeWidth: forceBlur ? 0.75 : 1.0,
                  top: forceBlur
                      ? (dark
                            ? Colors.white.withValues(alpha: 0.25)
                            : Colors.white.withValues(alpha: 0.65))
                      : Colors.white.withValues(alpha: dark ? 0.16 : 0.70),
                  bottom: forceBlur
                      ? (dark
                            ? Colors.white.withValues(alpha: 0.14)
                            : Colors.black.withValues(alpha: 0.06))
                      : cs.outlineVariant.withValues(alpha: dark ? 0.30 : 0.55),
                ),
                child: Material(type: MaterialType.transparency, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassEdge extends CustomPainter {
  const _GlassEdge({
    required this.shape,
    required this.top,
    required this.bottom,
    this.strokeWidth = 1.0,
  });

  final ShapeBorder shape;
  final Color top;
  final Color bottom;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(strokeWidth / 2);
    canvas.drawPath(
      shape.getOuterPath(rect),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_GlassEdge old) =>
      old.shape != shape ||
      old.top != top ||
      old.bottom != bottom ||
      old.strokeWidth != strokeWidth;
}
