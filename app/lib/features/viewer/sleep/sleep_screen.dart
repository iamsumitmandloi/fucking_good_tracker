import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/insights.dart';
import '../../../domain/viewer/nights.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../viewer_cubit.dart';
import '../widgets/charts.dart';
import '../widgets/period_bar.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';

class SleepScreen extends StatelessWidget {
  const SleepScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded || s.view == null) return const SizedBox.shrink();
    final v = s.view!;
    final m = v.metrics;
    final prev = v.previous;
    final b = m.bedtime;

    final cards = [
      MetricKpiCard(
        dotColor: context.series.sleep,
        label: 'Average night',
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
            (m.sleepDays == 0 ? 'Not logged' : '${m.sleepDays} nights logged'),
      ),
      MetricKpiCard(
        label: 'Nights 7 h or more',
        value: m.sleepDays == 0 ? dash : '${m.longNights}',
        unit: m.sleepDays == 0 ? '' : ' of ${m.sleepDays}',
        subline: m.sleepDays == 0
            ? 'Not logged'
            : '${m.sleepDays - m.longNights} short nights',
      ),
      MetricKpiCard(
        label: 'Usual bedtime',
        value: b == null
            ? dash
            : hhmmOf(((b.meanScaled / 15).round() * 15) % 1440),
        subline: b == null
            ? 'Not logged'
            : '${hhmmOf(b.earliest.bedMin!)} → ${hhmmOf(b.latest.bedMin!)}',
      ),
      MetricKpiCard(
        label: 'Naps',
        value: v.tracked.isEmpty ? dash : '${v.naps.length}',
        subline: 'kept out of night sleep',
      ),
    ];

    return ViewerPage(
      children: [
        const TitleRow(title: 'Sleep'),
        const PeriodBar(),
        ResponsiveKpiRow(cards: cards),
        ResponsiveSplit(
          leftFlex: 3,
          rightFlex: 2,
          left: _mainPane(context, s, v),
          right: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _napsCard(context, v),
              const SizedBox(height: 10),
              _auditCard(context, v),
            ],
          ),
        ),
      ],
    );
  }

  Widget _mainPane(BuildContext context, ViewerState s, PeriodView v) {
    final m = v.metrics;
    final sleepColor = context.series.sleep;

    switch (v.period.kind) {
      case PeriodKind.week:
        final sent = sleepSentence(m);
        final byDay = <String, double?>{
          for (var i = 0; i < m.days.length; i++) m.days[i]: m.sleep[i],
        };
        final days = v.period.days;
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead(
                'Sleep windows',
                note: '20:00 → 12:00 · band = usual bedtime',
              ),
              const SizedBox(height: 8),
              if (m.sleepDays == 0)
                const NotLogged('No nights logged in this week.')
              else ...[
                SleepWindows(
                  days: days,
                  nights: m.nights,
                  hours: [for (final d in days) byDay[d]],
                  bedtime: m.bedtime,
                ),
                if (sent != null) ...[
                  const SizedBox(height: 8),
                  Sentence(sent.lead, sent.rest),
                ],
                const SizedBox(height: 4),
                Text(
                  'Bar = night ending on that morning. Naps stay out of night sleep.',
                  style: small(context, dim: true, size: 11),
                ),
              ],
            ],
          ),
        );

      case PeriodKind.month:
        final flagged = <int>{
          for (var i = 0; i < m.sleep.length; i++)
            if ((m.sleep[i] ?? 0) > 12) i,
        };
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead('Each night', note: 'hours · line = 7 h'),
              const SizedBox(height: 8),
              if (v.tracked.isEmpty)
                const NotLogged('No data in this month.')
              else ...[
                DailyBars(
                  days: m.days,
                  values: m.sleep,
                  color: sleepColor,
                  budget: 7,
                  budgetLabel: '7 h',
                  flaggedIndices: flagged,
                ),
                const SizedBox(height: 12),
                Text(
                  'Bedtime',
                  style: context.text.label.copyWith(fontSize: 13),
                ),
                const SizedBox(height: 4),
                _BedtimeDotsChart(
                  days: m.days,
                  nights: m.nights,
                  bedtime: m.bedtime,
                ),
              ],
            ],
          ),
        );

      case PeriodKind.year:
        final year = parseDate(v.period.start)!.year;
        final months = s.yearMonths ?? const [];
        final allByDate = <String, double?>{
          for (final wm in months)
            if (wm != null)
              for (var i = 0; i < wm.days.length; i++) wm.days[i]: wm.sleep[i],
        };
        return VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHead(
                'Month by month',
                note: 'average night · — = none',
              ),
              const SizedBox(height: 8),
              MonthBars(
                values: [for (final wm in months) wm?.sleepAvg],
                color: sleepColor,
                budget: 7,
                budgetLabel: '7 h',
              ),
              const SizedBox(height: 12),
              YearSquares(
                year: year,
                values: allByDate,
                color: sleepColor,
                firstDate: s.firstDate,
                today: s.today,
              ),
            ],
          ),
        );
    }
  }

  Widget _napsCard(BuildContext context, PeriodView v) {
    final c = context.colors;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Naps', note: 'kept separate from night sleep'),
          const SizedBox(height: 8),
          if (v.naps.isEmpty)
            const NotLogged('No naps in this period.')
          else
            for (var i = 0; i < v.naps.length; i++) ...[
              if (i > 0) Divider(height: 12, color: c.divider),
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: context.series.sleep.withValues(alpha: 0.6),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dayHeader(parseDate(v.naps[i].date)!),
                          style: context.text.label.copyWith(fontSize: 13),
                        ),
                        Text(
                          v.naps[i].summary,
                          style: small(context, dim: true, size: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    duration(v.naps[i].minutes),
                    style: context.text.label.copyWith(fontSize: 13),
                  ),
                ],
              ),
            ],
        ],
      ),
    );
  }

  Widget _auditCard(BuildContext context, PeriodView v) {
    final c = context.colors;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Data to check'),
          const SizedBox(height: 8),
          if (v.sleepIssues.isEmpty)
            const NotLogged('No unusual or overlapping nights.')
          else
            for (var i = 0; i < v.sleepIssues.length; i++) ...[
              if (i > 0) Divider(height: 12, color: c.divider),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: c.warn.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      dayShort(parseDate(v.sleepIssues[i].wakeDate)!),
                      style: small(context, size: 11).copyWith(color: c.warn),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.sleepIssues[i].title,
                          style: context.text.label.copyWith(fontSize: 13),
                        ),
                        Text(
                          v.sleepIssues[i].detail,
                          style: small(context, dim: true, size: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
        ],
      ),
    );
  }
}

class _BedtimeDotsChart extends StatelessWidget {
  const _BedtimeDotsChart({
    required this.days,
    required this.nights,
    this.bedtime,
  });

  final List<String> days;
  final List<Night> nights;
  final BedtimeStats? bedtime;

  @override
  Widget build(BuildContext context) {
    final nightByDay = <String, Night>{};
    for (final n in nights) {
      if (n.bedScaled != null) nightByDay.putIfAbsent(n.wakeDate, () => n);
    }

    var axisTop = 20 * 60;
    var axisBot = 28 * 60; // 04:00
    for (final n in nightByDay.values) {
      axisTop = math.min(axisTop, n.bedScaled!);
      axisBot = math.max(axisBot, n.bedScaled!);
    }
    final span = math.max(1, axisBot - axisTop);

    final usualRangeBed = usualRange([
      for (final n in nightByDay.values) n.bedScaled?.toDouble(),
    ]);
    double? bandLo;
    double? bandHi;
    if (usualRangeBed != null) {
      bandLo = usualRangeBed.low;
      bandHi = usualRangeBed.high;
    } else if (bedtime != null && bedtime!.count > 1) {
      bandLo = bedtime!.meanScaled - bedtime!.sdMin;
      bandHi = bedtime!.meanScaled + bedtime!.sdMin;
    }

    const chartH = 112.0;
    const axisW = 36.0;
    const vPad = 10.0;
    final plotH = chartH - vPad * 2;
    double yFor(num m) => vPad + ((m - axisTop) / span).clamp(0.0, 1.0) * plotH;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: chartH,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final trackW = math.max(1.0, constraints.maxWidth - axisW);
              final colW = days.isEmpty ? trackW : trackW / days.length;

              return Stack(
                children: [
                  Positioned(
                    left: axisW,
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: CustomPaint(
                      painter: _BedtimeGridPainter(
                        axisTop: axisTop,
                        axisBot: axisBot,
                        plotH: plotH,
                        vPad: vPad,
                        bandLo: bandLo,
                        bandHi: bandHi,
                        gridColor: context.colors.divider,
                        bandColor: context.series.band,
                      ),
                    ),
                  ),
                  for (final tick in [20 * 60, 24 * 60, 28 * 60])
                    Positioned(
                      left: 0,
                      top: (yFor(tick) - 7).clamp(0.0, chartH - 14),
                      child: Text(
                        hhmmOf(tick),
                        style: small(context, dim: true, size: 10),
                      ),
                    ),
                  for (var i = 0; i < days.length; i++)
                    if (nightByDay[days[i]] case final n?)
                      Positioned(
                        left: axisW + i * colW + (colW - 8) / 2,
                        top: yFor(n.bedScaled!) - 4,
                        child: Container(
                          key: Key('bed-dot-${days[i]}'),
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: context.series.sleep,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            LegendItem(
              Swatch(context.series.sleep, width: 8, height: 8, radius: 4),
              'Bedtime dot',
            ),
            const SizedBox(width: 12),
            LegendItem(
              Swatch(context.series.band, width: 12, height: 8),
              'Usual window',
            ),
          ],
        ),
      ],
    );
  }
}

class _BedtimeGridPainter extends CustomPainter {
  _BedtimeGridPainter({
    required this.axisTop,
    required this.axisBot,
    required this.plotH,
    required this.vPad,
    this.bandLo,
    this.bandHi,
    required this.gridColor,
    required this.bandColor,
  });

  final int axisTop;
  final int axisBot;
  final double plotH;
  final double vPad;
  final double? bandLo;
  final double? bandHi;
  final Color gridColor;
  final Color bandColor;

  @override
  void paint(Canvas canvas, Size size) {
    final span = math.max(1, axisBot - axisTop);
    double yFor(num m) => vPad + ((m - axisTop) / span).clamp(0.0, 1.0) * plotH;

    for (final t in [20 * 60, 24 * 60, 28 * 60]) {
      final y = yFor(t);
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()..color = gridColor,
      );
    }

    if (bandLo != null && bandHi != null) {
      final y0 = yFor(bandLo!);
      final y1 = yFor(bandHi!);
      canvas.drawRect(
        Rect.fromLTRB(0, math.min(y0, y1), size.width, math.max(y0, y1) + 2),
        Paint()..color = bandColor,
      );
    }
  }

  @override
  bool shouldRepaint(_BedtimeGridPainter old) =>
      old.bandLo != bandLo || old.bandHi != bandHi || old.axisBot != axisBot;
}
