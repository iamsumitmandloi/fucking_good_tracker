import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/metrics.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../viewer_cubit.dart';
import '../widgets/charts.dart';
import '../widgets/period_bar.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';

final _stepFmt = NumberFormat.decimalPattern('en_IN');

String _fmtSteps(double v) => _stepFmt.format(v.round());
String _fmtStepsK(double v) => '${(v / 1000).toStringAsFixed(0)}k';

class BodyScreen extends StatelessWidget {
  const BodyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded || s.view == null) return const SizedBox.shrink();
    final v = s.view!;
    final m = v.metrics;
    final prev = v.previous;
    final body = v.body;

    final stepsDays = m.steps.whereType<double>().length;
    final wHave = m.weight.values.whereType<double>().toList();
    final lastKg = wHave.isEmpty ? null : wHave.last;
    final minKg = wHave.isEmpty ? null : wHave.reduce((a, b) => a < b ? a : b);
    final maxKg = wHave.isEmpty ? null : wHave.reduce((a, b) => a > b ? a : b);

    final cards = [
      MetricKpiCard(
        dotColor: context.colors.textSoft,
        label: 'Steps',
        value: m.stepsAvg == null ? dash : _fmtSteps(m.stepsAvg!),
        unit: m.stepsAvg == null ? '' : ' a day',
        subline:
            periodDeltaText(
              now: m.stepsAvg,
              prev: prev?.stepsAvg,
              kind: v.period.kind,
              format: _fmtSteps,
            ) ??
            (stepsDays == 0 ? 'Not logged' : '$stepsDays days logged'),
      ),
      MetricKpiCard(
        label: 'Weight',
        value: lastKg == null ? dash : trimNum(lastKg, digits: 1),
        unit: lastKg == null ? '' : ' kg',
        subline: wHave.isEmpty
            ? 'no readings'
            : '${trimNum(minKg, digits: 1)}–${trimNum(maxKg, digits: 1)} kg · ${wHave.length} readings',
      ),
      MetricKpiCard(
        label: 'Water',
        value: body.waterAvgMl == null ? dash : '${body.waterAvgMl!.round()}',
        unit: ' ml a day',
        subline: body.waterDays == 0
            ? 'not logged yet'
            : '${body.waterDays} days logged',
      ),
      MetricKpiCard(
        label: 'Breakfast protein',
        value: body.proteinAvgG == null ? dash : trimNum(body.proteinAvgG),
        unit: ' g',
        subline:
            '${body.proteinDays == 0 ? 'not logged yet' : '${body.proteinDays} days logged'} · '
            '${s.settings.proteinTargetG == null ? 'target not set' : 'target ${s.settings.proteinTargetG} g'}',
      ),
    ];

    return ViewerPage(
      children: [
        const TitleRow(title: 'Body'),
        const PeriodBar(),
        ResponsiveKpiRow(cards: cards),
        ResponsiveSplit(
          left: _stepsCard(context, s, v),
          right: _weightCard(context, s, v, wHave),
        ),
        _coverageCard(context, m),
        _exerciseCard(context, body),
      ],
    );
  }

  Widget _stepsCard(BuildContext context, ViewerState s, PeriodView v) {
    final m = v.metrics;
    final stepsColor = context.colors.textSoft;
    if (v.period.kind == PeriodKind.year) {
      final months = s.yearMonths ?? const [];
      return VCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CardHead('Steps', note: 'average a day · — = not logged'),
            const SizedBox(height: 8),
            MonthBars(
              values: [for (final wm in months) wm?.stepsAvg],
              color: stepsColor,
              format: _fmtStepsK,
            ),
          ],
        ),
      );
    }

    final days = v.period.kind == PeriodKind.week ? v.period.days : m.days;
    final byDay = <String, double?>{
      for (var i = 0; i < m.days.length; i++) m.days[i]: m.steps[i],
    };
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead(
            'Steps',
            note: 'highest reading each day · — = not logged',
          ),
          const SizedBox(height: 8),
          if (days.isEmpty || m.stepsAvg == null)
            const NotLogged('No steps logged in this period.')
          else
            DailyBars(
              days: days,
              values: [for (final d in days) byDay[d]],
              color: stepsColor,
              format: _fmtStepsK,
            ),
        ],
      ),
    );
  }

  Widget _weightCard(
    BuildContext context,
    ViewerState s,
    PeriodView v,
    List<double> wHave,
  ) {
    final m = v.metrics;
    if (v.period.kind == PeriodKind.year) {
      final months = s.yearMonths ?? const [];
      return VCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CardHead('Weight', note: 'kg monthly avg'),
            const SizedBox(height: 8),
            MonthBars(
              values: [for (final wm in months) wm?.weight.avg],
              color: context.colors.textSoft,
            ),
          ],
        ),
      );
    }
    final summary = wHave.length > 1
        ? ((wHave.last - wHave.first).abs() < 0.3
              ? 'Flat so far.'
              : (wHave.last < wHave.first
                    ? 'Down ${trimNum(wHave.first - wHave.last, digits: 1)} kg.'
                    : 'Up ${trimNum(wHave.last - wHave.first, digits: 1)} kg.'))
        : 'Not enough readings.';
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Weight', note: 'kg · gaps = no reading'),
          const SizedBox(height: 12),
          if (wHave.isEmpty)
            const NotLogged('No weight readings in this period.')
          else ...[
            WeightDots(week: m.weight),
            const SizedBox(height: 10),
            Sentence(
              summary,
              wHave.length > 1
                  ? ' ${trimNum(wHave.first, digits: 1)} → ${trimNum(wHave.last, digits: 1)} kg.'
                  : '',
            ),
          ],
        ],
      ),
    );
  }

  Widget _coverageCard(BuildContext context, WeekMetrics m) {
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            "What's logged",
            note: m.days.isEmpty
                ? 'no days logged'
                : '${m.days.length} days · gaps are missing, never 0',
          ),
          const SizedBox(height: 8),
          if (m.days.isEmpty)
            const NotLogged('Nothing tracked in this period yet.')
          else
            for (final r in m.coverage)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(
                        r.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: small(context, size: 12),
                      ),
                    ),
                    Expanded(
                      child: Row(
                        children: [
                          for (var i = 0; i < r.cells.length; i++) ...[
                            if (i > 0)
                              SizedBox(width: r.cells.length > 14 ? 1 : 3),
                            Expanded(
                              child: Container(
                                height: r.cells.length > 14 ? 12 : 16,
                                decoration: BoxDecoration(
                                  color: switch (r.cells[i]) {
                                    Coverage.logged => context.colors.textSoft,
                                    Coverage.partial =>
                                      context.colors.textMuted,
                                    Coverage.missing => context.series.missing,
                                  },
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 56,
                      child: Text(
                        r.note,
                        textAlign: TextAlign.right,
                        style: small(context, dim: true, size: 11),
                      ),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 4),
          Text(
            'Water and breakfast protein stay visible as "not logged" until you start logging them.',
            style: small(context, dim: true, size: 11),
          ),
        ],
      ),
    );
  }

  Widget _exerciseCard(BuildContext context, BodyPeriodBreakdown body) {
    final c = context.colors;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead('Exercise', note: '${body.exercises.length} sessions'),
          const SizedBox(height: 8),
          if (body.exercises.isEmpty)
            const NotLogged('No exercise logged in this period.')
          else
            for (var i = 0; i < body.exercises.length; i++) ...[
              if (i > 0) Divider(height: 10, color: c.divider),
              Row(
                children: [
                  SizedBox(
                    width: 60,
                    child: Text(
                      dayShort(parseDate(body.exercises[i].date)!),
                      style: small(context, dim: true, size: 11),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      body.exercises[i].label,
                      style: context.text.caption.copyWith(color: c.text),
                    ),
                  ),
                  if (body.exercises[i].time != null)
                    Text(
                      body.exercises[i].time!,
                      style: small(context, dim: true, size: 11),
                    ),
                ],
              ),
            ],
        ],
      ),
    );
  }
}
