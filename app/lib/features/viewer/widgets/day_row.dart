import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/event.dart';
import '../../../domain/viewer/day_view.dart';
import 'charts.dart';
import 'viewer_page.dart';

const _labelW = 48.0;
const _rightW = 60.0;

class DayRowAxis extends StatelessWidget {
  const DayRowAxis({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: _labelW, right: _rightW),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final t in const ['00', '06', '12', '18', '24'])
          Text(t, style: small(context, dim: true, size: 10)),
      ],
    ),
  );
}

class DayRow extends StatelessWidget {
  const DayRow({
    super.key,
    required this.date,
    required this.events,
    this.cigs,
    this.timed,
    this.spend,
    this.onTap,
    this.outsideNote,
  });

  final String date;
  final List<Event> events;
  final double? cigs;
  final double? timed;
  final double? spend;
  final VoidCallback? onTap;
  final String? outsideNote;

  @override
  Widget build(BuildContext context) {
    final d = parseDate(date)!;
    final marks = outsideNote != null
        ? const <RibbonMark>[]
        : dayView(events, date).marks;
    final untimed = (cigs ?? 0) - (timed ?? 0);
    final c = context.colors;

    final semanticsLabel = outsideNote != null
        ? '${dayHeader(d)}: $outsideNote'
        : '${dayHeader(d)}: ${cigs == null ? 'no cigarettes logged' : '${trimNum(cigs)} cigarettes'}'
              '${untimed > 0 ? ', ${trimNum(untimed)} without a time' : ''}, '
              '${spend == null ? 'no spend logged' : '${rupees(spend)} day-to-day'}. Open this day';

    return Semantics(
      button: onTap != null,
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: InkWell(
          key: Key('day-row-$date'),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.divider)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: _labelW,
                  child: Text.rich(
                    TextSpan(
                      text: '${dow3(d)}\n',
                      style: small(context, size: 12).copyWith(
                        color: outsideNote == null ? c.textSoft : c.textDim,
                        height: 1.15,
                      ),
                      children: [
                        TextSpan(
                          text: DateFormat('d MMM').format(d),
                          style: TextStyle(color: c.textDim),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: outsideNote != null
                      ? SizedBox(
                          height: 30,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              outsideNote!,
                              style: small(context, dim: true, size: 11),
                            ),
                          ),
                        )
                      : SizedBox(
                          height: 30,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _MiniRibbonPainter(
                                    marks,
                                    context.series,
                                    c.track,
                                  ),
                                ),
                              ),
                              if (untimed > 0)
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: CustomPaint(
                                    foregroundPainter: DashedRectPainter(
                                      context.series.smoke,
                                      4,
                                    ),
                                    child: Container(
                                      color: c.surface,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        '+${trimNum(untimed)} no time',
                                        style: small(context, size: 9).copyWith(
                                          color: context.series.untimedText,
                                          height: 1,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                ),
                SizedBox(
                  width: _rightW,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final t in [
                        Text(
                          cigs == null ? dash : trimNum(cigs),
                          style: context.text.statS.copyWith(
                            fontSize: 14,
                            color: cigs == null ? c.textDim : c.text,
                            height: 1.2,
                          ),
                        ),
                        Text(
                          spend == null ? dash : rupees(spend),
                          style: small(context, dim: true, size: 10),
                        ),
                      ])
                        FittedBox(fit: BoxFit.scaleDown, child: t),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniRibbonPainter extends CustomPainter {
  _MiniRibbonPainter(this.marks, this.s, this.mid);
  final List<RibbonMark> marks;
  final SeriesColors s;
  final Color mid;

  @override
  void paint(Canvas canvas, Size size) {
    double x(num m) => m / 1440 * size.width;
    final p = Paint();
    canvas.drawRect(Rect.fromLTWH(0, 14, size.width, 1), p..color = mid);
    for (final m in marks) {
      switch (m.lane) {
        case Lane.sleep:
          canvas.drawRRect(
            RRect.fromLTRBR(
              x(m.start),
              2,
              math.max(x(m.end!), x(m.start) + 3),
              10,
              const Radius.circular(3),
            ),
            p..color = s.sleep,
          );
        case Lane.bus:
          canvas.drawRRect(
            RRect.fromLTRBR(
              x(m.start),
              11,
              math.max(x(m.end!), x(m.start) + 4),
              18,
              const Radius.circular(3),
            ),
            p..color = s.bus,
          );
        case Lane.smoke:
          final h = math.min(6 + m.size * 4, size.height - 2);
          canvas.drawRRect(
            RRect.fromLTRBAndCorners(
              x(m.start) - 2,
              size.height - h,
              x(m.start) + 2,
              size.height,
              topLeft: const Radius.circular(2),
              topRight: const Radius.circular(2),
            ),
            p..color = s.smoke,
          );
        case Lane.food:
          canvas.drawCircle(Offset(x(m.start), 23), 3, p..color = s.food);
        case Lane.money:
          break;
      }
    }
  }

  @override
  bool shouldRepaint(_MiniRibbonPainter old) => old.marks != marks;
}
