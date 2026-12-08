import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/insights.dart';
import '../../../domain/viewer/metrics.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../viewer_cubit.dart';
import '../widgets/charts.dart';
import '../widgets/day_row.dart';
import '../widgets/period_bar.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';

enum _OverviewMetric { cigs, sleep, spend, steps }

final _stepFmt = NumberFormat.decimalPattern('en_IN');

String _fmtSteps(double v) => _stepFmt.format(v.round());

class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key});

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  _OverviewMetric _metric = _OverviewMetric.cigs;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded || s.view == null) return const SizedBox.shrink();
    final v = s.view!;
    final m = v.metrics;
    final prev = v.previous;
    final takeaways = weekTakeaways(m);

    final Widget answerCard;
    if (v.tracked.isEmpty) {
      answerCard = const VCard(
        radius: 14,
        child: NotLogged('Nothing logged in this period yet.'),
      );
    } else if (takeaways.isNotEmpty) {
      final first = takeaways.first;
      answerCard = VCard(
        radius: 14,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Sentence(first.lead, first.rest),
      );
    } else {
      answerCard = VCard(
        radius: 14,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Sentence(
          '${m.daysLogged} of ${v.tracked.length} days logged.',
          'Day-to-day ${rupees(m.burnAvg)}/day · Sleep ${m.sleepAvg == null ? dash : '${trimNum(m.sleepAvg)} h'}.',
        ),
      );
    }

    final cigsInBudget = [
      for (final x in m.cigs)
        if (x != null && x <= s.settings.cigBudget) x,
    ].length;

    final cards = [
      MetricKpiCard(
        dotColor: context.series.smoke,
        label: 'Smoking',
        value: trimNum(m.cigAvg),
        unit: m.cigAvg == null ? '' : ' a day',
        subline:
            periodDeltaText(
              now: m.cigAvg,
              prev: prev?.cigAvg,
              kind: v.period.kind,
              format: trimNum,
            ) ??
            (v.tracked.isEmpty
                ? 'Not logged'
                : '$cigsInBudget of ${v.tracked.length} days within budget'),
        bottom: UsualBand(
          range: v.usualCigs,
          value: m.cigAvg,
          unit: '',
          reference: s.settings.cigBudget.toDouble(),
          color: context.series.smoke,
        ),
      ),
      MetricKpiCard(
        dotColor: context.series.sleep,
        label: 'Night sleep',
        value: trimNum(m.sleepAvg),
        unit: m.sleepAvg == null ? '' : ' h',
        subline:
            periodDeltaText(
              now: m.sleepAvg,
              prev: prev?.sleepAvg,
              kind: v.period.kind,
              format: trimNum,
              unit: ' h',
            ) ??
            (m.sleepDays == 0 ? 'Not logged' : '${m.longNights} nights 7h+'),
        bottom: UsualBand(
          range: v.usualSleep,
          value: m.sleepAvg,
          unit: ' h',
          reference: 7,
          color: context.series.sleep,
        ),
      ),
      MetricKpiCard(
        dotColor: context.series.money,
        label: 'Day-to-day spend',
        value: rupees(m.burnAvg),
        unit: m.burnAvg == null ? '' : '/day',
        subline:
            periodDeltaText(
              now: m.burnAvg,
              prev: prev?.burnAvg,
              kind: v.period.kind,
              format: (x) => rupees(x),
            ) ??
            (m.dayToDayTotal == null
                ? 'Not logged'
                : '${rupees(m.dayToDayTotal)} in ${v.tracked.length} days'),
        bottom: UsualBand(
          range: v.usualBurn,
          value: m.burnAvg,
          unit: '',
          format: (x) => rupees(x),
          color: context.series.money,
        ),
      ),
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
            (m.steps.whereType<double>().isEmpty
                ? 'Not logged'
                : '${m.steps.whereType<double>().length} days logged'),
        bottom: UsualBand(
          range: v.usualSteps,
          value: m.stepsAvg,
          unit: '',
          format: _fmtSteps,
          color: context.colors.textSoft,
        ),
      ),
    ];

    return ViewerPage(
      children: [
        const TitleRow(title: 'Overview'),
        const PeriodBar(),
        answerCard,
        ResponsiveKpiRow(cards: cards),
        ResponsiveSplit(
          leftFlex: 3,
          rightFlex: 2,
          left: _mainPane(context, s, v),
          right: _insightsCard(context, s, v),
        ),
      ],
    );
  }

  Widget _mainPane(BuildContext context, ViewerState s, PeriodView v) {
    final m = v.metrics;
    switch (v.period.kind) {
      case PeriodKind.week:
        final byDay = <String, int>{
          for (var i = 0; i < m.days.length; i++) m.days[i]: i,
        };
        return VCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead('Day by day', note: 'tap a day to open it'),
              const SizedBox(height: 6),
              const DayRowAxis(),
              for (final date in v.period.days)
                () {
                  final idx = byDay[date];
                  final note = idx != null
                      ? null
                      : (s.firstDate == null || date.compareTo(s.firstDate!) < 0
                            ? 'Before tracking began'
                            : 'Not yet');
                  return DayRow(
                    date: date,
                    events: s.events,
                    cigs: idx == null ? null : m.cigs[idx],
                    timed: idx == null ? null : m.cigsTimed[idx],
                    spend: idx == null ? null : m.dayToDay[idx],
                    outsideNote: note,
                    onTap: idx == null
                        ? null
                        : () {
                            context.read<ViewerCubit>().showDay(date);
                            context.go('/day');
                          },
                  );
                }(),
            ],
          ),
        );
      case PeriodKind.month:
        final metricInfo = _metricSeries(context, v);
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead('Every day this month', note: 'tap a day'),
              const SizedBox(height: 8),
              _chipRow(),
              const SizedBox(height: 10),
              CalendarHeatmap(
                month: v.period,
                values: metricInfo.byDate,
                color: metricInfo.color,
                firstDate: s.firstDate,
                today: s.today,
                format: metricInfo.cellFormat,
                onDay: (d) {
                  context.read<ViewerCubit>().showDay(d);
                  context.go('/day');
                },
              ),
              const SizedBox(height: 8),
              Text(
                metricInfo.legend,
                style: small(context, dim: true, size: 11),
              ),
            ],
          ),
        );
      case PeriodKind.year:
        final year = parseDate(v.period.start)!.year;
        final months = s.yearMonths ?? const [];
        final metricInfo = _metricSeries(context, v, yearMonths: months);
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead('Month by month', note: '— = no data'),
              const SizedBox(height: 8),
              _chipRow(),
              const SizedBox(height: 10),
              MonthBars(
                values: metricInfo.monthAvgs,
                color: metricInfo.color,
                budget: _metric == _OverviewMetric.cigs
                    ? s.settings.cigBudget.toDouble()
                    : null,
                budgetLabel: _metric == _OverviewMetric.cigs
                    ? 'budget ${s.settings.cigBudget}'
                    : null,
                format: metricInfo.cellFormat,
              ),
              const SizedBox(height: 12),
              YearSquares(
                year: year,
                values: metricInfo.allByDate,
                color: metricInfo.color,
                firstDate: s.firstDate,
                today: s.today,
              ),
            ],
          ),
        );
    }
  }

  Widget _chipRow() => MetricChips<_OverviewMetric>(
    items: const [
      (value: _OverviewMetric.cigs, label: 'Cigarettes', keyId: 'cigs'),
      (value: _OverviewMetric.sleep, label: 'Sleep', keyId: 'sleep'),
      (value: _OverviewMetric.spend, label: 'Spend', keyId: 'spend'),
      (value: _OverviewMetric.steps, label: 'Steps', keyId: 'steps'),
    ],
    selected: _metric,
    onSelected: (v) => setState(() => _metric = v),
  );

  ({
    Color color,
    Map<String, double?> byDate,
    Map<String, double?> allByDate,
    List<double?> monthAvgs,
    String Function(double) cellFormat,
    String legend,
  })
  _metricSeries(
    BuildContext context,
    PeriodView v, {
    List<WeekMetrics?>? yearMonths,
  }) {
    final m = v.metrics;
    final byDate = <String, double?>{};
    for (var i = 0; i < m.days.length; i++) {
      byDate[m.days[i]] = switch (_metric) {
        _OverviewMetric.cigs => m.cigs[i],
        _OverviewMetric.sleep => m.sleep[i],
        _OverviewMetric.spend => m.dayToDay[i],
        _OverviewMetric.steps => m.steps[i],
      };
    }

    final months = yearMonths ?? const [];
    final allByDate = <String, double?>{};
    final monthAvgs = <double?>[];
    for (final wm in months) {
      if (wm == null) {
        monthAvgs.add(null);
        continue;
      }
      monthAvgs.add(switch (_metric) {
        _OverviewMetric.cigs => wm.cigAvg,
        _OverviewMetric.sleep => wm.sleepAvg,
        _OverviewMetric.spend => wm.burnAvg,
        _OverviewMetric.steps => wm.stepsAvg,
      });
      for (var i = 0; i < wm.days.length; i++) {
        allByDate[wm.days[i]] = switch (_metric) {
          _OverviewMetric.cigs => wm.cigs[i],
          _OverviewMetric.sleep => wm.sleep[i],
          _OverviewMetric.spend => wm.dayToDay[i],
          _OverviewMetric.steps => wm.steps[i],
        };
      }
    }

    return switch (_metric) {
      _OverviewMetric.cigs => (
        color: context.series.smoke,
        byDate: byDate,
        allByDate: allByDate,
        monthAvgs: monthAvgs,
        cellFormat: trimNum,
        legend: 'Number = cigarettes · shaded missing = not logged',
      ),
      _OverviewMetric.sleep => (
        color: context.series.sleep,
        byDate: byDate,
        allByDate: allByDate,
        monthAvgs: monthAvgs,
        cellFormat: trimNum,
        legend: 'Hours slept · dark = before tracking',
      ),
      _OverviewMetric.spend => (
        color: context.series.money,
        byDate: byDate,
        allByDate: allByDate,
        monthAvgs: monthAvgs,
        cellFormat: rupeesCompact,
        legend: '₹ day-to-day spend · bills and transfers kept out',
      ),
      _OverviewMetric.steps => (
        color: context.colors.textSoft,
        byDate: byDate,
        allByDate: allByDate,
        monthAvgs: monthAvgs,
        cellFormat: (x) => '${(x / 1000).toStringAsFixed(0)}k',
        legend: 'Highest steps logged each day',
      ),
    };
  }

  Widget _insightsCard(BuildContext context, ViewerState s, PeriodView v) {
    final cards = periodInsightCards(s.events, v);
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            'What stood out',
            note: v.patternFallback
                ? 'Using the last ${v.patternDays.length} days'
                : '${v.patternDays.length} days',
          ),
          const SizedBox(height: 8),
          if (cards.isEmpty)
            const NotLogged('Nothing stands out in this period yet.')
          else
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) Divider(height: 16, color: context.colors.divider),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      cards[i].title,
                      style: context.text.label.copyWith(fontSize: 13.5),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConfidenceDots(cards[i].confidence),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                cards[i].body,
                style: small(context, size: 12).copyWith(height: 1.4),
              ),
            ],
        ],
      ),
    );
  }
}
