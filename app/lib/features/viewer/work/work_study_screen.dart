import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/project.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../viewer_cubit.dart';
import '../widgets/period_bar.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';

/// Work & study screen: active projects, structured work log, study, jobs, screen time.
class WorkStudyScreen extends StatefulWidget {
  const WorkStudyScreen({super.key});

  @override
  State<WorkStudyScreen> createState() => _WorkStudyScreenState();
}

class _WorkStudyScreenState extends State<WorkStudyScreen> {
  String? _selectedProjectId;

  bool _isSelected(String id) =>
      _selectedProjectId?.toLowerCase() == id.toLowerCase();

  void _toggleProject(String id) {
    setState(() {
      _selectedProjectId = _isSelected(id) ? null : id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded || s.view == null) return const SizedBox.shrink();
    final v = s.view!;
    final work = v.work;
    final emptyPeriod = v.tracked.isEmpty;
    final activeCount = s.projects.where((p) => p.isActive).length;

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
        subline: activeCount > 0
            ? '$activeCount active project${activeCount == 1 ? '' : 's'}'
            : 'what got done at work',
      ),
    ];

    return ViewerPage(
      children: [
        const TitleRow(title: 'Work & study'),
        const PeriodBar(),
        ResponsiveKpiRow(cards: cards),
        _projectsCard(context, s, work),
        ResponsiveSplit(
          left: _studyCard(context, work),
          right: _jobCard(context, work),
        ),
        ResponsiveSplit(
          left: _screenTimeCard(context, s, v),
          right: _whereWorkWentCard(context, s, work),
        ),
        _workLogCard(context, s, work),
      ],
    );
  }

  String _projectDisplayName(List<Project> projects, String id) {
    final low = id.toLowerCase();
    for (final p in projects) {
      if (p.id.toLowerCase() == low) return p.name;
    }
    return low == 'general' ? 'General' : _cap(id.replaceAll('_', ' '));
  }

  Widget _projectsCard(
    BuildContext context,
    ViewerState s,
    WorkPeriodBreakdown work,
  ) {
    final projects = s.projects;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead(
            'Projects',
            note: 'current state and next step · tap a card to filter work log',
          ),
          const SizedBox(height: 10),
          if (projects.isEmpty)
            const NotLogged(
              'No projects yet. Tell VS Code, Claude, or ChatGPT what you are working on and run "import known work" or upsert_project.',
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final cols = w >= 860 ? 3 : (w >= 540 ? 2 : 1);
                const gap = 10.0;
                final cardWidth = (w - gap * (cols - 1)) / cols;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final p in projects)
                      SizedBox(
                        width: cardWidth,
                        child: _ProjectCardTile(
                          project: p,
                          selected: _isSelected(p.id),
                          periodCount: _periodCountForProject(work, p.id),
                          onTap: () => _toggleProject(p.id),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  int _periodCountForProject(WorkPeriodBreakdown work, String id) {
    final low = id.toLowerCase();
    for (final entry in work.workByProject.entries) {
      if (entry.key.toLowerCase() == low) return entry.value;
    }
    return 0;
  }

  Widget _whereWorkWentCard(
    BuildContext context,
    ViewerState s,
    WorkPeriodBreakdown work,
  ) {
    final entries = work.workByProject.entries.toList();
    final maxCount = entries.isEmpty ? 1.0 : entries.first.value.toDouble();

    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead(
            'Where work went',
            note: 'completed work entries by project in this period',
          ),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            const NotLogged('No work events in this period.')
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final entry in entries)
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(context.dims.rChip),
                      onTap: () => _toggleProject(entry.key),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: context.dims.minTouch,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: _isSelected(entry.key)
                                ? context.colors.surface2
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(
                              context.dims.rChip,
                            ),
                          ),
                          child: HorizontalBarRow(
                            label: _projectDisplayName(s.projects, entry.key),
                            value: entry.value.toDouble(),
                            max: maxCount,
                            color: entry.key == 'general'
                                ? context.colors.textDim
                                : context.series.sleep,
                            valueText:
                                '${entry.value} ${entry.value == 1 ? 'item' : 'items'}',
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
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

  Widget _workLogCard(
    BuildContext context,
    ViewerState s,
    WorkPeriodBreakdown work,
  ) {
    final filter = _selectedProjectId;
    final filtered = filter == null
        ? work.workNotes
        : work.workNotes.where((e) {
            if (filter == 'general') return e.project == null;
            return e.project?.toLowerCase() == filter.toLowerCase();
          }).toList();
    final items = filtered.take(20).toList();

    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: CardHead(
                  'Work log',
                  note: 'completed deliverables across your agents',
                ),
              ),
              if (filter != null)
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(context.dims.rPill),
                    onTap: () => setState(() => _selectedProjectId = null),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: context.dims.minTouch,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: context.colors.accentWell,
                          border: Border.all(color: context.colors.border),
                          borderRadius: BorderRadius.circular(
                            context.dims.rPill,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _projectDisplayName(s.projects, filter),
                              style: context.text.caption.copyWith(
                                color: context.colors.accent,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.close,
                              size: 16,
                              color: context.colors.accent,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            NotLogged(
              filter == null
                  ? 'Nothing logged in this period.'
                  : 'No work logged for ${_projectDisplayName(s.projects, filter)} in this period.',
            )
          else ...[
            DividedColumn(
              children: [
                for (final e in items)
                  PeriodListRow(
                    date: e.date,
                    title: e.summary,
                    subtitle: _workSubtitle(s.projects, e),
                    trailing: e.time,
                  ),
              ],
            ),
            if (filtered.length > items.length)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '+ ${filtered.length - items.length} more',
                  style: small(context, dim: true),
                ),
              ),
          ],
        ],
      ),
    );
  }

  String? _workSubtitle(List<Project> projects, WorkLogEntry e) {
    final parts = <String>[
      if (e.project != null) _projectDisplayName(projects, e.project!),
      if (e.category != null) _cap(e.category!),
      if (e.detail != null) e.detail!,
      if (e.source != null) e.source!,
      if (e.approx) 'approx',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

class _ProjectCardTile extends StatelessWidget {
  const _ProjectCardTile({
    required this.project,
    required this.selected,
    required this.periodCount,
    required this.onTap,
  });

  final Project project;
  final bool selected;
  final int periodCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = context.dims;
    final lastDate = project.lastWorkedDate == null
        ? null
        : parseDate(project.lastWorkedDate!);

    final (statusBg, statusFg) = switch (project.status) {
      ProjectStatus.active => (c.accentWell, c.accent),
      ProjectStatus.paused => (c.warnWell, c.warn),
      ProjectStatus.shipped => (c.surface, c.textSoft),
    };

    return Material(
      color: c.surface2,
      borderRadius: BorderRadius.circular(d.rChipL),
      child: InkWell(
        borderRadius: BorderRadius.circular(d.rChipL),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: d.minTouch),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(d.rChipL),
              border: Border.all(
                color: selected ? c.accent : c.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        project.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.caption.copyWith(
                          color: c.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(d.rChip),
                      ),
                      child: Text(
                        '${project.kind.label} · ${project.status.label}',
                        style: small(
                          context,
                          size: 11,
                        ).copyWith(color: statusFg),
                      ),
                    ),
                  ],
                ),
                if (project.currentWork != null) ...[
                  const SizedBox(height: 8),
                  _kvLine(context, 'Now', project.currentWork!),
                ],
                if (project.nextStep != null) ...[
                  const SizedBox(height: 4),
                  _kvLine(context, 'Next', project.nextStep!),
                ],
                if (project.blockers != null) ...[
                  const SizedBox(height: 4),
                  _kvLine(
                    context,
                    'Blocked',
                    project.blockers!,
                    valueColor: c.warn,
                  ),
                ],
                if (project.links != null) ...[
                  const SizedBox(height: 4),
                  _kvLine(context, 'Links', project.links!),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        lastDate == null
                            ? 'Last worked: $dash'
                            : 'Last worked: ${dayShort(lastDate)}',
                        style: small(context, dim: true, size: 11),
                      ),
                    ),
                    Text(
                      '$periodCount in period',
                      style: small(context, dim: true, size: 11),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _kvLine(
    BuildContext context,
    String key,
    String value, {
    Color? valueColor,
  }) {
    final c = context.colors;
    return RichText(
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: small(context, size: 12),
        children: [
          TextSpan(
            text: '$key: ',
            style: TextStyle(color: c.textDim, fontWeight: FontWeight.w500),
          ),
          TextSpan(
            text: value,
            style: TextStyle(color: valueColor ?? c.textSoft),
          ),
        ],
      ),
    );
  }
}

String _cap(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
