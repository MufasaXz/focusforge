import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_theme.dart';
import '../../core/localization/app_strings.dart';
import '../../core/providers/app_update_providers.dart';
import '../../core/providers/rate_prompt_providers.dart';
import '../../core/services/rate_prompt_service.dart';

/// Prompts the user to rate FocusForge on Google Play once after 1-2 hours,
/// then backs off by 2 days per dismissal up to 3 dismissals total.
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

  Future<void> _rateNow() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await widget.service.markRatedAndOpenStore();
    } catch (_) {
      // Already marked as rated; close gracefully even if Store fails to launch.
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, Gap.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: context.tr('Close'),
                    onPressed: _opening
                        ? null
                        : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 5; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Icon(
                        Icons.star_rounded,
                        size: 28,
                        color: cs.primary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: Gap.md),
              Text(
                context.tr('Enjoying FocusForge?'),
                textAlign: TextAlign.center,
                style: tt.titleLarge,
              ),
              const SizedBox(height: Gap.sm),
              Text(
                context.tr(
                  'If FocusForge helps you stay focused, leave a quick review on Google Play.',
                ),
                textAlign: TextAlign.center,
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: Gap.lg),
              FilledButton.icon(
                onPressed: _opening ? null : _rateNow,
                icon: _opening
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.rate_review_outlined, size: 18),
                label: Text(context.tr('Rate on Play Store')),
              ),
              const SizedBox(height: Gap.xs),
              TextButton(
                onPressed: _opening
                    ? null
                    : () => Navigator.of(context).pop(false),
                child: Text(context.tr('Not now')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
