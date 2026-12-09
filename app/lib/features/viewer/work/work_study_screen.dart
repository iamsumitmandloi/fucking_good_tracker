import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/formatters.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../viewer_cubit.dart';
import '../widgets/period_bar.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';

/// Work & study screen: study sessions, job search actions, screen time, work log.
class WorkStudyScreen extends StatelessWidget {
  const WorkStudyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded || s.view == null) return const SizedBox.shrink();
    final v = s.view!;
    final work = v.work;
    final emptyPeriod = v.tracked.isEmpty;

    final cards = [
      MetricKpiCard(
        label: 'Study sessions',
        value: emptyPeriod && work.studySessions.isEmpty
            ? dash
            : '${work.studySessions.length}',
        subline: work.studyMinutesTotal == null
            ? 'minutes: — (not logged yet)'
            : '${work.studyMinutesTotal} min total',
      ),
      MetricKpiCard(
        label: 'Job search',
        value: emptyPeriod && work.jobActions.isEmpty
            ? dash
            : '${work.jobActions.length}',
        subline: 'applications, calls and interviews',
      ),
      MetricKpiCard(
        label: 'Screen time',
        value: work.screenTimeAvgMin == null
            ? dash
            : '${work.screenTimeAvgMin!.round()}',
        unit: work.screenTimeAvgMin == null ? '' : ' min/day',
        subline: work.screenTimeDays == 0
            ? 'not logged yet'
            : '${work.screenTimeDays} days logged',
      ),
      MetricKpiCard(
        label: 'Work log',
        value: emptyPeriod && work.workNotes.isEmpty
            ? dash
            : '${work.workNotes.length}',
        subline: 'what got done at work',
      ),
    ];

    return ViewerPage(
      children: [
        const TitleRow(title: 'Work & study'),
        const PeriodBar(),
        ResponsiveKpiRow(cards: cards),
        ResponsiveSplit(
          left: _studyCard(context, work),
          right: _jobCard(context, work),
        ),
        ResponsiveSplit(
          left: _screenTimeCard(context, s, v),
          right: _workLogCard(context, work),
        ),
      ],
    );
  }

  Widget _studyCard(BuildContext context, WorkPeriodBreakdown work) {
    final items = work.studySessions.take(12).toList();
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Study', note: 'minutes and topic on each session'),
          const SizedBox(height: 8),
          if (items.isEmpty)
            const NotLogged('No study sessions in this period.')
          else
            DividedColumn(
              children: [
                for (final e in items)
                  PeriodListRow(
                    date: e.date,
                    title: e.topic,
                    subtitle: [
                      if (e.minutes != null) '${e.minutes} min',
                      if (e.note != null) e.note!,
                    ].join(' · '),
                    trailing: e.time,
                  ),
              ],
            ),
          const SizedBox(height: 8),
          Text(
            'A richer study design comes later.',
            style: small(context, dim: true, size: 12),
          ),
        ],
      ),
    );
  }

  Widget _jobCard(BuildContext context, WorkPeriodBreakdown work) {
    final items = work.jobActions.take(12).toList();
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead(
            'Job search',
            note: 'applied · called · interview · follow-up · offer',
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            const NotLogged('Nothing logged in this period.')
          else
            DividedColumn(
              children: [
                for (final e in items)
                  PeriodListRow(
                    date: e.date,
                    title: _cap(e.kind),
                    subtitle: e.company,
                    trailing: e.time,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _screenTimeCard(BuildContext context, ViewerState s, PeriodView v) {
    final work = v.work;
    if (v.period.kind == PeriodKind.year) {
      final monthly =
          s.yearDetails?.screenTimePerDay ?? List<double?>.filled(12, null);
      final hasAny = monthly.any((x) => x != null);
      return VCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CardHead('Screen time', note: 'min/day monthly avg'),
            const SizedBox(height: 8),
            if (!hasAny)
              const NotLogged(
                'Not logged yet. Tell Claude your daily total or per-app minutes and it shows here.',
              )
            else
              MonthBars(
                values: monthly,
                color: context.colors.textSoft,
                format: (x) => '${x.round()}m',
              ),
          ],
        ),
      );
    }

    final days = v.period.kind == PeriodKind.week ? v.period.days : work.days;
    final byDay = <String, double?>{
      for (var i = 0; i < work.days.length; i++)
        work.days[i]: work.dailyScreenTime[i],
    };

    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Screen time', note: 'minutes per day'),
          const SizedBox(height: 8),
          if (days.isEmpty || work.screenTimeAvgMin == null)
            const NotLogged(
              'Not logged yet. Tell Claude your daily total or per-app minutes and it shows here.',
            )
          else ...[
            DailyBars(
              days: days,
              values: [for (final d in days) byDay[d]],
              color: context.colors.textSoft,
              format: (x) => '${x.round()}m',
            ),
            if (work.screenTimeEntries.isNotEmpty) ...[
              const SizedBox(height: 10),
              DividedColumn(
                children: [
                  for (final e in work.screenTimeEntries.take(6))
                    PeriodListRow(
                      date: e.date,
                      title: e.app,
                      trailing: e.minutes == null ? e.time : '${e.minutes} min',
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _workLogCard(BuildContext context, WorkPeriodBreakdown work) {
    final items = work.workNotes.take(12).toList();
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Work log'),
          const SizedBox(height: 8),
          if (items.isEmpty)
            const NotLogged('Nothing logged in this period.')
          else ...[
            DividedColumn(
              children: [
                for (final e in items)
                  PeriodListRow(
                    date: e.date,
                    title: e.summary,
                    subtitle: e.detail,
                    trailing: e.time,
                  ),
              ],
            ),
            if (work.workNotes.length > items.length)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '+ ${work.workNotes.length - items.length} more',
                  style: small(context, dim: true),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

String _cap(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
