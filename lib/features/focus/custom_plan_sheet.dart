import '../../core/localization/app_strings.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/app_theme.dart';
import '../../core/models/study.dart';
import '../../core/utils/format.dart';
import '../../shared/widgets/form_controls.dart';
import '../../shared/widgets/sheet_chrome.dart';

/// Opens the sheet that sets a study goal and a focus-block length.
///
/// Returns the plan the user settled on, or null if they backed out. The
/// caller applies it — this sheet only decides the numbers.
///
/// Two sliders and a running summary, rather than five fields: the breaks and
/// the number of blocks are consequences of the two numbers that are actually
/// a matter of preference, and showing the consequence while the slider moves
/// is what lets the user see that a 4-hour goal at 50 minutes is five blocks,
/// not four and a bit.
Future<CustomPlan?> showCustomPlanSheet(
  BuildContext context, {
  CustomPlan? initial,
}) {
  return showModalBottomSheet<CustomPlan>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _CustomPlanSheet(initial: initial),
  );
}

class _CustomPlanSheet extends ConsumerStatefulWidget {
  const _CustomPlanSheet({this.initial});
  final CustomPlan? initial;

  @override
  ConsumerState<_CustomPlanSheet> createState() => _CustomPlanSheetState();
}

class _CustomPlanSheetState extends ConsumerState<_CustomPlanSheet> {
  /// Seeded from the plan already in use, so opening the sheet to adjust one
  /// number does not silently reset the other.
  late int _goal = widget.initial?.goalMinutes ?? 4 * 60;
  late int _focus = widget.initial?.focusMinutes ?? 50;
  late bool _random = widget.initial?.isRandomFocus ?? false;
  late RangeValues _range = RangeValues(
    (widget.initial?.randomMinMinutes ?? 20).toDouble(),
    (widget.initial?.randomMaxMinutes ?? 50).toDouble(),
  );
  late bool _customBreaks =
      widget.initial?.shortBreakMinutes != null ||
      widget.initial?.longBreakMinutes != null ||
      widget.initial?.segments != null;
  late int? _shortBreak = widget.initial?.shortBreakMinutes;
  late int? _longBreak = widget.initial?.longBreakMinutes;
  late int? _segments = widget.initial?.segments;
  late final String _id =
      widget.initial?.id ??
      DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  late final _name = TextEditingController(
    text: widget.initial?.name ?? tr("Custom"),
  );

  CustomPlan get _plan => CustomPlan(
    id: _id,
    name: _name.text.trim(),
    goalMinutes: _goal,
    focusMinutes: _random ? ((_range.start + _range.end) / 2).round() : _focus,
    randomMinMinutes: _random ? _range.start.round() : null,
    randomMaxMinutes: _random ? _range.end.round() : null,
    shortBreakMinutes: _customBreaks ? _shortBreak : null,
    longBreakMinutes: _customBreaks ? _longBreak : null,
    segments: _customBreaks ? _segments : null,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final plan = _plan;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        Gap.lg,
        Gap.lg,
        Gap.lg,
        Gap.lg +
            MediaQuery.paddingOf(context).bottom +
            MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SheetSurface(
        borderRadius: BorderRadius.circular(Radii.hero),
        padding: const EdgeInsets.all(Gap.lg),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHandle(),
              const SizedBox(height: Gap.lg),
              Text(
                context.tr("Your own plan"),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: Gap.xs),
              Text(
                context.tr(
                  "Set how long you mean to study and how long a block runs. The breaks and the number of blocks follow from those two.",
                ),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: Gap.lg),
              TextField(
                controller: _name,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: context.tr("Plan name"),
                  hintText: context.tr("e.g. Exam revision"),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Gap.md),
              _NumberSlider(
                label: context.tr("Study goal"),
                value: _goal,
                min: CustomPlan.minGoal,
                max: CustomPlan.maxGoal,
                step: 15,
                readout: formatMinutes(_goal),
                onChanged: (v) => setState(() => _goal = v),
              ),
              const SizedBox(height: Gap.md),
              Row(
                children: [
                  Expanded(child: Text(context.tr("Random focus length"))),
                  Switch.adaptive(
                    value: _random,
                    onChanged: (value) => setState(() => _random = value),
                  ),
                ],
              ),
              if (_random)
                Text(
                  context.tr(
                    "Each block picks a time in your range. The countdown stays hidden.",
                  ),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              if (_random) ...[
                Text(
                  context.tr("Focus range: {0}–{1} min", [
                    _range.start.round(),
                    _range.end.round(),
                  ]),
                ),
                RangeSlider(
                  values: _range,
                  min: CustomPlan.minFocus.toDouble(),
                  max: CustomPlan.maxFocus.toDouble(),
                  divisions: (CustomPlan.maxFocus - CustomPlan.minFocus) ~/ 5,
                  labels: RangeLabels(
                    context.tr("{0}m", [_range.start.round()]),
                    context.tr("{0}m", [_range.end.round()]),
                  ),
                  onChanged: (range) {
                    if (range.end - range.start >= 5) {
                      setState(() => _range = range);
                    }
                  },
                ),
              ] else
                _NumberSlider(
                  label: context.tr("Focus block"),
                  value: _focus,
                  min: CustomPlan.minFocus,
                  max: CustomPlan.maxFocus,
                  step: 5,
                  readout: context.tr("{0}m", [_focus]),
                  onChanged: (v) => setState(() => _focus = v),
                ),
              const SizedBox(height: Gap.sm),
              InkWell(
                borderRadius: BorderRadius.circular(Radii.item),
                onTap: () => setState(() {
                  _customBreaks = !_customBreaks;
                  if (_customBreaks) {
                    _shortBreak ??= plan.shortBreak;
                    _longBreak ??= plan.longBreak;
                    _segments ??= plan.cadence;
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Gap.sm),
                  child: Row(
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 20,
                        color: _customBreaks ? cs.primary : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: Gap.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(context.tr("Custom breaks & cycles")),
                            Text(
                              _customBreaks
                                  ? context.tr(
                                      "Set your own break lengths and cycle count.",
                                    )
                                  : context.tr(
                                      "Auto ({0}m / {1}m · every {2} blocks)",
                                      [
                                        plan.shortBreak,
                                        plan.longBreak,
                                        plan.cadence,
                                      ],
                                    ),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        _customBreaks
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: cs.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              if (_customBreaks) ...[
                const SizedBox(height: Gap.sm),
                _NumberSlider(
                  label: context.tr("Short break"),
                  value: plan.shortBreak,
                  min: CustomPlan.minBreak,
                  max: CustomPlan.maxBreak,
                  step: 1,
                  readout: context.tr("{0}m", [plan.shortBreak]),
                  onChanged: (v) => setState(() => _shortBreak = v),
                ),
                _NumberSlider(
                  label: context.tr("Long break"),
                  value: plan.longBreak,
                  min: CustomPlan.minLongBreak,
                  max: CustomPlan.maxLongBreak,
                  step: 1,
                  readout: context.tr("{0}m", [plan.longBreak]),
                  onChanged: (v) => setState(() => _longBreak = v),
                ),
                _NumberSlider(
                  label: context.tr("Blocks before long break"),
                  value: plan.cadence,
                  min: CustomPlan.minSegments,
                  max: CustomPlan.maxSegments,
                  step: 1,
                  readout: '${plan.cadence}',
                  onChanged: (v) => setState(() => _segments = v),
                ),
              ],
              const SizedBox(height: Gap.lg),
              _PlanSummary(plan: plan),
              const SizedBox(height: Gap.lg),
              PrimaryAction(
                label: context.tr("Use this plan"),
                enabled: _name.text.trim().isNotEmpty,
                icon: Icons.check_rounded,
                onTap: () => Navigator.of(context).pop(plan),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One labelled slider with its value at the end of the label row.
///
/// The value is written out rather than left to the slider's own bubble: the
/// two sliders move together — a block length changes how many blocks the goal
/// takes — and a readout that only appears under the thumb makes the user
/// chase it to see the effect.
class _NumberSlider extends StatelessWidget {
  const _NumberSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.readout,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final String readout;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final divisions = (max - min) ~/ step;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
            Text(
              readout,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        Slider(
          value: value.toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: divisions,
          label: readout,
          onChanged: (v) => onChanged(v.round()),
        ),
      ],
    );
  }
}

/// What the two numbers add up to, spelled out.
class _PlanSummary extends StatelessWidget {
  const _PlanSummary({required this.plan});

  final CustomPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final lines = <(IconData, String)>[
      (
        Icons.timer_outlined,
        plan.isRandomFocus
            ? context.tr("{0}–{1}m focus blocks", [
                plan.randomMinMinutes,
                plan.randomMaxMinutes,
              ])
            : context.tr("{0} focus {1} of {2}m", [
                plan.blocks,
                plan.blocks == 1 ? 'block' : 'blocks',
                plan.focusMinutes,
              ]),
      ),
      (
        Icons.coffee_outlined,
        context.tr("{0}m break between them", [plan.shortBreak]),
      ),
      (
        Icons.self_improvement_rounded,
        context.tr("{0}m long break every {1} blocks", [
          plan.longBreak,
          plan.cadence,
        ]),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.item),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) const SizedBox(height: Gap.sm),
            Row(
              children: [
                Icon(lines[i].$1, size: 15, color: cs.onSurfaceVariant),
                const SizedBox(width: Gap.sm),
                Expanded(
                  child: Text(
                    lines[i].$2,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: Gap.md),
          // The goal is rounded up to whole blocks, so the plan usually runs a
          // few minutes past it. Saying so is the difference between a plan
          // the user can trust and one that looks like it cannot add up.
          Text(
            plan.isRandomFocus
                ? context.tr(
                    "{0} study goal · Actual time is saved after each block",
                    [formatMinutes(plan.goalMinutes)],
                  )
                : context.tr("{0} of focus in total", [
                    formatMinutes(plan.plannedMinutes),
                  ]),
            style: theme.textTheme.titleSmall?.copyWith(color: cs.primary),
          ),
        ],
      ),
    );
  }
}
