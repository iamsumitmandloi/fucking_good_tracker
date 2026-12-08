import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/insights.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../viewer_cubit.dart';
import '../widgets/charts.dart';
import '../widgets/period_bar.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';

final _monFmt = DateFormat('MMM');

class SmokingScreen extends StatelessWidget {
  const SmokingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded || s.view == null) return const SizedBox.shrink();
    final v = s.view!;
    final m = v.metrics;
    final prev = v.previous;
    final budget = s.settings.cigBudget;

    final cigLoggedDays = m.cigs.whereType<double>().length;
    final inBudget = [
      for (final x in m.cigs)
        if (x != null && x <= budget) x,
    ].length;

    int? hi;
    for (var i = 0; i < m.days.length; i++) {
      final c = m.cigs[i];
      if (c == null) continue;
      if (hi == null || c > m.cigs[hi]!) hi = i;
    }

    final cards = [
      MetricKpiCard(
        dotColor: context.series.smoke,
        label: 'A day, on average',
        value: trimNum(m.cigAvg),
        unit: m.cigAvg == null ? '' : ' budget $budget',
        subline:
            periodDeltaText(
              now: m.cigAvg,
              prev: prev?.cigAvg,
              kind: v.period.kind,
              format: trimNum,
            ) ??
            (m.cigTotal == null
                ? 'Not logged'
                : '${trimNum(m.cigTotal)} cigarettes in ${v.tracked.length} days'),
      ),
      MetricKpiCard(
        label: 'Days within budget',
        value: cigLoggedDays == 0 ? dash : '$inBudget',
        unit: cigLoggedDays == 0 ? '' : ' of $cigLoggedDays',
        subline: m.cigTotal == null
            ? 'Not logged'
            : '${trimNum(m.cigTotal)} cigarettes in total',
      ),
      MetricKpiCard(
        dotColor: context.series.money,
        label: 'Tobacco spend',
        value: rupees(v.money.tobacco),
        subline: 'from real spend rows, packs in baskets included',
      ),
      MetricKpiCard(
        label: 'Heaviest day',
        value: hi == null ? dash : trimNum(m.cigs[hi]),
        unit: hi == null ? '' : ' ${dayShort(parseDate(m.days[hi])!)}',
        subline: hi == null
            ? 'Not logged'
            : (m.sleep[hi] == null
                  ? 'no sleep logged'
                  : 'after a ${trimNum(m.sleep[hi])} h night'),
      ),
    ];

    return ViewerPage(
      children: [
        const TitleRow(title: 'Smoking'),
        const PeriodBar(),
        ResponsiveKpiRow(cards: cards),
        ResponsiveSplit(
          left: _trendCard(context, s, v),
          right: _secondCard(context, s, v),
        ),
        ResponsiveSplit(
          left: _blocksCard(context, v),
          right: _patternsCard(context, v),
        ),
      ],
    );
  }

  Widget _trendCard(BuildContext context, ViewerState s, PeriodView v) {
    final m = v.metrics;
    final budget = s.settings.cigBudget.toDouble();
    final budgetLabel = 'budget ${s.settings.cigBudget}';
    final smoke = context.series.smoke;

    switch (v.period.kind) {
      case PeriodKind.week:
        final byDay = <String, double?>{
          for (var i = 0; i < m.days.length; i++) m.days[i]: m.cigs[i],
        };
        final days = v.period.days;
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead('Each day', note: 'cigarettes'),
              const SizedBox(height: 8),
              DailyBars(
                days: days,
                values: [for (final d in days) byDay[d]],
                color: smoke,
                budget: budget,
                budgetLabel: budgetLabel,
              ),
            ],
          ),
        );
      case PeriodKind.month:
        final weeks = _monthWeekBars(v, m.days, m.cigs);
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead('Week by week', note: 'a day · faded = part week'),
              const SizedBox(height: 8),
              if (weeks.isEmpty)
                const NotLogged('No data in this month.')
              else
                DailyBars(
                  days: [for (final w in weeks) w.start],
                  labels: [for (final w in weeks) w.label],
                  values: [for (final w in weeks) w.avg],
                  partial: [for (final w in weeks) w.partial],
                  color: smoke,
                  budget: budget,
                  budgetLabel: budgetLabel,
                ),
            ],
          ),
        );
      case PeriodKind.year:
        final months = s.yearMonths ?? const [];
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead('Month by month', note: 'a day · — = no data'),
              const SizedBox(height: 8),
              MonthBars(
                values: [for (final wm in months) wm?.cigAvg],
                color: smoke,
                budget: budget,
                budgetLabel: budgetLabel,
              ),
            ],
          ),
        );
    }
  }

  List<({String start, String label, double? avg, bool partial})>
  _monthWeekBars(PeriodView v, List<String> days, List<double?> cigs) {
    final valByDay = <String, double?>{
      for (var i = 0; i < days.length; i++) days[i]: cigs[i],
    };
    final out = <({String start, String label, double? avg, bool partial})>[];
    var w = Period.containing(PeriodKind.week, v.period.start);
    while (w.start.compareTo(v.period.end) <= 0) {
      final clipStart = w.start.compareTo(v.period.start) > 0
          ? w.start
          : v.period.start;
      final clipEnd = w.end.compareTo(v.period.end) < 0 ? w.end : v.period.end;
      final a = parseDate(clipStart)!;
      final b = parseDate(clipEnd)!;
      final spanDays = daysBetween(clipStart, clipEnd) + 1;
      final label = spanDays == 1
          ? '${a.day} ${_monFmt.format(a)}'
          : (a.month == b.month
                ? '${a.day}–${b.day} ${_monFmt.format(b)}'
                : '${a.day} ${_monFmt.format(a)}–${b.day} ${_monFmt.format(b)}');
      final inWeek = [
        for (var i = 0; i < spanDays; i++) valByDay[addDays(clipStart, i)],
      ].whereType<double>().toList();
      final avg = inWeek.isEmpty
          ? null
          : inWeek.reduce((x, y) => x + y) / inWeek.length;
      out.add((
        start: clipStart,
        label: label,
        avg: avg,
        partial: spanDays < 7,
      ));
      w = w.shift(1);
    }
    return out;
  }

  Widget _secondCard(BuildContext context, ViewerState s, PeriodView v) {
    final smoke = context.series.smoke;
    if (v.period.kind == PeriodKind.year) {
      final year = parseDate(v.period.start)!.year;
      final months = s.yearMonths ?? const [];
      final allByDate = <String, double?>{
        for (final wm in months)
          if (wm != null)
            for (var i = 0; i < wm.days.length; i++) wm.days[i]: wm.cigs[i],
      };
      return VCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CardHead('Every day of $year', note: 'one square per day'),
            const SizedBox(height: 8),
            YearSquares(
              year: year,
              values: allByDate,
              color: smoke,
              firstDate: s.firstDate,
              today: s.today,
            ),
            const SizedBox(height: 8),
            Text(
              'Squares before tracking stay dark: not zeros.',
              style: small(context, dim: true, size: 11),
            ),
          ],
        ),
      );
    }

    final month = v.period.kind == PeriodKind.month
        ? v.period
        : Period.containing(
            PeriodKind.month,
            v.tracked.isNotEmpty ? v.tracked.last : v.period.end,
          );
    final byDate = <String, double?>{
      for (var i = 0; i < v.metrics.days.length; i++)
        v.metrics.days[i]: v.metrics.cigs[i],
    };
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            v.period.kind == PeriodKind.week
                ? 'This week on the calendar'
                : 'Each day',
            note: 'number = cigarettes',
          ),
          const SizedBox(height: 8),
          CalendarHeatmap(
            month: month,
            values: byDate,
            color: smoke,
            firstDate: s.firstDate,
            today: s.today,
            onDay: (d) {
              context.read<ViewerCubit>().showDay(d);
              context.go('/day');
            },
          ),
        ],
      ),
    );
  }

  Widget _blocksCard(BuildContext context, PeriodView v) {
    final b = v.smokingBlocks;
    final timed = b.timedTotal;
    final total = v.metrics.cigTotal;
    final blocks = [
      ('Morning', '06–12', b.morning),
      ('After lunch', '12–16', b.afternoon),
      ('Evening tea', '16–20', b.evening),
      ('Night', '20–06', b.night),
    ];
    final maxBlk = blocks.map((x) => x.$3).fold<double>(1, math.max);
    final peak = peakSentence(v.metrics);
    final c = context.colors;

    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            'When in the day',
            note: total == null
                ? 'no timed logs'
                : '${trimNum(timed)} of ${trimNum(total)} have a time',
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < blocks.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 8),
            Pair(
              _BlockTile(
                label: blocks[i].$1,
                window: blocks[i].$2,
                count: blocks[i].$3,
                timed: timed,
                max: maxBlk,
                color: context.series.smoke,
              ),
              _BlockTile(
                label: blocks[i + 1].$1,
                window: blocks[i + 1].$2,
                count: blocks[i + 1].$3,
                timed: timed,
                max: maxBlk,
                color: context.series.smoke,
              ),
            ),
          ],
          if (peak != null) ...[
            const SizedBox(height: 8),
            Divider(height: 1, color: c.divider),
            const SizedBox(height: 8),
            Sentence(peak.lead, peak.rest),
          ],
        ],
      ),
    );
  }

  Widget _patternsCard(BuildContext context, PeriodView v) {
    final c = context.colors;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            'What goes with it',
            note: v.patternFallback
                ? 'last ${v.patternDays.length} days · patterns, not causes'
                : 'patterns, not causes',
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < v.patterns.length; i++) ...[
            if (i > 0) Divider(height: 14, color: c.divider),
            _PatternRow(p: v.patterns[i]),
          ],
        ],
      ),
    );
  }
}

class _BlockTile extends StatelessWidget {
  const _BlockTile({
    required this.label,
    required this.window,
    required this.count,
    required this.timed,
    required this.max,
    required this.color,
  });

  final String label;
  final String window;
  final double count;
  final double timed;
  final double max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pct = timed > 0 ? '${(count / timed * 100).round()}%' : dash;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label $window', style: small(context, dim: true, size: 11)),
          const SizedBox(height: 2),
          Text(pct, style: context.text.statS),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 5,
              color: c.track,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: timed > 0 ? (count / max).clamp(0.0, 1.0) : 0,
                child: Container(color: color),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${trimNum(count)} cigarettes',
            style: small(context, dim: true, size: 11),
          ),
        ],
      ),
    );
  }
}

class _PatternRow extends StatelessWidget {
  const _PatternRow({required this.p});
  final PatternComparison p;

  @override
  Widget build(BuildContext context) {
    final smoke = context.series.smoke;
    if (p.isSmall) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.title,
                  style: context.text.label.copyWith(fontSize: 13),
                ),
              ),
              Text(
                '${p.countA} vs ${p.countB} days',
                style: small(context, dim: true, size: 11),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'Needs 3+ days on each side.',
            style: small(context, dim: true, size: 12),
          ),
        ],
      );
    }
    final max = math.max(math.max(p.avgA ?? 0, p.avgB ?? 0), 1.0);
    Widget bar(String label, double? avg, double opacity) => Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(label, style: small(context, size: 12)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
              height: 8,
              color: context.series.missing,
              alignment: Alignment.centerLeft,
              child: avg == null
                  ? null
                  : FractionallySizedBox(
                      widthFactor: (avg / max).clamp(0.03, 1.0),
                      child: Container(color: smoke.withValues(alpha: opacity)),
                    ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 56,
          child: Text(
            avg == null ? dash : '${trimNum(avg)} /day',
            textAlign: TextAlign.right,
            style: small(context, size: 12),
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                p.title,
                style: context.text.label.copyWith(fontSize: 13),
              ),
            ),
            Text(
              '${p.countA} vs ${p.countB} days',
              style: small(context, dim: true, size: 11),
            ),
            const SizedBox(width: 6),
            ConfidenceDots(p.conf),
          ],
        ),
        const SizedBox(height: 6),
        bar(p.groupALabel, p.avgA, 1.0),
        const SizedBox(height: 5),
        bar(p.groupBLabel, p.avgB, 0.55),
      ],
    );
  }
}
