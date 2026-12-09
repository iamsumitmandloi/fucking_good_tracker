import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import 'charts.dart';
import 'viewer_page.dart';

const _months3 = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Daily column bars with optional usual band and left-labelled budget line.
class DailyBars extends StatelessWidget {
  const DailyBars({
    super.key,
    required this.days,
    required this.values,
    required this.color,
    this.budget,
    this.budgetLabel,
    this.usual,
    this.format,
    this.labels,
    this.partial,
    this.flaggedIndices = const {},
    this.flagColor,
    this.height = 148,
  });

  final List<String> days;
  final List<double?> values;
  final Color color;
  final double? budget;
  final String? budgetLabel;
  final UsualRange? usual;
  final String Function(double)? format;
  final List<String>? labels;
  final List<bool>? partial;
  final Set<int> flaggedIndices;
  final Color? flagColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final defaultLabels = [
      for (final d in days)
        days.length <= 7
            ? '${dow2(parseDate(d)!)} ${parseDate(d)!.day}'
            : '${parseDate(d)!.day}',
    ];
    return _ColumnChart(
      keys: [for (final d in days) Key('bar-$d')],
      values: values,
      labels: labels ?? defaultLabels,
      color: color,
      budget: budget,
      budgetLabel: budgetLabel ?? (budget == null ? null : trimNum(budget)),
      usual: usual,
      format: format ?? trimNum,
      partial: partial,
      flaggedIndices: flaggedIndices,
      flagColor: flagColor,
      height: height,
      showTopValues: days.length <= 14,
      showEveryNthLabel: days.length > 16 ? 5 : 1,
    );
  }
}

/// 12-month bar chart; null months draw "—" and no zero bar.
class MonthBars extends StatelessWidget {
  const MonthBars({
    super.key,
    required this.values,
    required this.color,
    this.secondaryValues,
    this.secondaryColor,
    this.budget,
    this.budgetLabel,
    this.format,
    this.height = 148,
  });

  final List<double?> values;
  final Color color;
  final List<double?>? secondaryValues;
  final Color? secondaryColor;
  final double? budget;
  final String? budgetLabel;
  final String Function(double)? format;
  final double height;

  @override
  Widget build(BuildContext context) {
    return _ColumnChart(
      keys: [for (var i = 0; i < 12; i++) Key('month-bar-$i')],
      values: values,
      secondaryValues: secondaryValues,
      secondaryColor: secondaryColor,
      labels: _months3,
      color: color,
      budget: budget,
      budgetLabel: budgetLabel ?? (budget == null ? null : trimNum(budget)),
      format: format ?? trimNum,
      height: height,
      showTopValues: true,
      showEveryNthLabel: 1,
    );
  }
}

class _ColumnChart extends StatelessWidget {
  const _ColumnChart({
    required this.keys,
    required this.values,
    required this.labels,
    required this.color,
    this.secondaryValues,
    this.secondaryColor,
    this.budget,
    this.budgetLabel,
    this.usual,
    required this.format,
    this.partial,
    this.flaggedIndices = const {},
    this.flagColor,
    required this.height,
    required this.showTopValues,
    required this.showEveryNthLabel,
  });

  final List<Key> keys;
  final List<double?> values;
  final List<double?>? secondaryValues;
  final List<String> labels;
  final Color color;
  final Color? secondaryColor;
  final double? budget;
  final String? budgetLabel;
  final UsualRange? usual;
  final String Function(double) format;
  final List<bool>? partial;
  final Set<int> flaggedIndices;
  final Color? flagColor;
  final double height;
  final bool showTopValues;
  final int showEveryNthLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final series = context.series;
    var maxVal = budget ?? 1.0;
    if (usual != null) maxVal = math.max(maxVal, usual!.high);
    for (var i = 0; i < values.length; i++) {
      final total = (values[i] ?? 0) + (secondaryValues?[i] ?? 0);
      if (total > maxVal) maxVal = total;
    }
    if (maxVal <= 0) maxVal = 1;

    const topPad = 18.0;
    const axisH = 22.0;
    final plotH = math.max(40.0, height - topPad - axisH);
    double yFor(double v) =>
        topPad + plotH * (1 - (v / maxVal).clamp(0.0, 1.0));

    final labelStyle = small(context, dim: true, size: 10);
    final budgetText = budget == null ? null : (budgetLabel ?? trimNum(budget));
    final budgetW = budgetText == null
        ? 0.0
        : paintText(budgetText, labelStyle).width + 6;
    final budgetY = budget == null ? null : yFor(budget!);

    return SizedBox(
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _ChartBandAndRefPainter(
                usualTop: usual == null ? null : yFor(usual!.high),
                usualBottom: usual == null ? null : yFor(usual!.low),
                bandColor: color.withValues(alpha: 0.14),
                refY: budgetY,
                refStartX: budgetW,
                refColor: c.textDim,
              ),
            ),
          ),
          if (budgetText != null && budgetY != null)
            Positioned(
              left: 0,
              top: (budgetY - 7).clamp(0.0, topPad + plotH - 14),
              child: Text(budgetText, style: labelStyle),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < values.length; i++)
                Expanded(
                  child: _BarSlot(
                    barKey: keys[i],
                    value: values[i],
                    secondary: secondaryValues?[i],
                    maxVal: maxVal,
                    plotH: plotH,
                    topPad: topPad,
                    axisH: axisH,
                    color: flaggedIndices.contains(i)
                        ? (flagColor ?? c.warn)
                        : (partial != null && partial![i]
                              ? color.withValues(alpha: 0.52)
                              : color),
                    secondaryColor: secondaryColor ?? series.bus,
                    missingColor: series.missing,
                    axisLabel:
                        (i % showEveryNthLabel == 0 || i == values.length - 1)
                        ? labels[i]
                        : '',
                    topLabel: !showTopValues
                        ? null
                        : () {
                            final v = values[i];
                            final s = secondaryValues?[i];
                            if (v == null && s == null) return dash;
                            return format((v ?? 0) + (s ?? 0));
                          }(),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BarSlot extends StatelessWidget {
  const _BarSlot({
    required this.barKey,
    required this.value,
    required this.secondary,
    required this.maxVal,
    required this.plotH,
    required this.topPad,
    required this.axisH,
    required this.color,
    required this.secondaryColor,
    required this.missingColor,
    required this.axisLabel,
    this.topLabel,
  });

  final Key barKey;
  final double? value;
  final double? secondary;
  final double maxVal;
  final double plotH;
  final double topPad;
  final double axisH;
  final Color color;
  final Color secondaryColor;
  final Color missingColor;
  final String axisLabel;
  final String? topLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hasAny = value != null || secondary != null;
    final p = value == null ? 0.0 : (value! / maxVal).clamp(0.0, 1.0);
    final s = secondary == null ? 0.0 : (secondary! / maxVal).clamp(0.0, 1.0);
    final pH = hasAny ? math.max(value == null ? 0.0 : 2.0, plotH * p) : 0.0;
    final sH = hasAny && secondary != null ? math.max(2.0, plotH * s) : 0.0;

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        SizedBox(
          height: topPad,
          child: Center(
            child: topLabel == null
                ? null
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      topLabel!,
                      maxLines: 1,
                      style: small(
                        context,
                        dim: !hasAny,
                        size: 10,
                      ).copyWith(color: hasAny ? c.textSoft : c.textDim),
                    ),
                  ),
          ),
        ),
        SizedBox(
          height: plotH,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: hasAny
                  ? Column(
                      key: barKey,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (sH > 0)
                          Container(
                            height: sH,
                            decoration: BoxDecoration(
                              color: secondaryColor,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(3),
                              ),
                            ),
                          ),
                        if (pH > 0)
                          Container(
                            height: pH,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.vertical(
                                top: sH > 0
                                    ? Radius.zero
                                    : const Radius.circular(3),
                              ),
                            ),
                          ),
                      ],
                    )
                  : Container(
                      height: 2,
                      decoration: BoxDecoration(
                        color: missingColor,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
            ),
          ),
        ),
        SizedBox(
          height: axisH,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                axisLabel,
                maxLines: 1,
                style: small(context, dim: true, size: 10),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChartBandAndRefPainter extends CustomPainter {
  _ChartBandAndRefPainter({
    this.usualTop,
    this.usualBottom,
    required this.bandColor,
    this.refY,
    required this.refStartX,
    required this.refColor,
  });

  final double? usualTop;
  final double? usualBottom;
  final Color bandColor;
  final double? refY;
  final double refStartX;
  final Color refColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (usualTop != null && usualBottom != null) {
      final r = Rect.fromLTRB(
        0,
        math.min(usualTop!, usualBottom!),
        size.width,
        math.max(usualTop!, usualBottom!),
      );
      canvas.drawRect(r, Paint()..color = bandColor);
    }
    if (refY != null && refStartX < size.width) {
      dashedHorizontal(
        canvas,
        refStartX,
        size.width,
        refY!,
        Paint()
          ..color = refColor.withValues(alpha: 0.7)
          ..strokeWidth = 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(_ChartBandAndRefPainter old) =>
      old.usualTop != usualTop ||
      old.usualBottom != usualBottom ||
      old.refY != refY ||
      old.refStartX != refStartX;
}

/// Monday-first calendar heatmap for [month]; cells are always >= 44×44 px.
class CalendarHeatmap extends StatelessWidget {
  const CalendarHeatmap({
    super.key,
    required this.month,
    required this.values,
    required this.color,
    this.firstDate,
    this.today,
    this.format,
    this.onDay,
    this.flaggedDays = const {},
  });

  final Period month;
  final Map<String, double?> values;
  final Color color;
  final String? firstDate;
  final String? today;
  final String Function(double)? format;
  final ValueChanged<String>? onDay;
  final Set<String> flaggedDays;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final series = context.series;
    final start = parseDate(month.start)!;
    final lead = start.weekday - DateTime.monday;
    final nd = month.days.length;
    final maxVal = values.values.whereType<double>().fold<double>(1, math.max);

    final cells = <Widget>[
      for (var i = 0; i < lead; i++) const SizedBox(height: 44),
      for (var day = 1; day <= nd; day++)
        () {
          final iso = month.days[day - 1];
          final beforeFirst =
              firstDate != null && iso.compareTo(firstDate!) < 0;
          final afterToday = today != null && iso.compareTo(today!) > 0;
          final val = values[iso];
          final fmt = format ?? trimNum;
          final flagged = flaggedDays.contains(iso);

          Color bg;
          if (beforeFirst || afterToday) {
            bg = Colors.transparent;
          } else if (val == null) {
            bg = series.missing;
          } else {
            final t = maxVal <= 0 ? 0.5 : (val / maxVal).clamp(0.0, 1.0);
            bg = color.withValues(alpha: 0.22 + 0.73 * t);
          }

          final border = flagged
              ? Border.all(color: c.warn, width: 1.5)
              : (beforeFirst || afterToday
                    ? Border.all(color: c.border.withValues(alpha: 0.5))
                    : null);

          final box = Container(
            key: Key('cal-$iso'),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
              border: border,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '$day',
                  style: small(
                    context,
                    dim: beforeFirst || afterToday,
                    size: 10,
                  ).copyWith(height: 1.1),
                ),
                if (!beforeFirst && !afterToday && val != null)
                  Text(
                    fmt(val),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: context.text.caption.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: c.text,
                      height: 1.1,
                    ),
                  ),
              ],
            ),
          );

          if (onDay != null && !beforeFirst && !afterToday && val != null) {
            return Semantics(
              button: true,
              label: '$iso ${fmt(val)}. Open day',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onDay!(iso),
                child: box,
              ),
            );
          }
          return box;
        }(),
    ];

    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      final rowCells = <Widget>[];
      for (var j = 0; j < 7; j++) {
        rowCells.add(
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: i + j < cells.length
                  ? cells[i + j]
                  : const SizedBox(height: 44),
            ),
          ),
        );
      }
      rows.add(Row(children: rowCells));
    }

    final header = Row(
      children: [
        for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(w, style: small(context, dim: true, size: 11)),
              ),
            ),
          ),
      ],
    );

    final grid = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [header, ...rows],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 336) return grid;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: 336, child: grid),
        );
      },
    );
  }
}

/// Year heatmap: one square per day of [year]. Before-tracking days stay dark.
class YearSquares extends StatelessWidget {
  const YearSquares({
    super.key,
    required this.year,
    required this.values,
    required this.color,
    this.firstDate,
    this.today,
  });

  final int year;
  final Map<String, double?> values;
  final Color color;
  final String? firstDate;
  final String? today;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final series = context.series;
    final maxVal = values.values.whereType<double>().fold<double>(1, math.max);

    return LayoutBuilder(
      builder: (context, constraints) {
        const weeks = 53;
        const gap = 2.0;
        final w = math.max(280.0, constraints.maxWidth);
        final sq = ((w - (weeks - 1) * gap) / weeks).clamp(4.0, 14.0);
        final gridW = weeks * sq + (weeks - 1) * gap;
        final gridH = 7 * sq + 6 * gap;

        final canvas = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CustomPaint(
              size: Size(gridW, gridH),
              painter: _YearSquaresPainter(
                year: year,
                sq: sq,
                gap: gap,
                values: values,
                maxVal: maxVal,
                color: color,
                missingColor: series.missing,
                preColor: c.bg,
                borderColor: c.border.withValues(alpha: 0.45),
                firstDate: firstDate,
                today: today,
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: gridW,
              child: Row(
                children: [
                  for (final m in _months3)
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            gridW < 360 ? m.substring(0, 1) : m,
                            style: small(context, dim: true, size: 9.5),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );

        if (constraints.maxWidth >= gridW) return canvas;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: canvas,
        );
      },
    );
  }
}

class _YearSquaresPainter extends CustomPainter {
  _YearSquaresPainter({
    required this.year,
    required this.sq,
    required this.gap,
    required this.values,
    required this.maxVal,
    required this.color,
    required this.missingColor,
    required this.preColor,
    required this.borderColor,
    this.firstDate,
    this.today,
  });

  final int year;
  final double sq;
  final double gap;
  final Map<String, double?> values;
  final double maxVal;
  final Color color;
  final Color missingColor;
  final Color preColor;
  final Color borderColor;
  final String? firstDate;
  final String? today;

  @override
  void paint(Canvas canvas, Size size) {
    final jan1 = DateTime.utc(year, 1, 1);
    final lead = jan1.weekday - DateTime.monday;
    final dec31 = DateTime.utc(year, 12, 31);
    final nDays = dec31.difference(jan1).inDays + 1;
    final r = Radius.circular(math.max(1.0, sq * 0.2));

    for (var i = 0; i < nDays; i++) {
      final d = jan1.add(Duration(days: i));
      final iso = formatDate(d);
      final idx = lead + i;
      final col = idx ~/ 7;
      final row = idx % 7;
      final rect = RRect.fromLTRBR(
        col * (sq + gap),
        row * (sq + gap),
        col * (sq + gap) + sq,
        row * (sq + gap) + sq,
        r,
      );

      final before = firstDate != null && iso.compareTo(firstDate!) < 0;
      final after = today != null && iso.compareTo(today!) > 0;
      final val = values[iso];
      if (before || after) {
        canvas.drawRRect(rect, Paint()..color = preColor);
        canvas.drawRRect(
          rect,
          Paint()
            ..color = borderColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.7,
        );
      } else if (val == null) {
        canvas.drawRRect(rect, Paint()..color = missingColor);
      } else {
        final t = maxVal <= 0 ? 0.5 : (val / maxVal).clamp(0.0, 1.0);
        canvas.drawRRect(
          rect,
          Paint()..color = color.withValues(alpha: 0.25 + 0.75 * t),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_YearSquaresPainter old) =>
      old.year != year || old.values != values || old.color != color;
}

/// Horizontal p25–p75 band with a marker dot for the current value.
class UsualBand extends StatelessWidget {
  const UsualBand({
    super.key,
    required this.range,
    required this.value,
    required this.unit,
    required this.color,
    this.reference,
    this.maxValue,
    this.format,
  });

  final UsualRange? range;
  final double? value;
  final String unit;
  final Color color;
  final double? reference;
  final double? maxValue;
  final String Function(double)? format;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fmt = format ?? trimNum;
    final text = range == null
        ? 'usual $dash'
        : 'usual ${fmt(range!.low)}–${fmt(range!.high)}$unit';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CustomPaint(
          size: const Size(double.infinity, 14),
          painter: _UsualBandPainter(
            range: range,
            value: value,
            reference: reference,
            maxValue: maxValue,
            trackColor: c.surface2,
            bandColor: color.withValues(alpha: 0.3),
            dotColor: c.text,
            refColor: c.textDim,
          ),
        ),
        const SizedBox(height: 2),
        Text(text, style: small(context, dim: true, size: 11)),
      ],
    );
  }
}

class _UsualBandPainter extends CustomPainter {
  _UsualBandPainter({
    this.range,
    this.value,
    this.reference,
    this.maxValue,
    required this.trackColor,
    required this.bandColor,
    required this.dotColor,
    required this.refColor,
  });

  final UsualRange? range;
  final double? value;
  final double? reference;
  final double? maxValue;
  final Color trackColor;
  final Color bandColor;
  final Color dotColor;
  final Color refColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    var max = maxValue ?? 1.0;
    if (range != null) max = math.max(max, range!.high * 1.15);
    if (value != null) max = math.max(max, value! * 1.1);
    if (reference != null) max = math.max(max, reference! * 1.1);
    if (max <= 0) max = 1;
    double xFor(double v) => (v / max).clamp(0.02, 0.98) * (size.width - 8) + 4;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, cy - 3, size.width, 6),
        const Radius.circular(3),
      ),
      Paint()..color = trackColor,
    );

    if (range != null) {
      final x0 = xFor(range!.low);
      final x1 = math.max(x0 + 4, xFor(range!.high));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x0, cy - 3, x1, cy + 3),
          const Radius.circular(3),
        ),
        Paint()..color = bandColor,
      );
    }

    if (reference != null) {
      final rx = xFor(reference!);
      canvas.drawLine(
        Offset(rx, cy - 5),
        Offset(rx, cy + 5),
        Paint()
          ..color = refColor
          ..strokeWidth = 1.4,
      );
    }

    if (value != null) {
      canvas.drawCircle(
        Offset(xFor(value!), cy),
        4.5,
        Paint()..color = dotColor,
      );
    }
  }

  @override
  bool shouldRepaint(_UsualBandPainter old) =>
      old.range != range || old.value != value || old.reference != reference;
}
