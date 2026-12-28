import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/localization/app_strings.dart';
import '../../core/providers/app_update_providers.dart';
import '../../core/providers/rate_prompt_providers.dart';
import '../../core/services/rate_prompt_service.dart';
import 'prompt_dialog.dart';

/// Asks for a Google Play review once FocusForge has been installed for 90
/// minutes, then waits 2 days after each dismissal and stops after three.
class RateAppGate extends ConsumerStatefulWidget {
  const RateAppGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<RateAppGate> createState() => _RateAppGateState();
}

class _RateAppGateState extends ConsumerState<RateAppGate>
    with WidgetsBindingObserver {
  bool _busy = false;
  GoRouterDelegate? _router;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ref.read(ratePromptServiceProvider).ensureInstalledRecorded());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context)?.routerDelegate;
    if (router != _router) {
      _router?.removeListener(_scheduleCheck);
      _router = router;
      _router?.addListener(_scheduleCheck);
    }
    if (ModalRoute.isCurrentOf(context) != false) _scheduleCheck();
  }

  @override
  void dispose() {
    _router?.removeListener(_scheduleCheck);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  bool get _canPrompt {
    if (!mounted || !ref.read(appUpdatePromptAllowedProvider)) return false;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return false;
    }
    if (ModalRoute.isCurrentOf(context) == false ||
        Navigator.of(context, rootNavigator: true).canPop()) {
      return false;
    }
    final path = _router?.state.uri.path;
    return path == null ||
        const ['/dashboard', '/shield', '/focus', '/profile'].contains(path);
  }

  void _scheduleCheck() {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) => unawaited(_check()));
    binding.ensureVisualUpdate();
  }

  Future<void> _check() async {
    if (_busy || !_canPrompt) return;
    _busy = true;
    try {
      final service = ref.read(ratePromptServiceProvider);
      final due = await service.shouldPrompt();
      if (!mounted || !due || !_canPrompt) return;
      final rated = await showRateAppDialog(context, service);
      if (rated != true) {
        await service.markDismissed();
      }
    } catch (_) {
      // A rating prompt error must never interrupt normal study flow.
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appUpdatePromptAllowedProvider, (previous, next) {
      if (next && previous != true) _scheduleCheck();
    });
    return widget.child;
  }
}

/// Returns `true` if the user chose to rate now, `false`/null if dismissed.
Future<bool?> showRateAppDialog(
  BuildContext context,
  RatePromptService service,
) => showDialog<bool>(
  context: context,
  builder: (_) => _RateAppDialog(service: service),
);

class _RateAppDialog extends StatefulWidget {
  const _RateAppDialog({required this.service});

  final RatePromptService service;

  @override
  State<_RateAppDialog> createState() => _RateAppDialogState();
}

class _RateAppDialogState extends State<_RateAppDialog> {
  bool _opening = false;
  bool _failed = false;

  Future<void> _rateNow() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _failed = false;
    });
    var opened = false;
    try {
      opened = await widget.service.markRatedAndOpenStore();
    } catch (_) {
      // Handled below like any other phone without a Play Store.
    }
    if (!mounted) return;
    if (opened) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _opening = false;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PromptDialog(
      title: context.tr('Enjoying FocusForge?'),
      message: context.tr(
        'A quick review on Google Play helps other students find it.',
      ),
      onClose: _opening ? null : () => Navigator.of(context).pop(false),
      greet: (pip) => pip.cheer(),
      banner: const _RisingStars(),
      children: [
        FilledButton.icon(
          onPressed: _opening ? null : _rateNow,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
          icon: _opening
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.star_rounded, size: 20),
          label: Text(context.tr('Rate on Play Store')),
        ),
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(top: Gap.sm),
            child: Semantics(
              liveRegion: true,
              child: Text(
                context.tr('Google Play is unavailable.'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.error),
              ),
            ),
          ),
        const SizedBox(height: Gap.xs),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: _opening ? null : () => Navigator.of(context).pop(false),
          child: Text(context.tr('Not now')),
        ),
      ],
    );
  }
}

/// Five stars that land one after another, the middle one highest.
class _RisingStars extends StatelessWidget {
  const _RisingStars();

  static const _sizes = [26.0, 32.0, 40.0, 32.0, 26.0];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 900),
        builder: (context, t, _) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, size) in _sizes.indexed)
              Transform.scale(
                scale: Interval(
                  i * .12,
                  i * .12 + .5,
                  curve: Curves.easeOutBack,
                ).transform(t),
                child: Icon(Icons.star_rounded, size: size, color: cs.primary),
              ),
          ],
        ),
      ),
    );
  }
}
