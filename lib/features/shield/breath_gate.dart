import '../../core/localization/app_strings.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme/app_theme.dart';
import '../../core/models/shield.dart';
import '../../core/providers/shield_providers.dart';
import '../../core/services/shield_service.dart';
import '../../shared/widgets/glass_surface.dart';

/// What the gate needs to know about the launch that opened it.
///
/// [packageId] is null when the gate is being previewed rather than reached
/// through a real interception. There is nothing to hand back in that case,
/// and nothing worth logging either: a decision the user did not make has no
/// place in the numbers the Shield screen reports.
@immutable
class BreathGateArgs {
  const BreathGateArgs({
    required this.appName,
    this.packageId,
    this.graceSeconds = ShieldConfig.defaultGraceSeconds,
  });

  final String appName;
  final String? packageId;
  final int graceSeconds;
}

/// The 4-7-8 protocol, in one place.
class _Protocol {
  const _Protocol._();

  static const inhale = Duration(seconds: 4);
  static const hold = Duration(seconds: 7);
  static const exhale = Duration(seconds: 8);
  static const cycles = 3;

  static const cycle = Duration(seconds: 19);
  static const total = Duration(seconds: 57);

  /// The orb's resting and fully-inhaled scales.
  static const restScale = 0.62;
  static const fullScale = 1.0;
}

enum _Phase {
  inhale('Breathe in'),
  hold('Hold'),
  exhale('Breathe out'),
  complete('Well done');

  const _Phase(this.instruction);

  /// The cue in English; shown through the app's translations.
  final String instruction;
}

/// One frame of the exercise, derived from the controller's clock.
///
/// Everything the screen shows — phase, orb scale, countdown, ring progress —
/// comes out of this single calculation. Keeping it derived rather than
/// stored is what guarantees the words and the animation can never disagree.
@immutable
class _Frame {
  const _Frame({
    required this.phase,
    required this.cycle,
    required this.scale,
    required this.remaining,
    required this.progress,
  });

  final _Phase phase;

  /// 1-based, for display.
  final int cycle;
  final double scale;
  final Duration remaining;

  /// 0..1 across the whole session.
  final double progress;

  int get phaseSeconds {
    if (phase == _Phase.complete) return 0;
    final elapsedMs = (_Protocol.total.inMilliseconds * progress).round();
    final offset = elapsedMs % _Protocol.cycle.inMilliseconds;
    final end = switch (phase) {
      _Phase.inhale => 4000,
      _Phase.hold => 11000,
      _ => 19000,
    };
    return ((end - offset) / 1000).ceil();
  }

  static _Frame at(Duration elapsed) {
    final totalMs = _Protocol.total.inMilliseconds;
    final ms = elapsed.inMilliseconds.clamp(0, totalMs);
    final progress = ms / totalMs;
    final remaining = Duration(milliseconds: totalMs - ms);

    if (ms >= totalMs) {
      return _Frame(
        phase: _Phase.complete,
        cycle: _Protocol.cycles,
        scale: _Protocol.restScale,
        remaining: Duration.zero,
        progress: 1,
      );
    }

    final cycleMs = _Protocol.cycle.inMilliseconds;
    final cycle = ms ~/ cycleMs + 1;
    final inCycle = ms % cycleMs;
    final inhaleMs = _Protocol.inhale.inMilliseconds;
    final holdMs = _Protocol.hold.inMilliseconds;
    final exhaleMs = _Protocol.exhale.inMilliseconds;

    if (inCycle < inhaleMs) {
      final p = Curves.easeInOut.transform(inCycle / inhaleMs);
      return _Frame(
        phase: _Phase.inhale,
        cycle: cycle,
        scale: _mix(_Protocol.restScale, _Protocol.fullScale, p),
        remaining: remaining,
        progress: progress,
      );
    }
    if (inCycle < inhaleMs + holdMs) {
      final p = (inCycle - inhaleMs) / holdMs;
      // A slow swell rather than a dead stop — a motionless circle reads as
      // frozen, and a frozen circle is exactly when attention drifts.
      final pulse = math.sin(p * math.pi * 3) * 0.03;
      return _Frame(
        phase: _Phase.hold,
        cycle: cycle,
        scale: _Protocol.fullScale + pulse,
        remaining: remaining,
        progress: progress,
      );
    }
    final p = Curves.easeInOut.transform(
      (inCycle - inhaleMs - holdMs) / exhaleMs,
    );
    return _Frame(
      phase: _Phase.exhale,
      cycle: cycle,
      scale: _mix(_Protocol.fullScale, _Protocol.restScale, p),
      remaining: remaining,
      progress: progress,
    );
  }

  static double _mix(double a, double b, double t) => a + (b - a) * t;
}

/// The Deep Breath Gate — the pause between an impulse and the app.
///
/// Full-bleed on purpose: the route sits outside the shell, so there is no nav
/// bar to wander off into mid-exercise. The whole screen is one hand-driven
/// [AnimationController] running three 4-7-8 cycles; the phase, the orb scale
/// and the countdown are all derived from its clock rather than kept as
/// parallel timers, which is what stops them drifting apart.
///
/// Both exits record a [BreathEvent] before leaving. The decision is the data
/// — "how often did the pause actually change your mind" is the only number
/// that can tell whether this feature works.
///
/// This screen is the *only* side that reports this exit. The impulse log
/// carries one row per interception, and the native service stays quiet when
/// it hands over to us, precisely so that a reach-for-it is not counted twice.
///
/// The second exit also hands the app back: the grace is granted and the app
/// is launched, so choosing to go in anyway ends with the app the user asked
/// for rather than with the dashboard.
class BreathGateScreen extends ConsumerStatefulWidget {
  const BreathGateScreen({super.key, required this.args});

  final BreathGateArgs args;

  @override
  ConsumerState<BreathGateScreen> createState() => _BreathGateScreenState();
}

class _BreathGateScreenState extends ConsumerState<BreathGateScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _Protocol.total,
    animationBehavior: AnimationBehavior.preserve,
  );

  /// Guards the two exits: a double-tap must not log two decisions.
  bool _leaving = false;
  bool _recorded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish({required bool walkedAway}) async {
    if (_leaving) return;
    setState(() => _leaving = true);

    final packageId = widget.args.packageId;
    try {
      if (packageId != null) {
        if (!walkedAway) await _handBack(packageId);
        if (!_recorded) {
          _recorded = true;
          // The notifier updates its in-memory log before persisting. A local
          // storage failure must not strand a successful handoff or double-log
          // it when the user retries another action.
          try {
            await ref
                .read(breathEventsProvider.notifier)
                .record(
                  BreathEvent(
                    appName: widget.args.appName,
                    at: DateTime.now(),
                    walkedAway: walkedAway,
                  ),
                );
          } catch (_) {
            /* Keep the current run's decision; allow the exit. */
          }
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _leaving = false;
          _error = tr("Could not finish that action. Try again, or go back.");
        });
      }
      return;
    }

    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      // Reached by deep link, so there is nothing to pop back to.
      context.go(AppRoutes.paths[AppRoutes.dashboard]!);
    }
  }

  /// The second exit: the pause is over, and the app the user asked for is the
  /// app they get.
  ///
  /// The order is load-bearing. The grace is granted before the launch, not
  /// after: the accessibility service sees the launch the instant it happens,
  /// and a grant still in flight at that moment would leave the user looking
  /// at the very block screen they just sat through.
  Future<void> _handBack(String packageId) async {
    final service = ref.read(shieldServiceProvider);
    await service.grantTemporaryAccess(
      packageId,
      seconds: widget.args.graceSeconds,
    );
    await service.openApp(packageId);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: isDark
              ? Brightness.light
              : Brightness.dark,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // One of the three places the design allows a real backdrop blur:
            // σ30 under a 60% scrim, so the app the user was pulled away from
            // stays visible but out of focus. Nothing else here glows.
            Positioned.fill(
              child: BackdropFilter(
                filter: bitChordGlassFilter(30),
                child: ColoredBox(color: cs.surface.withValues(alpha: 0.6)),
              ),
            ),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // The orb is sized against the worst case — the completion
                      // panel — so it does not jump when the buttons appear. The
                      // scroll view is the safety net: a short or landscape
                      // viewport scrolls rather than overflowing.
                      final orbSize = math.min(
                        (constraints.maxHeight * 0.34).clamp(180.0, 300.0),
                        math.max(120.0, constraints.maxWidth - Gap.xl * 2),
                      );
                      return SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              Gap.xl,
                              Gap.xl,
                              Gap.xl,
                              Gap.lg,
                            ),
                            child: AnimatedBuilder(
                              animation: _controller,
                              builder: (context, _) {
                                final elapsed = Duration(
                                  milliseconds:
                                      (_controller.value *
                                              _Protocol.total.inMilliseconds)
                                          .round(),
                                );
                                final frame = _Frame.at(elapsed);
                                return Column(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    _GateHeader(appName: widget.args.appName),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: Gap.xxl,
                                      ),
                                      child: _BreathOrb(
                                        frame: frame,
                                        size: orbSize,
                                        reduceMotion:
                                            MediaQuery.disableAnimationsOf(
                                              context,
                                            ),
                                      ),
                                    ),
                                    AnimatedSwitcher(
                                      duration:
                                          MediaQuery.disableAnimationsOf(
                                            context,
                                          )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 320),
                                      switchInCurve: Curves.easeOutCubic,
                                      child: frame.phase == _Phase.complete
                                          ? _CompletionPanel(
                                              key: const ValueKey('complete'),
                                              busy: _leaving,
                                              onWalkAway: () =>
                                                  _finish(walkedAway: true),
                                              onContinue: () =>
                                                  _finish(walkedAway: false),
                                            )
                                          : _Countdown(
                                              key: const ValueKey('running'),
                                              frame: frame,
                                              onWalkAway: _leaving
                                                  ? null
                                                  : () => _finish(
                                                      walkedAway: true,
                                                    ),
                                            ),
                                    ),
                                    if (_error != null)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          top: Gap.md,
                                        ),
                                        child: Text(
                                          _error!,
                                          style: TextStyle(color: cs.error),
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GateHeader extends StatelessWidget {
  const _GateHeader({required this.appName});

  final String appName;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Gap.md,
            vertical: Gap.sm,
          ),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(Radii.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shield_rounded, size: 18, color: cs.primary),
              const SizedBox(width: Gap.sm),
              Flexible(
                child: Text(
                  context.tr("A moment to reset"),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.lg),
        Text(
          context.tr("You reached for {0}", [appName]),
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Gap.xs),
        Text(
          context.tr("Follow the circle. Breathe gently, at your own pace."),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: cs.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _BreathOrb extends StatelessWidget {
  const _BreathOrb({
    required this.frame,
    required this.size,
    required this.reduceMotion,
  });

  final bool reduceMotion;

  final _Frame frame;

  /// Edge of the square the orb and its progress ring live in.
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = switch (frame.phase) {
      _Phase.hold => cs.secondary,
      _Phase.complete => cs.tertiary,
      _ => cs.primary,
    };
    final orb = size * 0.74;
    final instructionSize = (size * 0.095).clamp(18.0, 28.0);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _ProgressRingPainter(
              progress: reduceMotion
                  ? (frame.progress * 57).floor() / 57
                  : frame.progress,
              color: color,
              track: cs.surfaceContainerHighest,
            ),
          ),
          // A flat tonal disc rather than a glowing sphere: the phase colour
          // already carries the state, and a bloom behind it would be the only
          // decoration on an otherwise quiet screen.
          ExcludeSemantics(
            child: Transform.scale(
              scale: reduceMotion ? 0.88 : frame.scale,
              child: AnimatedContainer(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                width: orb,
                height: orb,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.16),
                  border: Border.all(
                    color: color.withValues(alpha: 0.55),
                    width: 1.4,
                  ),
                ),
              ),
            ),
          ),
          // The instruction sits in its own non-scaling layer: the type has to
          // stay put while the circle breathes around it, or reading it becomes
          // part of the effort.
          Semantics(
            liveRegion: true,
            label: frame.phase == _Phase.complete
                ? context.tr("Session complete.")
                : context.tr("{0}. Cycle {1} of {2}.", [
                    context.tr(frame.phase.instruction),
                    frame.cycle,
                    _Protocol.cycles,
                  ]),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.all(Gap.lg),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.tr(frame.phase.instruction),
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontSize: instructionSize),
                      ),
                      if (frame.phase != _Phase.complete)
                        Text(
                          '${frame.phaseSeconds}',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                color: cs.onSurfaceVariant,
                              ),
                        ),
                      const SizedBox(height: Gap.xs),
                      Text(
                        context.tr("Breath {0} / {1}", [
                          frame.cycle,
                          _Protocol.cycles,
                        ]),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  const _ProgressRingPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 6;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = track;

    canvas.drawCircle(center, radius, stroke);
    if (progress <= 0) return;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      stroke..color = color,
    );
  }

  @override
  bool shouldRepaint(_ProgressRingPainter old) =>
      old.progress != progress || old.color != color || old.track != track;
}

class _Countdown extends StatelessWidget {
  const _Countdown({super.key, required this.frame, this.onWalkAway});
  final VoidCallback? onWalkAway;

  final _Frame frame;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final remaining = frame.remaining;
    final label =
        '${remaining.inMinutes}:'
        '${(remaining.inSeconds % 60).toString().padLeft(2, '0')}';

    return Column(
      children: [
        Semantics(
          label: context.tr("{0} seconds left", [remaining.inSeconds]),
          child: ExcludeSemantics(
            child: Text(
              label,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: cs.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: Gap.xs),
        Text(
          context.tr("left in this session"),
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(height: Gap.lg),
        Text(
          context.tr("In 4 · Hold 7 · Out 8"),
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: Gap.sm),
        Text(
          context.tr(
            "Stay comfortable. Let your breath return to normal if you feel lightheaded.",
          ),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: cs.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Gap.md),
        TextButton.icon(
          onPressed: onWalkAway,
          icon: const Icon(Icons.arrow_back_rounded),
          label: Text(context.tr("Keep the app closed")),
        ),
      ],
    );
  }
}

class _CompletionPanel extends StatelessWidget {
  const _CompletionPanel({
    super.key,
    required this.onWalkAway,
    required this.onContinue,
    this.busy = false,
  });

  final VoidCallback onWalkAway;
  final VoidCallback onContinue;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr("Nicely done."),
          style: Theme.of(context).textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Gap.xs),
        Text(
          context.tr(
            "You made room for a choice. What would you like to do next?",
          ),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: cs.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: Gap.xl),
        _GateButton(
          label: context.tr("Go back"),
          icon: Icons.arrow_back_rounded,
          primary: true,
          onTap: busy ? null : onWalkAway,
        ),
        const SizedBox(height: Gap.md),
        _GateButton(
          label: context.tr("Continue anyway"),
          icon: Icons.arrow_forward_rounded,
          primary: false,
          onTap: busy ? null : onContinue,
        ),
      ],
    );
  }
}

/// Primary and quiet variants of the gate's action. The "continue" option is
/// deliberately quieter — it should be reachable without being inviting.
class _GateButton extends StatelessWidget {
  const _GateButton({
    required this.label,
    required this.icon,
    required this.primary,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool primary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (primary) {
      return FilledButton.icon(
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(label),
      );
    }
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label),
    );
  }
}
