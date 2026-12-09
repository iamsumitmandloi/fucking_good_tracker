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

/// Notes & energy screen: visible notes, energy, mood, with private `cd` hidden.
class NotesEnergyScreen extends StatelessWidget {
  const NotesEnergyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded || s.view == null) return const SizedBox.shrink();
    final v = s.view!;
    final notes = v.notes;
    final emptyPeriod = v.tracked.isEmpty;

    final cards = [
      MetricKpiCard(
        label: 'Notes',
        value: emptyPeriod && notes.notes.isEmpty
            ? dash
            : '${notes.notes.length}',
        subline: emptyPeriod
            ? 'no tracked days'
            : 'on ${notes.noteDays} of ${v.tracked.length} days',
      ),
      MetricKpiCard(
        label: 'Energy',
        value: emptyPeriod && notes.energyEntries.isEmpty
            ? dash
            : '${notes.energyEntries.length}',
        subline: 'check-ins logged',
      ),
      MetricKpiCard(
        label: 'Mood',
        value: notes.moodAvg == null ? dash : trimNum(notes.moodAvg, digits: 1),
        unit: notes.moodAvg == null ? '' : '/10',
        subline: notes.moodEntries.isEmpty
            ? 'not logged yet'
            : '${notes.moodEntries.length} check-ins',
      ),
      const MetricKpiCard(
        label: 'Private entries',
        value: 'hidden',
        subline: 'never shown, never counted here',
      ),
    ];

    return ViewerPage(
      children: [
        const TitleRow(title: 'Notes & energy'),
        const PeriodBar(),
        ResponsiveKpiRow(cards: cards),
        ResponsiveSplit(
          leftFlex: 3,
          rightFlex: 2,
          left: _notesCard(context, notes),
          right: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _notesChartCard(context, s, v),
              const SizedBox(height: 10),
              _energyMoodCard(context, notes),
            ],
          ),
        ),
      ],
    );
  }

  Widget _notesCard(BuildContext context, NotesPeriodBreakdown notes) {
    final shown = notes.notes.take(15).toList();
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Notes', note: 'newest first'),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            const NotLogged('No notes in this period.')
          else ...[
            DividedColumn(
              children: [
                for (final n in shown)
                  PeriodListRow(date: n.date, title: n.text, trailing: n.time),
              ],
            ),
            if (notes.notes.length > shown.length)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '+ ${notes.notes.length - shown.length} more',
                  style: small(context, dim: true),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _notesChartCard(BuildContext context, ViewerState s, PeriodView v) {
    final notes = v.notes;
    if (v.period.kind == PeriodKind.year) {
      final counts =
          s.yearDetails?.noteCounts ?? List<double?>.filled(12, null);
      return VCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CardHead('Notes each month'),
            const SizedBox(height: 8),
            MonthBars(values: counts, color: context.colors.textSoft),
          ],
        ),
      );
    }

    final days = v.period.kind == PeriodKind.week ? v.period.days : notes.days;
    final byDay = <String, double?>{
      for (var i = 0; i < notes.days.length; i++)
        notes.days[i]: notes.dailyNoteCounts[i],
    };
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Notes each day'),
          const SizedBox(height: 8),
          if (days.isEmpty || notes.notes.isEmpty)
            const NotLogged('No notes logged in this period.')
          else
            DailyBars(
              days: days,
              values: [for (final d in days) byDay[d]],
              color: context.colors.textSoft,
            ),
        ],
      ),
    );
  }

  Widget _energyMoodCard(BuildContext context, NotesPeriodBreakdown notes) {
    final combined = [...notes.energyEntries, ...notes.moodEntries]
      ..sort((a, b) {
        final c = b.date.compareTo(a.date);
        return c != 0 ? c : (b.time ?? '').compareTo(a.time ?? '');
      });
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead('Energy and mood'),
          const SizedBox(height: 8),
          if (combined.isEmpty)
            const NotLogged('Nothing logged in this period.')
          else
            DividedColumn(
              children: [
                for (final e in combined.take(10))
                  PeriodListRow(date: e.date, title: e.text, trailing: e.time),
              ],
            ),
          if (notes.moodEntries.isEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Mood: not logged yet. A 1–10 score each evening would draw here.',
              style: small(context, dim: true, size: 12),
            ),
          ],
        ],
      ),
    );
  }
}
