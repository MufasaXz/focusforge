import '../../core/localization/app_strings.dart';

import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import 'glass_surface.dart';
import 'pressable.dart';

/// Frosted bottom-sheet and dialog surface styled with BitChord's glass
/// tokens: `saturate(220%) blur(24px)`, translucent fill, soft 40px shadow,
/// and a crisp 0.5px inner hairline stroke.
class SheetSurface extends StatelessWidget {
  const SheetSurface({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.borderRadius = const BorderRadius.vertical(
      top: Radius.circular(Radii.hero),
    ),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final fill = dark
        ? Color.alphaBlend(
            const Color(0xFF262628).withValues(alpha: 0.58),
            cs.surfaceContainerLow,
          )
        : Color.alphaBlend(
            const Color(0xFFF5F5F7).withValues(alpha: 0.55),
            cs.surfaceContainerLow,
          );
    final stroke = dark
        ? Colors.white.withValues(alpha: 0.22)
        : Colors.black.withValues(alpha: 0.06);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.28 : 0.12),
            blurRadius: 40,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: highContrast
            ? Container(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: borderRadius,
                  border: Border.all(color: cs.outlineVariant),
                ),
                padding: padding,
                child: child,
              )
            : BackdropFilter(
                filter: bitChordGlassFilter(24),
                child: Container(
                  decoration: BoxDecoration(
                    color: fill.withValues(alpha: dark ? 0.72 : 0.78),
                    borderRadius: borderRadius,
                    border: Border.all(color: stroke, width: 0.5),
                  ),
                  padding: padding,
                  child: child,
                ),
              ),
      ),
    );
  }
}

/// The grabber at the top of every sheet.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
    ),
  );
}

/// The circular close affordance a sheet header carries.
class SheetCloseButton extends StatelessWidget {
  const SheetCloseButton({super.key, required this.onTap, this.label});

  final VoidCallback onTap;

  /// What a screen reader announces. The icon is the same everywhere; the
  /// label is not, because "close" is only right when the sheet is the thing
  /// being dismissed.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label ?? context.tr("Close"),
      onTap: onTap,
      child: ExcludeSemantics(
        child: Pressable(
          scale: 0.85,
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Icon(
                Icons.close_rounded,
                size: 20,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
