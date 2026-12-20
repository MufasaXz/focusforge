import '../../../core/providers/todo_providers.dart';
import '../../../core/providers/rate_prompt_providers.dart';
import '../../dashboard/study_insights.dart';
import '../../dashboard/widgets/daily_goal_sheet.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/shell/app_shell.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/providers/study_providers.dart';
import '../../../core/services/local_store.dart';
import '../assistant_memory.dart';
import '../brain/assistant_brain.dart';
import '../brain/assistant_models.dart';
import '../brain/study_snapshot.dart';
import '../mascot/mascot.dart';
import '../mascot/mascot_life.dart';
import '../mascot/mascot_painter.dart';
import '../mascot/mascot_rig.dart';
import '../nudges/pip_nudges.dart';

/// Pip on the home screen, standing on the navigation pill.
///
/// Short observations are spaced across active Home visits. Focus and
/// quiet mode silence them. A finger still guides Pip’s gaze.
class PipDock extends ConsumerStatefulWidget {
  const PipDock({super.key, required this.child});

  /// The home screen Pip stands over.
  final Widget child;

  /// Pip's width on the home screen.
  static const double width = 58;

  /// Extra scroll room so the last card can rise above Pip.
  static const double clearance = 72;

  @override
  ConsumerState<PipDock> createState() => _PipDockState();
}

class _PipDockState extends ConsumerState<PipDock> with WidgetsBindingObserver {
  static const _thinkAfter = Duration(seconds: 36);
  static const _tipCooldown = Duration(minutes: 17);
  static const _greetAfterAway = Duration(minutes: 20);

  final _rig = MascotRig();
  late final _life = MascotLife(_rig);
  final _brain = const AssistantBrain();
  final _mascotKey = GlobalKey();
  final _timers = <Timer>{};
  Timer? _idle;
  Timer? _bubbleTimer;
  Timer? _gazeRelease;

  BuddyPrompt? _bubble;
  bool _typing = false;
  bool _entered = false;
  bool _active = false;
  bool _foreground = true;
  Timer? _tipTimer;
  int _rests = 0;
  DateTime _lastGaze = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _entered = true);
      _after(const Duration(milliseconds: 450), _hello);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _setActive(TickerMode.valuesOf(context).enabled && _foreground);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      unawaited(
        ref.read(assistantMemoryProvider.notifier).markSeen(DateTime.now()),
      );
    }
    if (mounted) {
      _setActive(TickerMode.valuesOf(context).enabled && _foreground);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final timer in _timers) {
      timer.cancel();
    }
    _idle?.cancel();
    _bubbleTimer?.cancel();
    _gazeRelease?.cancel();
    _tipTimer?.cancel();
    _life.dispose();
    _rig.dispose();
    super.dispose();
  }

  /// Runs [action] after [delay], unless Pip has gone by then.
  void _after(Duration delay, void Function() action) {
    late final Timer timer;
    timer = Timer(delay, () {
      _timers.remove(timer);
      if (mounted) action();
    });
    _timers.add(timer);
  }

  void _setActive(bool active) {
    if (_active == active) return;
    _active = active;
    _tipTimer?.cancel();
    if (active) {
      _tipTimer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => _maybeTip(),
      );
      _life.start();
      _restartIdle();
      _scheduleTodoUpdate();
    } else {
      _rests++;
      _life.stop();
      _idle?.cancel();
      _gazeRelease?.cancel();
      _life.holdGaze = false;
      _rig.thinking = false;
      _hideBubble();
    }
  }

  // -- Hello and tips ---------------------------------------------------------

  void _hello() {
    if (!_active) return;
    if (ref.read(assistantGreetedProvider)) {
      _rig.blink();
      return;
    }
    ref.read(assistantGreetedProvider.notifier).state = true;
    final s = StudySnapshot.capture(ref.read);
    final seen = s.memory.lastSeen;
    _rig.wave();
    final coachPending =
        !(ref.read(localStoreProvider).getBool(StoreKeys.coachSeen) ?? false);
    final away = seen == null ? null : s.now.difference(seen);
    final greet =
        !_quiet(s) &&
        !coachPending &&
        (s.memory.lastTipAt == null ||
            s.now.difference(s.memory.lastTipAt!) >= _tipCooldown) &&
        (away == null || away >= _greetAfterAway);
    unawaited(_speakHello(s, greet: greet));
    unawaited(ref.read(assistantMemoryProvider.notifier).markSeen(s.now));
    unawaited(ref.read(assistantMemoryProvider.notifier).pruneReminders(s.now));
    // The first place Pip sees, or a slip down the board, becomes the mark a
    // climb is measured from. A climb keeps the old mark until Pip cheers it.
    final rank = s.boardRank;
    final last = s.memory.lastRank;
    if (rank != null && (last == null || rank >= last)) {
      unawaited(ref.read(assistantMemoryProvider.notifier).setLastRank(rank));
    }
  }

  /// A reminder that is due goes first when the phone will not show it as a
  /// notification; otherwise the greeting, when one is wanted.
  Future<void> _speakHello(StudySnapshot s, {required bool greet}) async {
    final due = _quiet(s) ? null : PipReminders.dueOnHome(s);
    if (due != null && !await _canNotify()) {
      if (!mounted) return;
      unawaited(
        ref.read(assistantMemoryProvider.notifier).markHomeReminder(s.now),
      );
      _after(const Duration(milliseconds: 500), () => _show(due));
      return;
    }
    if (greet && mounted) {
      // Hellos take turns with what Pip has noticed, so each launch can
      // open with something different.
      final hello = _brain.greeting(s);
      unawaited(
        ref.read(assistantMemoryProvider.notifier).markHello(hello.copy.key),
      );
      // Greetings share the same cooldown as observations, including across
      // launches. Otherwise repeated app opens could bypass the quiet period.
      _after(const Duration(milliseconds: 500), () {
        if (!_active || _quiet(StudySnapshot.capture(ref.read))) return;
        _markThought(hello, s);
        _show(hello);
      });
    }
  }

  /// Remembers that Pip offered [tip], so the next thought waits its turn.
  void _markThought(BuddyPrompt tip, StudySnapshot s) {
    final memory = ref.read(assistantMemoryProvider.notifier);
    unawaited(memory.markTipShown(s.now, tip.copy.key));
    final rank = s.boardRank;
    if (rank != null && AssistantBrain.isClimb(tip)) {
      unawaited(memory.setLastRank(rank));
    }
  }

  Future<bool> _canNotify() => ref.read(pipNotificationAccessProvider).check();

  bool _quiet(StudySnapshot s) =>
      s.memory.quiet || ref.read(timerProvider).running;

  static const _discover = [
    BuddyPrompt(
      Copy('Tap This week to see your busiest study days.'),
      AssistantAction(Act.report),
      destination: PipDestination.insights,
    ),
    BuddyPrompt(
      Copy('Want a quick quiz on a topic you studied?'),
      AssistantAction(Act.coach, said: 'quiz me'),
    ),
    BuddyPrompt(
      Copy('Try “Maths 45 min” in To-dos. Tag Maths to track it.'),
      AssistantAction(Act.plan),
      destination: PipDestination.goals,
    ),
    BuddyPrompt(
      Copy('What did you learn today? Try explaining it from memory.'),
      AssistantAction(Act.coach, said: 'explain active recall'),
    ),
    BuddyPrompt(
      Copy('Open Month to find your longest study streak.'),
      AssistantAction(Act.report),
      destination: PipDestination.insights,
    ),
    BuddyPrompt(
      Copy('Want help planning your next study block?'),
      AssistantAction(Act.plan),
    ),
  ];

  bool get _canOffer =>
      mounted &&
      _active &&
      _bubble == null &&
      ModalRoute.isCurrentOf(context) != false &&
      !Navigator.of(context, rootNavigator: true).canPop();

  Future<void> _maybeTip() async {
    if (!_canOffer) return;
    final s = StudySnapshot.capture(ref.read);
    final last = s.memory.lastTipAt;
    if (_quiet(s) || (last != null && s.now.difference(last) < _tipCooldown)) {
      return;
    }
    final turn = s.memory.tipTurn;
    final tips = _brain.homeThoughts(s);
    if (tips.isEmpty) return;
    var tip = turn.isOdd
        ? _discover[(turn ~/ 2) % _discover.length]
        : AssistantBrain.inTurn(tips, turn ~/ 2, s.memory.lastSaid);
    if (s.hasHistory && turn % 24 == 6) {
      final service = ref.read(ratePromptServiceProvider);
      if (await service.shouldPrompt()) {
        if (!_canOffer ||
            _quiet(StudySnapshot.capture(ref.read)) ||
            ref.read(assistantMemoryProvider).tipTurn != turn) {
          return;
        }
        tip = const BuddyPrompt(
          Copy('How’s FocusForge? Leave a review on Google Play.'),
          AssistantAction(Act.help),
          destination: PipDestination.review,
        );
        unawaited(service.markDismissed());
      }
    } else if (s.hasHistory && turn % 24 == 14) {
      tip = const BuddyPrompt(
        Copy('Study with a friend? Share FocusForge with them.'),
        AssistantAction(Act.help),
        destination: PipDestination.share,
      );
    }
    if (!_canOffer) return;
    _markThought(tip, s);
    _show(tip);
  }

  Future<void> _follow(BuddyPrompt prompt) async {
    _hideBubble();
    switch (prompt.destination) {
      case PipDestination.chat:
        _open(prompt.action);
      case PipDestination.insights:
        openStudyInsights(context);
      case PipDestination.goals:
        await showDailyGoalSheet(context);
      case PipDestination.review:
        final opened = await ref
            .read(ratePromptServiceProvider)
            .markRatedAndOpenStore();
        if (!opened && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Google Play is unavailable.')),
          );
        }
      case PipDestination.share:
        try {
          await const MethodChannel('dev.focusforge/pip')
              .invokeMethod<void>('shareApp');
        } on Exception {
          await Clipboard.setData(
            const ClipboardData(
              text: 'https://play.google.com/store/apps/details?id=dev.focusforge.focusforge',
            ),
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Play Store link copied')),
            );
          }
        }
    }
  }

  void _show(BuddyPrompt prompt) {
    if (!_active || _rig.sleeping || _quiet(StudySnapshot.capture(ref.read))) {
      return;
    }
    _bubbleTimer?.cancel();
    final typing = !MediaQuery.disableAnimationsOf(context);
    setState(() {
      _bubble = prompt;
      _typing = typing;
    });
    _rig.presenting = true;
    if (prompt.happy) _rig.wiggle();
    if (typing) {
      _bubbleTimer = Timer(const Duration(milliseconds: 750), () {
        if (!mounted) return;
        setState(() => _typing = false);
        _rig.talk();
        _bubbleTimer = Timer(const Duration(milliseconds: 6500), _hideBubble);
      });
    } else {
      _bubbleTimer = Timer(const Duration(seconds: 8), _hideBubble);
    }
  }

  void _hideBubble() {
    _bubbleTimer?.cancel();
    _rig.presenting = false;
    if (_bubble == null || !mounted) return;
    setState(() => _bubble = null);
  }

  // -- Idle -------------------------------------------------------------------

  void _restartIdle() {
    _idle?.cancel();
    final rest = ++_rests;
    if (!_active) return;
    _idle = Timer(_thinkAfter, () {
      if (!mounted || !_active || ref.read(timerProvider).running) return;
      _rig.thinking = true;
      _after(const Duration(milliseconds: 1600), () {
        if (rest != _rests) return;
        _rig.thinking = false;
        _maybeTip();
      });
    });
  }

  void _poke() {
    _rig.thinking = false;
    _restartIdle();
  }

  void _lookToward(Offset global) {
    _gazeRelease?.cancel();
    final box = _mascotKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || _rig.sleeping) return;
    final now = DateTime.now();
    if (now.difference(_lastGaze) < const Duration(milliseconds: 60)) return;
    _lastGaze = now;
    final eye = box.localToGlobal(
      Offset(
        box.size.width * MascotPainter.eyeFraction.dx,
        box.size.height * MascotPainter.eyeFraction.dy,
      ),
    );
    final d = global - eye;
    final reach = math.max(d.distance, 140.0);
    _life.holdGaze = true;
    _rig.lookAt(d.dx / reach, d.dy / reach);
  }

  void _releaseGaze() {
    _gazeRelease?.cancel();
    _gazeRelease = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted || !_active) return;
      _life.holdGaze = false;
      if (!_rig.thinking) _rig.lookAhead();
    });
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) {
      _poke();
      _hideBubble();
    }
    return false;
  }

  // -- Opening the chat -------------------------------------------------------

  void _open([AssistantAction? action]) {
    unawaited(HapticFeedback.lightImpact());
    _hideBubble();
    _rig.standUp();
    _rig.nod();
    _after(const Duration(milliseconds: 180), () {
      context.push(AppRoutes.paths[AppRoutes.assistant]!, extra: action);
    });
  }

  // Keep only the latest milestone while the focus tab or the timer is
  // active. Resolve it again on Home so stale tasks or accounts cannot speak.
  StudyTodo? _pendingTodo;

  void _scheduleTodoUpdate() {
    final task = _pendingTodo;
    if (!_active || task == null) return;
    _after(const Duration(milliseconds: 500), () {
      if (!_active || task != _pendingTodo || ref.read(timerProvider).running) {
        return;
      }
      _pendingTodo = null;
      final progress = ref
          .read(todoProgressProvider)
          .where((e) => e.task == task)
          .firstOrNull;
      if (progress == null || task.done) return;
      final name = ref
          .read(subjectsProvider)
          .where((s) => s.id == task.subject)
          .firstOrNull
          ?.name;
      if (name == null) return;
      final line = progress.message;
      _show(
        BuddyPrompt(
          Copy.raw(
            line == null
                ? 'Today’s to-do looks interesting! Tag $name when you start.'
                : '$name · $line',
          ),
          const AssistantAction(Act.subjectStats),
          happy: true,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(timerProvider.select((timer) => timer.running), (old, running) {
      if (!running) _scheduleTodoUpdate();
    });
    ref.listen(todoProgressProvider, (old, next) {
      if (old == null || next.isEmpty) return;
      if (next.length > old.length && next.last.task.subject != null) {
        _pendingTodo = next.last.task;
      } else {
        for (final progress in next) {
          final before = old.where((e) => e.task == progress.task).firstOrNull;
          if (before == null || before.complete || progress.message == null) {
            continue;
          }
          if (progress.complete ||
              progress.minutes ~/ 30 > before.minutes ~/ 30) {
            _pendingTodo = progress.task;
            break;
          }
        }
      }
      _scheduleTodoUpdate();
    });
    final media = MediaQuery.of(context);
    final cs = Theme.of(context).colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final pill = media.size.width < AppShell.railBreakpoint;
    // The pill's top edge, measured up from the bottom of the page: the
    // shell reports the bar's whole height as bottom padding, and the bar
    // keeps 8 dp of air above the pill.
    final floor = pill
        ? math.max(media.padding.bottom - 8, 0.0)
        : media.padding.bottom + Gap.lg;
    const width = PipDock.width;
    final height = Mascot.heightFor(width);
    final belowFloor = height * (1 - MascotPainter.floorFraction);
    final right = pill ? 16.0 + 22 : Gap.xl;
    final bubble = _bubble;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _poke();
        _lookToward(event.position);
      },
      onPointerMove: (event) => _lookToward(event.position),
      onPointerUp: (_) => _releaseGaze(),
      onPointerCancel: (_) => _releaseGaze(),
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            widget.child,
            Positioned(
              right: right,
              bottom: floor - belowFloor,
              child: AnimatedSlide(
                offset: !_entered ? const Offset(0, 0.7) : Offset.zero,
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: _entered ? 1 : 0,
                  duration: reduce ? Duration.zero : Motion.base,
                  child: Semantics(
                    button: true,
                    label: context.tr(
                      '{0}, your study buddy. Opens the chat.',
                      [kBuddyName],
                    ),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _open,
                      child: SizedBox(
                        key: const ValueKey('pip-dock'),
                        width: math.max(width, 48),
                        height: height,
                        child: Mascot(key: _mascotKey, rig: _rig, width: width),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: right + width - 6,
              bottom: floor + height * 0.5,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.max(
                    120.0,
                    math.min(260.0, media.size.width - right - width - 32),
                  ),
                ),
                child: AnimatedSwitcher(
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
                  reverseDuration: reduce ? Duration.zero : Motion.quick,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      alignment: Alignment.bottomRight,
                      scale: Tween<double>(
                        begin: 0.86,
                        end: 1,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: bubble == null
                      ? const SizedBox.shrink()
                      : _SpeechBubble(
                          key: ValueKey(bubble.copy),
                          text: bubble.copy.of(context),
                          typing: _typing,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? cs.surfaceContainerHighest
                              : cs.surfaceContainerLowest,
                          onTap: () => _follow(bubble),
                          destination: bubble.destination,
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

/// What Pip is saying, with a tail toward Pip's head.
class _SpeechBubble extends StatelessWidget {
  const _SpeechBubble({
    super.key,
    required this.text,
    required this.typing,
    required this.destination,
    required this.color,
    required this.onTap,
  });

  final String text;
  final bool typing;
  final PipDestination destination;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = cs.primary;
    final (icon, label) = switch (destination) {
      PipDestination.chat => (Icons.auto_awesome_rounded, 'Pip'),
      PipDestination.insights => (Icons.bar_chart_rounded, 'Study insights'),
      PipDestination.goals => (Icons.check_circle_outline, 'To-dos'),
      PipDestination.review => (Icons.star_outline_rounded, 'Google Play'),
      PipDestination.share => (Icons.ios_share_rounded, 'Share app'),
    };
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.only(
        topLeft: Radius.circular(23),
        topRight: Radius.circular(18),
        bottomLeft: Radius.circular(18),
        bottomRight: Radius.circular(9),
      ),
    );
    return Semantics(
      button: true,
      label: context.tr('{0} says: {1}', [kBuddyName, text]),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: shape,
          shadows: [
            BoxShadow(
              color: cs.shadow.withValues(alpha: dark ? 0.4 : 0.12),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: color,
          shape: shape.copyWith(
            side: BorderSide(color: accent.withValues(alpha: .4)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  accent.withValues(alpha: dark ? .16 : .10),
                  accent.withValues(alpha: .015),
                ],
              ),
            ),
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: AnimatedSize(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.bottomRight,
                    child: typing
                        ? const TypingDots()
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(icon, size: 16, color: accent),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            color: accent,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 14,
                                    color: accent,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                text,
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: cs.onSurface,
                                      height: 1.32,
                                      fontWeight: FontWeight.w500,
                                    ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Three dots that rise in turn while Pip composes a line.
///
/// Shown only for as long as a line takes to arrive, so the loop always ends.
/// With reduce motion on, the dots sit still.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key, this.size = 7});

  final double size;

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox(
      height: widget.size * 3.4,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : widget.size * 0.6),
                child: Transform.translate(
                  offset: Offset(
                    0,
                    -widget.size *
                        0.7 *
                        math.max(
                          0,
                          math.sin(
                            2 * math.pi * (_controller.value - i * 0.16),
                          ),
                        ),
                  ),
                  child: Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.75),
                      shape: BoxShape.circle,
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
