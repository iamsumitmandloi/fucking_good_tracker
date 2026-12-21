import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_icon.dart';
import '../../../app/widgets/common.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/commitment.dart';
import '../../../domain/journal.dart';
import '../../../domain/review.dart';
import '../../../domain/viewer/day_view.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../../../domain/viewer/reflect_analytics.dart';
import '../reflect/reflect_format.dart';
import '../viewer_cubit.dart';
import '../widgets/day_ribbon.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';

enum _LedgerFilter { all, smoke, food, spend, work }

/// Day tab: "What did my day look like?"
class DayScreen extends StatelessWidget {
  const DayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<ViewerCubit>();
    final s = cubit.state;
    if (!s.loaded) return const SizedBox.shrink();

    final date = s.dayShown;
    final first = s.dates.isEmpty ? s.today : s.dates.first;
    final view = dayView(s.events, date);
    final prevDate = addDays(date, -1);
    final nowIst = cubit.clock.nowIst();
    final nowMinute = nowIst.hour * 60 + nowIst.minute;

    return _DayBody(
      key: ValueKey(date),
      view: view,
      periodView: s.view,
      cigBudget: s.settings.cigBudget,
      dayReview: dailyReviewFor(s.reviews, date),
      dayJournal: journalForDate(s.journals, date),
      carryReview: dailyReviewFor(s.reviews, prevDate),
      carryJournal: journalForDate(s.journals, prevDate),
      activeCommitments: [
        for (final c in s.commitments)
          if (c.isActive) c,
      ],
      refreshedAt: s.refreshedAt,
      canPrev: date.compareTo(first) > 0,
      canNext: date.compareTo(s.today) < 0,
      isToday: date == s.today,
      nowMinute: date == s.today ? nowMinute : null,
    );
  }
}

class _DayBody extends StatefulWidget {
  const _DayBody({
    super.key,
    required this.view,
    required this.periodView,
    required this.cigBudget,
    required this.dayReview,
    required this.dayJournal,
    required this.carryReview,
    required this.carryJournal,
    required this.activeCommitments,
    required this.refreshedAt,
    required this.canPrev,
    required this.canNext,
    required this.isToday,
    this.nowMinute,
  });

  final DayView view;
  final PeriodView? periodView;
  final int cigBudget;
  final Review? dayReview;
  final JournalEntry? dayJournal;
  final Review? carryReview;
  final JournalEntry? carryJournal;
  final List<Commitment> activeCommitments;
  final DateTime? refreshedAt;
  final bool canPrev;
  final bool canNext;
  final bool isToday;
  final int? nowMinute;

  @override
  State<_DayBody> createState() => _DayBodyState();
}

class _DayBodyState extends State<_DayBody> {
  RibbonMark? _selected;

  void _go(int delta) =>
      context.read<ViewerCubit>().showDay(addDays(widget.view.date, delta));

  void _jumpToday() => context.read<ViewerCubit>().showDay(null);

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final header = _Header(
      label: dayLabel(v.date),
      refreshedAt: widget.refreshedAt,
      isToday: widget.isToday,
      onPrev: widget.canPrev ? () => _go(-1) : null,
      onNext: widget.canNext ? () => _go(1) : null,
      onJumpToday: widget.isToday ? null : _jumpToday,
    );

    final focusStrip = widget.isToday
        ? _TodayFocusStrip(
            prevDate: addDays(v.date, -1),
            carryReview: widget.carryReview,
            carryJournal: widget.carryJournal,
            commitments: widget.activeCommitments,
          )
        : const SizedBox.shrink();

    final hasFocus =
        widget.isToday &&
        ((widget.carryReview?.oneThing.trim().isNotEmpty ?? false) ||
            widget.carryJournal?.plan != null ||
            widget.activeCommitments.isNotEmpty);

    if (v.isEmpty) {
      return ViewerPage(
        top: 22,
        children: [
          header,
          if (hasFocus) focusStrip,
          _EmptyDay(isToday: widget.isToday),
          if (widget.dayReview != null)
            _DayReviewCard(review: widget.dayReview!),
          if (widget.dayJournal != null)
            _DayYapCard(journal: widget.dayJournal!, isToday: widget.isToday),
        ],
      );
    }

    final kpis = _buildKpis(context, v);
    final showVitalsCard =
        v.vitals.hasAny ||
        v.untimedCigs > 0 ||
        v.untimedSpendCount > 0 ||
        v.untimedAlerts.isNotEmpty;
    final vitalsAndUntimed = showVitalsCard
        ? _VitalsAndUntimedCard(view: v)
        : null;
    final ribbonCard = _RibbonCard(
      marks: v.marks,
      selected: _selected,
      nowMinute: widget.nowMinute,
      onSelect: (m) => setState(() => _selected = m),
    );
    final entriesCard = _EntriesCard(view: v);
    final reflections = <Widget>[
      if (widget.dayReview != null) _DayReviewCard(review: widget.dayReview!),
      if (widget.dayJournal != null)
        _DayYapCard(journal: widget.dayJournal!, isToday: widget.isToday),
    ];

    return ViewerPage(
      top: 22,
      children: [
        header,
        if (hasFocus) focusStrip,
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 900) {
              return ResponsiveSplit(
                leftFlex: 3,
                rightFlex: 2,
                left: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ribbonCard,
                    const SizedBox(height: 10),
                    kpis,
                    if (vitalsAndUntimed != null) ...[
                      const SizedBox(height: 10),
                      vitalsAndUntimed,
                    ],
                  ],
                ),
                right: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    entriesCard,
                    for (final card in reflections) ...[
                      const SizedBox(height: 10),
                      card,
                    ],
                  ],
                ),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                kpis,
                if (vitalsAndUntimed != null) ...[
                  const SizedBox(height: 10),
                  vitalsAndUntimed,
                ],
                const SizedBox(height: 10),
                ribbonCard,
                const SizedBox(height: 10),
                entriesCard,
                for (final card in reflections) ...[
                  const SizedBox(height: 10),
                  card,
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildKpis(BuildContext context, DayView v) {
    final s = context.series;
    final pv = widget.periodView;
    final budget = widget.cigBudget;
    final spendDelta = _cleanSpendDelta(v.kpis[2].delta, v);

    final cigsCard = MetricKpiCard(
      dotColor: s.smoke,
      label: v.kpis[0].label,
      badge: budget > 0
          ? (v.cigs == null ? 'budget $budget/d' : 'of $budget budget')
          : null,
      value: v.kpis[0].value,
      subline: v.kpis[0].delta,
      bottom: pv?.usualCigs == null
          ? null
          : UsualBand(
              range: pv!.usualCigs,
              value: v.cigs,
              unit: '',
              reference: budget > 0 ? budget.toDouble() : null,
              color: s.smoke,
            ),
    );

    final sleepCard = MetricKpiCard(
      dotColor: s.sleep,
      label: v.kpis[1].label,
      value: v.kpis[1].value,
      subline: v.kpis[1].delta,
      bottom: pv?.usualSleep == null
          ? null
          : UsualBand(
              range: pv!.usualSleep,
              value: v.sleep,
              unit: ' h',
              reference: 7,
              color: s.sleep,
            ),
    );

    final spendCard = MetricKpiCard(
      dotColor: s.money,
      label: v.kpis[2].label,
      badge: v.oneOff == null ? null : '+${rupees(v.oneOff)} one-off',
      value: v.kpis[2].value,
      subline: spendDelta,
      bottom: pv?.usualBurn == null
          ? null
          : UsualBand(
              range: pv!.usualBurn,
              value: v.dayToDay,
              unit: '',
              format: rupees,
              color: s.money,
            ),
    );

    final commuteCard = MetricKpiCard(
      dotColor: s.bus,
      label: v.kpis[3].label,
      badge: v.commute != null || v.kpis[3].value == dash ? 'Office day' : null,
      value: v.kpis[3].value,
      subline: v.kpis[3].delta,
    );

    return Column(
      children: [
        Pair(cigsCard, sleepCard),
        const SizedBox(height: 8),
        Pair(spendCard, commuteCard),
      ],
    );
  }

  String _cleanSpendDelta(String raw, DayView v) {
    final idx = raw.indexOf(' · +');
    if (idx >= 0) {
      final cleaned = raw.substring(0, idx).trim();
      return cleaned.isEmpty ? 'no daily burn' : cleaned;
    }
    return raw;
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.label,
    required this.refreshedAt,
    required this.isToday,
    required this.onPrev,
    required this.onNext,
    required this.onJumpToday,
  });

  final String label;
  final DateTime? refreshedAt;
  final bool isToday;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onJumpToday;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final clock = refreshedAt == null
        ? null
        : formatTime(refreshedAt!.toUtc().add(istOffset));
    final sync = clock == null
        ? (isToday ? 'Live · connecting…' : 'Syncing…')
        : (isToday ? 'Live · synced $clock' : 'Synced $clock');

    return Row(
      children: [
        _RoundButton(
          key: const Key('day-prev'),
          icon: AppIcons.chevronLeft,
          label: 'Previous day',
          onTap: onPrev,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.h2.copyWith(
                  fontSize: 24,
                  letterSpacing: -0.24,
                ),
              ),
              const SizedBox(height: 2),
              Semantics(
                button: true,
                label: '$sync. Open settings',
                child: ExcludeSemantics(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => context.push('/settings'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isToday) ...[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: c.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                          Flexible(
                            child: Text(
                              sync,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: small(context, size: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (onJumpToday != null) ...[
          Material(
            key: const Key('day-jump-today'),
            color: c.surface2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: c.borderStrong),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onJumpToday,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    child: Text(
                      'Today',
                      style: context.text.caption.copyWith(
                        color: c.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
        _RoundButton(
          key: const Key('day-next'),
          icon: AppIcons.chevron,
          label: 'Next day',
          onTap: onNext,
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });
  final AppIcons icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: ExcludeSemantics(
        child: Material(
          color: c.surface,
          shape: CircleBorder(side: BorderSide(color: c.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: AppIcon(
                  icon,
                  size: 18,
                  stroke: 2,
                  color: onTap == null
                      ? c.textDim.withValues(alpha: 0.4)
                      : c.text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayFocusStrip extends StatelessWidget {
  const _TodayFocusStrip({
    required this.prevDate,
    required this.carryReview,
    required this.carryJournal,
    required this.commitments,
  });

  final String prevDate;
  final Review? carryReview;
  final JournalEntry? carryJournal;
  final List<Commitment> commitments;

  @override
  Widget build(BuildContext context) {
    final oneThing = carryReview?.oneThing.trim();
    final plan = carryJournal?.plan;
    final hasOneThing = oneThing != null && oneThing.isNotEmpty;
    if (!hasOneThing && plan == null && commitments.isEmpty) {
      return const SizedBox.shrink();
    }

    final c = context.colors;
    final shownCommitments = commitments.take(3).toList();
    final extraCount = commitments.length - shownCommitments.length;

    return Container(
      key: const Key('day-focus-strip'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: c.accentWell,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.accent.withValues(alpha: 0.42)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'FOCUS TODAY',
                style: context.text.overline.copyWith(
                  color: c.accent,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                ),
              ),
              const Spacer(),
              if (hasOneThing || plan != null)
                Text(
                  'From ${shortDayLabel(prevDate)}',
                  style: small(context, dim: true, size: 11),
                ),
            ],
          ),
          if (hasOneThing) ...[
            const SizedBox(height: 4),
            Text(
              oneThing,
              style: context.text.body.copyWith(
                color: c.text,
                fontWeight: FontWeight.w400,
                height: 1.35,
              ),
            ),
          ],
          if (plan != null) ...[
            const SizedBox(height: 4),
            Text(
              plan.when.isNotEmpty && plan.then.isNotEmpty
                  ? 'Cue: ${plan.when} → ${plan.then}'
                  : plan.sentence,
              style: small(context, size: 12).copyWith(color: c.textSoft),
            ),
          ],
          if (shownCommitments.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in shownCommitments)
                  ReflectPill(
                    item.text,
                    background: c.surface,
                    color: c.textSoft,
                    borderColor: c.border,
                    dotColor: c.accent,
                  ),
                if (extraCount > 0)
                  ReflectPill(
                    '+$extraCount more',
                    background: c.surface,
                    color: c.textMuted,
                    borderColor: c.border,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RibbonCard extends StatelessWidget {
  const _RibbonCard({
    required this.marks,
    required this.selected,
    required this.onSelect,
    this.nowMinute,
  });

  final List<RibbonMark> marks;
  final RibbonMark? selected;
  final ValueChanged<RibbonMark> onSelect;
  final int? nowMinute;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final note = nowMinute == null
        ? 'tap a mark'
        : 'Now ${hhmmOf(nowMinute!)} · tap a mark';
    return VCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead('Your day, 00:00 → 24:00', note: note),
          const SizedBox(height: 6),
          DayRibbon(
            marks: marks,
            selected: selected,
            nowMinute: nowMinute,
            onSelect: onSelect,
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Semantics(
              liveRegion: true,
              child: Text(
                selected?.detail ??
                    (marks.isEmpty
                        ? 'Nothing with a time this day.'
                        : 'Tap any mark on the ribbon to see what and when.'),
                key: const ValueKey('ribbon-detail'),
                style: context.text.caption.copyWith(
                  fontSize: 13,
                  color: c.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VitalsAndUntimedCard extends StatelessWidget {
  const _VitalsAndUntimedCard({required this.view});

  final DayView view;

  @override
  Widget build(BuildContext context) {
    final v = view;
    final vitals = v.vitals;
    final hasUntimed =
        v.untimedCigs > 0 ||
        v.untimedSpendCount > 0 ||
        v.untimedAlerts.isNotEmpty;
    if (!vitals.hasAny && !hasUntimed) {
      return const SizedBox.shrink();
    }

    final c = context.colors;
    final s = context.series;
    final items = <({String label, String value})>[
      if (vitals.steps != null)
        (label: 'Steps', value: rupees(vitals.steps).substring(1)),
      if (vitals.waterMl != null)
        (
          label: 'Water',
          value: vitals.waterMl! >= 1000
              ? '${trimNum(vitals.waterMl! / 1000, digits: 1)} L'
              : '${trimNum(vitals.waterMl)} ml',
        ),
      if (vitals.studyMinutes != null)
        (label: 'Study', value: duration(vitals.studyMinutes!)),
      if (vitals.workCount > 0)
        (
          label: 'Work',
          value:
              '${vitals.workCount} ${vitals.workCount == 1 ? 'log' : 'logs'}',
        ),
      if (vitals.screenTimeMinutes != null)
        (label: 'Screen', value: duration(vitals.screenTimeMinutes!)),
      if (vitals.napMinutes != null)
        (label: 'Nap', value: duration(vitals.napMinutes!)),
      if (vitals.weightKg != null)
        (label: 'Weight', value: '${trimNum(vitals.weightKg, digits: 1)} kg'),
      if (vitals.mood != null)
        (label: 'Mood', value: '${trimNum(vitals.mood)}/9'),
      if (vitals.energy != null && vitals.energy!.isNotEmpty)
        (label: 'Energy', value: vitals.energy!),
    ];

    Widget cigBadge(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: c.warnWell,
        border: Border.all(color: c.warnBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: small(context, size: 12).copyWith(color: s.untimedText),
      ),
    );

    Widget alertChip(String text) => Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: small(context, size: 12).copyWith(color: c.textSoft),
      ),
    );

    final untimedN = v.untimedCigs;

    return VCard(
      key: const Key('day-vitals-card'),
      radius: 16,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (items.isNotEmpty)
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                for (final item in items)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(item.label, style: small(context, dim: true)),
                      const SizedBox(height: 1),
                      Text(
                        item.value,
                        style: context.text.label.copyWith(
                          color: c.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          if (items.isNotEmpty && hasUntimed)
            Divider(height: 16, color: c.divider),
          if (hasUntimed) ...[
            Text('Logged without a time', style: small(context, size: 11)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (untimedN > 0)
                  cigBadge(
                    '${trimNum(untimedN)} ${untimedN == 1 ? 'cigarette' : 'cigarettes'} with no time',
                  ),
                if (v.untimedSpendCount > 0)
                  alertChip(
                    '${v.untimedSpendCount} ${v.untimedSpendCount == 1 ? 'payment' : 'payments'} · ${rupees(v.untimedSpend)}',
                  ),
                for (final u in v.untimedAlerts) alertChip(u),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay({required this.isToday});
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    return VCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isToday ? 'Nothing logged yet today' : 'Nothing logged this day',
            style: context.text.label,
          ),
          const SizedBox(height: 4),
          Text(
            isToday
                ? 'Tell the logging agent what happened. It shows up here after the next sync; pull down to sync now.'
                : 'No rows in Events for this date. Use ‹ to go back further.',
            style: context.text.caption,
          ),
        ],
      ),
    );
  }
}

class _EntriesCard extends StatefulWidget {
  const _EntriesCard({required this.view});

  final DayView view;

  @override
  State<_EntriesCard> createState() => _EntriesCardState();
}

class _EntriesCardState extends State<_EntriesCard> {
  static const _initialLimit = 8;

  _LedgerFilter _filter = _LedgerFilter.all;
  bool _showAll = false;
  int? _expandedIdx;

  bool _matches(DayEntry e, _LedgerFilter f) => switch (f) {
    _LedgerFilter.all => true,
    _LedgerFilter.smoke => e.kind == EntryKind.smoke,
    _LedgerFilter.food => e.kind == EntryKind.food,
    _LedgerFilter.spend => e.kind == EntryKind.money,
    _LedgerFilter.work => e.isWork,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.series;
    final colors = {
      EntryKind.smoke: s.smoke,
      EntryKind.food: s.food,
      EntryKind.money: s.money,
      EntryKind.bus: s.bus,
      EntryKind.sleep: s.sleep,
      EntryKind.other: c.textDim,
    };

    final allRows = widget.view.entries;
    final availableFilters = <_LedgerFilter>[
      _LedgerFilter.all,
      for (final f in [
        _LedgerFilter.smoke,
        _LedgerFilter.food,
        _LedgerFilter.spend,
        _LedgerFilter.work,
      ])
        if (allRows.any((e) => _matches(e, f))) f,
    ];
    final activeFilter = availableFilters.contains(_filter)
        ? _filter
        : _LedgerFilter.all;
    final filtered = activeFilter == _LedgerFilter.all
        ? allRows
        : [
            for (final e in allRows)
              if (_matches(e, activeFilter)) e,
          ];
    final limitActive =
        activeFilter == _LedgerFilter.all &&
        !_showAll &&
        filtered.length > _initialLimit;
    final shown = limitActive
        ? filtered.take(_initialLimit).toList()
        : filtered;
    final more = filtered.length - shown.length;

    return VCard(
      key: const Key('day-ledger-card'),
      radius: 16,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            'Chronological ledger',
            note: allRows.isEmpty
                ? 'no timed entries'
                : '${allRows.length} timed',
          ),
          if (allRows.length > 4 && availableFilters.length > 2) ...[
            const SizedBox(height: 8),
            MetricChips<_LedgerFilter>(
              items: [
                for (final f in availableFilters)
                  (
                    value: f,
                    label: switch (f) {
                      _LedgerFilter.all => 'All · ${allRows.length}',
                      _LedgerFilter.smoke => 'Smoke',
                      _LedgerFilter.food => 'Food',
                      _LedgerFilter.spend => 'Spend',
                      _LedgerFilter.work => 'Work',
                    },
                    keyId: 'day-filter-${f.name}',
                  ),
              ],
              selected: activeFilter,
              onSelected: (next) => setState(() {
                _filter = next;
                _expandedIdx = null;
              }),
            ),
          ],
          if (shown.isEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'No timed entries this day.',
              style: small(context, dim: true, size: 12),
            ),
          ] else ...[
            const SizedBox(height: 6),
            for (var i = 0; i < shown.length; i++)
              () {
                final e = shown[i];
                final hasDetail = e.detail != null && e.detail!.isNotEmpty;
                final isOpen = hasDetail && _expandedIdx == i;
                return InkWell(
                  key: Key('day-ledger-row-$i'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: hasDetail
                      ? () => setState(() => _expandedIdx = isOpen ? null : i)
                      : null,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 40),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      border: i < shown.length - 1 || more > 0
                          ? Border(bottom: BorderSide(color: c.divider))
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 40,
                              child: Text(
                                hhmmOf(e.minute),
                                style: context.text.caption.copyWith(
                                  fontSize: 13,
                                  color: c.textDim,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: colors[e.kind]!,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                e.text,
                                maxLines: isOpen ? 3 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.caption.copyWith(
                                  fontSize: 13,
                                  color: c.text,
                                ),
                              ),
                            ),
                            if (e.tag != null && e.tag!.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Flexible(
                                flex: 0,
                                child: ReflectPill(
                                  e.tag!,
                                  background: c.surface2,
                                  color: c.textMuted,
                                  borderColor: c.border,
                                ),
                              ),
                            ],
                            if (e.amount != null) ...[
                              const SizedBox(width: 8),
                              Text(
                                rupees(e.amount),
                                style: context.text.caption.copyWith(
                                  fontSize: 13,
                                  color: c.textSoft,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (isOpen) ...[
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.only(left: 65),
                            child: Text(
                              e.detail!,
                              style: small(context, size: 12),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }(),
          ],
          if (more > 0)
            InkWell(
              key: const Key('day-ledger-show-all'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _showAll = true),
              child: Container(
                alignment: Alignment.centerLeft,
                constraints: const BoxConstraints(minHeight: 44),
                child: Text(
                  '+$more more timed ${more == 1 ? 'entry' : 'entries'} · show all',
                  style: context.text.caption.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DayReviewCard extends StatelessWidget {
  const _DayReviewCard({required this.review});

  final Review review;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final time = writtenClockIst(review.writtenAt ?? review.createdAt);
    final outcome = parseReviewOutcome(review);
    final preview = review.oneThing.trim().isNotEmpty
        ? review.oneThing.trim()
        : (review.sections.isNotEmpty
              ? review.sections.first.text
              : review.body.trim());

    return VCard(
      key: const Key('day-review-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'REVIEW OF THIS DAY',
                style: context.text.overline.copyWith(
                  color: c.accent,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                ),
              ),
              if (outcome != null) ReflectOutcomePill(outcome: outcome),
              if (time != null)
                Text('$time IST', style: small(context, dim: true, size: 11)),
            ],
          ),
          if (preview.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              preview,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodyS.copyWith(color: c.text),
            ),
          ],
          const SizedBox(height: 10),
          OutlineButton(
            key: const Key('day-open-review'),
            label: 'Read the review',
            onPressed: () =>
                context.push('/reflect/review/${review.id}?from=day'),
          ),
        ],
      ),
    );
  }
}

class _DayYapCard extends StatelessWidget {
  const _DayYapCard({required this.journal, required this.isToday});

  final JournalEntry journal;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final time = writtenClockIst(journal.endedAt ?? journal.createdAt);
    final pendingCount = journal.proposedEvents
        .where((p) => p.status == ProposedEventStatus.pending)
        .length;
    final hasLens = journal.lens != null && journal.lens!.trim().isNotEmpty;

    return VCard(
      key: const Key('day-yap-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                isToday ? "TONIGHT'S YAP" : "THIS DAY'S YAP",
                style: context.text.overline.copyWith(
                  color: c.textMuted,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                ),
              ),
              if (hasLens) ReflectPill(journal.lens!.trim()),
              if (journal.mood != null)
                ReflectPill(
                  'Mood ${journal.mood}/9',
                  background: c.accentWell,
                  color: c.accent,
                  borderColor: c.accent.withValues(alpha: 0.4),
                ),
              if (time != null)
                Text(
                  '$time · ${journal.input.label}',
                  style: small(context, dim: true, size: 11),
                ),
            ],
          ),
          if (journal.summary.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              journal.summary.trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodyS.copyWith(color: c.text),
            ),
          ],
          if (journal.plan != null) ...[
            const SizedBox(height: 6),
            Text(
              'Plan · ${journal.plan!.sentence}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: small(context, size: 12).copyWith(color: c.accent),
            ),
          ],
          if (pendingCount > 0) ...[
            const SizedBox(height: 8),
            ReflectPill(
              'Waiting for your ok: $pendingCount ${pendingCount == 1 ? 'item' : 'items'}',
              background: c.warnWell,
              color: c.warn,
              borderColor: c.warnBorder,
            ),
          ],
          const SizedBox(height: 10),
          OutlineButton(
            key: const Key('day-open-yap'),
            label: 'Open the yap',
            onPressed: () =>
                context.push('/reflect/yap/${journal.id}?from=day'),
          ),
        ],
      ),
    );
  }
}
