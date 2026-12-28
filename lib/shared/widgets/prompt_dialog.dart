import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../core/localization/app_strings.dart';
import '../../features/assistant/mascot/mascot.dart';
import '../../features/assistant/mascot/mascot_rig.dart';

/// The one shape the app uses to ask for a favour: Pip on a tonal band, a
/// headline, a line of why, then the choices.
///
/// Pip plays [greet] once when the dialog opens. The gesture ends by itself,
/// and with reduce motion on Pip simply stands there.
class PromptDialog extends StatefulWidget {
  const PromptDialog({
    super.key,
    required this.title,
    required this.message,
    required this.onClose,
    required this.greet,
    required this.children,
    this.banner,
  });

  final String title;
  final String message;

  /// Null while the dialog is busy and must not be closed.
  final VoidCallback? onClose;
  final void Function(MascotRig pip) greet;

  /// Sits under Pip, on the band.
  final Widget? banner;
  final List<Widget> children;

  @override
  State<PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<PromptDialog> {
  final _pip = MascotRig();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.greet(_pip);
    });
  }

  @override
  void dispose() {
    _pip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: Gap.xl,
        vertical: Gap.xl,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                color: Color.alphaBlend(
                  cs.primary.withValues(alpha: .12),
                  cs.surfaceContainer,
                ),
                child: Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: Gap.xl),
                      child: Column(
                        children: [
                          Center(
                            child: ExcludeSemantics(
                              child: Mascot(rig: _pip, width: 84),
                            ),
                          ),
                          if (widget.banner != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: Gap.sm,
                                bottom: Gap.lg,
                              ),
                              child: widget.banner,
                            ),
                        ],
                      ),
                    ),
                    PositionedDirectional(
                      top: Gap.xs,
                      end: Gap.xs,
                      child: IconButton(
                        tooltip: context.tr('Close'),
                        onPressed: widget.onClose,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Gap.lg,
                  Gap.lg,
                  Gap.lg,
                  Gap.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        style: tt.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: Gap.sm),
                    Text(
                      widget.message,
                      textAlign: TextAlign.center,
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: Gap.lg),
                    ...widget.children,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
