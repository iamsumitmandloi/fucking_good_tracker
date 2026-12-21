import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/common.dart';
import '../../../core/formatters.dart';
import '../../../data/repo/reflect_repository.dart';
import '../../../domain/journal.dart';
import '../../../domain/review.dart';
import '../../../domain/viewer/metrics.dart';
import '../../../domain/viewer/period.dart';
import '../../../domain/viewer/period_metrics.dart';
import '../../../domain/viewer/reflect_analytics.dart';
import '../viewer_cubit.dart';
import '../widgets/period_charts.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';
import 'reflect_format.dart';

enum _ReviewChartMetric { smoking, sleep, spend }

class ReviewDetailBody extends StatefulWidget {
  const ReviewDetailBody({
    super.key,
    required this.review,
    this.journals = const [],
    this.reviews = const [],
    this.onOpenJournal,
    this.onOpenReview,
  });

  final Review review;
  final List<JournalEntry> journals;
  final List<Review> reviews;
  final ValueChanged<JournalEntry>? onOpenJournal;
  final ValueChanged<Review>? onOpenReview;

  @override
  State<ReviewDetailBody> createState() => _ReviewDetailBodyState();
}

class _ReviewDetailBodyState extends State<ReviewDetailBody> {
  _ReviewChartMetric _chartMetric = _ReviewChartMetric.smoking;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.watch<ViewerCubit>().state;
    final review = widget.review;
    final analytics = analyzeReviewPeriod(
      review,
      s.events,
      today: s.today.isEmpty ? null : s.today,
    );
    final m = analytics.metrics;
    final prev = analytics.previous;
    final v = s.view;

    final linkedJournals = <JournalEntry>[
      for (final jid in review.inputs.journalIds)
        ?findJournalById(widget.journals, jid),
    ];
    final linkedLower = <Review>[
      for (final rid in review.inputs.lowerReviewIds)
        ?findReviewById(widget.reviews, rid),
    ];
    final metaLine = reviewMetaLine(review);
    final oneThingLabel = review.level == ReviewLevel.daily
        ? 'ONE THING FOR TODAY'
        : 'ONE THING CARRIED FORWARD';
    final showBodyCard =
        review.body.trim().isNotEmpty &&
        (review.sections.isEmpty ||
            !review.sections.any(
              (sec) => review.body.contains(sec.text.trim()),
            ));
    final extraNumbers = formatReviewNumbers(
      review.numbers,
      excludePrimaryKpis: analytics.trackedDays > 0,
    );

    final periodMeta = analytics.days.length <= 1
        ? '${review.level.label.toUpperCase()} REVIEW'
        : '${review.level.label.toUpperCase()} REVIEW · ${analytics.trackedDays} OF ${analytics.days.length} DAYS LOGGED';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                periodMeta,
                style: small(
                  context,
                  size: 11,
                ).copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.6),
              ),
              const SizedBox(height: 6),
              Text(reviewPeriodLabel(review), style: context.text.h2),
              if (metaLine.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(metaLine, style: small(context, dim: true)),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ReflectPill(
                    review.level.label,
                    background: c.accentWell,
                    color: c.accent,
                    borderColor: c.accent.withValues(alpha: 0.4),
                  ),
                  if (review.hasJournal)
                    ReflectPill(
                      'With yap',
                      background: c.accentWell,
                      color: c.textSoft,
                      borderColor: c.accent.withValues(alpha: 0.3),
                    ),
                  if (review.migratedFromSheet)
                    ReflectPill(
                      'Migrated from Sheet',
                      color: c.info,
                      borderColor: c.info.withValues(alpha: 0.4),
                    ),
                  if (analytics.outcome != null)
                    ReflectOutcomePill(outcome: analytics.outcome!),
                ],
              ),
            ],
          ),
        ),
        if (review.oneThing.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          OneThingBanner(label: oneThingLabel, text: review.oneThing.trim()),
        ],
        if (review.migratedFromSheet) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.info.withValues(alpha: 0.45)),
            ),
            child: Text(
              'Migrated from the old Google Sheet — preserved verbatim.',
              style: context.text.caption.copyWith(color: c.textSoft),
            ),
          ),
        ],
        if (analytics.trackedDays > 0) ...[
          const SizedBox(height: 10),
          _buildScorecard(context, s, m, prev, v),
        ],
        if (extraNumbers.isNotEmpty) ...[
          const SizedBox(height: 10),
          ReflectNumbersGrid(
            numbers: review.numbers!,
            excludePrimaryKpis: analytics.trackedDays > 0,
          ),
        ],
        if (analytics.days.length > 1 && analytics.trackedDays > 0) ...[
          const SizedBox(height: 10),
          _buildPeriodChart(context, s, analytics),
        ],
        if (showBodyCard) ...[
          const SizedBox(height: 10),
          VCard(
            child: SelectableText(
              review.body.trim(),
              style: reflectProseStyle(context),
            ),
          ),
        ],
        if (review.sections.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildSections(context, review.sections),
        ],
        const SizedBox(height: 10),
        VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CardHead('Inputs & lineage'),
              const SizedBox(height: 6),
              Text(
                _inputsSummary(review),
                style: context.text.caption.copyWith(color: c.textMuted),
              ),
              if (review.inputs.note != null &&
                  review.inputs.note!.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  review.inputs.note!.trim(),
                  style: small(context, dim: true),
                ),
              ],
              if (linkedJournals.isNotEmpty ||
                  linkedLower.isNotEmpty ||
                  review.level == ReviewLevel.daily) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < linkedJournals.length; i++)
                      ReflectLinkChip(
                        key: i == 0 ? const Key('open-linked-yap') : null,
                        label: linkedJournals.length == 1
                            ? 'Open the yap it used'
                            : 'Open yap · ${yapDateLabel(linkedJournals[i].date)}',
                        accent: true,
                        onTap: () {
                          final j = linkedJournals[i];
                          if (widget.onOpenJournal != null) {
                            widget.onOpenJournal!(j);
                          } else {
                            context.push('/reflect/yap/${j.id}?from=reflect');
                          }
                        },
                      ),
                    for (final lr in linkedLower)
                      ReflectLinkChip(
                        key: Key('open-lower-review-${lr.id}'),
                        label:
                            '${lr.level.label} · ${shortDayLabel(lr.periodEnd)}',
                        onTap: () {
                          if (widget.onOpenReview != null) {
                            widget.onOpenReview!(lr);
                          } else {
                            context.push(
                              '/reflect/review/${lr.id}?from=reflect',
                            );
                          }
                        },
                      ),
                    if (review.level == ReviewLevel.daily)
                      ReflectLinkChip(
                        label: 'Open ${shortDayLabel(review.periodEnd)} in Day',
                        onTap: () => openDayInViewer(context, review.periodEnd),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildScorecard(
    BuildContext context,
    ViewerState s,
    WeekMetrics m,
    WeekMetrics? prev,
    PeriodView? v,
  ) {
    final c = context.colors;
    final budget = s.settings.cigBudget;
    final cards = [
      MetricKpiCard(
        dotColor: context.series.smoke,
        label: 'Smoking avg',
        value: trimNum(m.cigAvg),
        unit: m.cigAvg == null ? '' : ' cigs/d',
        subline:
            periodDeltaText(
              now: m.cigAvg,
              prev: prev?.cigAvg,
              kind: PeriodKind.week,
              format: trimNum,
            ) ??
            (m.cigTotal == null
                ? 'Not logged'
                : '${trimNum(m.cigTotal)} total · budget $budget/d'),
        bottom: UsualBand(
          range: v?.usualCigs,
          value: m.cigAvg,
          unit: '',
          reference: budget.toDouble(),
          color: context.series.smoke,
        ),
      ),
      MetricKpiCard(
        dotColor: context.series.sleep,
        label: 'Sleep duration',
        value: trimNum(m.sleepAvg),
        unit: m.sleepAvg == null ? '' : ' h',
        subline:
            periodDeltaText(
              now: m.sleepAvg,
              prev: prev?.sleepAvg,
              kind: PeriodKind.week,
              format: trimNum,
              unit: ' h',
            ) ??
            (m.sleepDays == 0 ? 'Not logged' : '${m.longNights} nights 7h+'),
        bottom: UsualBand(
          range: v?.usualSleep,
          value: m.sleepAvg,
          unit: ' h',
          reference: 7,
          color: context.series.sleep,
        ),
      ),
      MetricKpiCard(
        dotColor: context.series.money,
        label: 'Daily spend',
        value: rupees(m.burnAvg),
        unit: m.burnAvg == null ? '' : '/d',
        subline:
            periodDeltaText(
              now: m.burnAvg,
              prev: prev?.burnAvg,
              kind: PeriodKind.week,
              format: (x) => rupees(x),
            ) ??
            (m.dayToDayTotal == null
                ? 'Not logged'
                : '${rupees(m.dayToDayTotal)} day-to-day'),
        bottom: UsualBand(
          range: v?.usualBurn,
          value: m.burnAvg,
          unit: '',
          format: (x) => rupees(x),
          color: context.series.money,
        ),
      ),
      MetricKpiCard(
        dotColor: c.textSoft,
        label: 'Movement',
        value: m.stepsAvg == null ? dash : _fmtSteps(m.stepsAvg!),
        unit: m.stepsAvg == null ? '' : ' steps',
        subline:
            periodDeltaText(
              now: m.stepsAvg,
              prev: prev?.stepsAvg,
              kind: PeriodKind.week,
              format: _fmtSteps,
            ) ??
            (m.steps.whereType<double>().isEmpty
                ? 'Not logged'
                : '${m.steps.whereType<double>().length} days logged'),
        bottom: UsualBand(
          range: v?.usualSteps,
          value: m.stepsAvg,
          unit: '',
          format: _fmtSteps,
          color: c.textSoft,
        ),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 520) {
          return Column(
            children: [
              Pair(cards[0], cards[1]),
              const SizedBox(height: 8),
              Pair(cards[2], cards[3]),
            ],
          );
        }
        return Column(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              cards[i],
            ],
          ],
        );
      },
    );
  }

  static String _fmtSteps(double v) =>
      v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}k' : '${v.round()}';

  Widget _buildPeriodChart(
    BuildContext context,
    ViewerState s,
    ReviewPeriodAnalytics analytics,
  ) {
    final m = analytics.metrics;
    final days = analytics.days;
    final budget = s.settings.cigBudget.toDouble();
    final (
      String title,
      String note,
      Color color,
      List<double?> values,
      double? ref,
      String? refLabel,
      String Function(double) fmt,
    ) = switch (_chartMetric) {
      _ReviewChartMetric.smoking => (
        'Daily smoking',
        'budget ${s.settings.cigBudget}/d (dashed)',
        context.series.smoke,
        m.cigs,
        budget,
        'budget ${s.settings.cigBudget}',
        trimNum,
      ),
      _ReviewChartMetric.sleep => (
        'Night sleep',
        '7 h target (dashed)',
        context.series.sleep,
        m.sleep,
        7.0,
        '7 h',
        trimNum,
      ),
      _ReviewChartMetric.spend => (
        'Day-to-day spend',
        'excludes bills & transfers',
        context.series.money,
        m.dayToDay,
        null,
        null,
        rupeesCompact,
      ),
    };

    return VCard(
      key: const Key('review-period-chart'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(title, note: note),
          const SizedBox(height: 8),
          MetricChips<_ReviewChartMetric>(
            items: const [
              (
                value: _ReviewChartMetric.smoking,
                label: 'Smoking',
                keyId: 'review-chart-smoking',
              ),
              (
                value: _ReviewChartMetric.sleep,
                label: 'Sleep',
                keyId: 'review-chart-sleep',
              ),
              (
                value: _ReviewChartMetric.spend,
                label: 'Spend',
                keyId: 'review-chart-spend',
              ),
            ],
            selected: _chartMetric,
            onSelected: (next) => setState(() => _chartMetric = next),
          ),
          const SizedBox(height: 10),
          DailyBars(
            days: days,
            values: values,
            color: color,
            budget: ref,
            budgetLabel: refLabel,
            format: fmt,
          ),
        ],
      ),
    );
  }

  Widget _buildSections(BuildContext context, List<ReviewSection> sections) {
    final c = context.colors;
    Widget sectionCard(ReviewSection sec) => VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            sec.label.toUpperCase(),
            style: context.text.overline.copyWith(
              color: c.textMuted,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 6),
          SelectableText(sec.text, style: reflectProseStyle(context)),
        ],
      ),
    );

    if (sections.length == 1) return sectionCard(sections.first);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 680) {
          final rows = <Widget>[];
          for (var i = 0; i < sections.length; i += 2) {
            if (i > 0) rows.add(const SizedBox(height: 10));
            if (i + 1 < sections.length) {
              rows.add(
                Pair(sectionCard(sections[i]), sectionCard(sections[i + 1])),
              );
            } else {
              rows.add(sectionCard(sections[i]));
            }
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              sectionCard(sections[i]),
            ],
          ],
        );
      },
    );
  }

  static String _inputsSummary(Review r) {
    final inp = r.inputs;
    final parts = <String>[
      if (inp.eventCount > 0) '${inp.eventCount} events',
      if (inp.journalIds.isNotEmpty)
        '${inp.journalIds.length} ${inp.journalIds.length == 1 ? 'yap' : 'yaps'}',
      if (inp.lowerReviewIds.isNotEmpty)
        '${inp.lowerReviewIds.length} lower ${inp.lowerReviewIds.length == 1 ? 'review' : 'reviews'}',
    ];
    if (parts.isEmpty) return 'Generated from tracked activity.';
    return 'Based on ${parts.join(', ')}.';
  }
}

class ReviewDetailScreen extends StatelessWidget {
  const ReviewDetailScreen({
    super.key,
    required this.reviewId,
    this.from = 'reflect',
  });

  final String reviewId;
  final String from;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    final review = findReviewById(s.reviews, reviewId);
    final backLabel = from == 'day' ? 'Day' : 'Reflect';
    final fallback = from == 'day' ? '/day' : '/reflect';
    return ReflectDetailScaffold(
      backLabel: backLabel,
      fallbackLocation: fallback,
      children: [
        if (review == null)
          const EmptyState(
            title: 'Review not found',
            message: 'It may have been removed or is still loading.',
          )
        else
          ReviewDetailBody(
            review: review,
            journals: s.journals,
            reviews: s.reviews,
          ),
      ],
    );
  }
}

class YapDetailBody extends StatefulWidget {
  const YapDetailBody({super.key, required this.journal, this.onDeleted});

  final JournalEntry journal;
  final VoidCallback? onDeleted;

  @override
  State<YapDetailBody> createState() => _YapDetailBodyState();
}

class _YapDetailBodyState extends State<YapDetailBody> {
  bool _showTranscript = false;
  bool _deleting = false;

  Future<void> _delete() async {
    final ok = await showReflectConfirmDialog(
      context,
      title: 'Delete this yap?',
      body: 'Removes the journal entry and voids its cd timeline marker. Already-logged events stay untouched.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    try {
      await context.read<ReflectRepository>().deleteJournal(widget.journal.id);
      if (!mounted) return;
      showReflectSnackBar(context, 'Yap deleted.');
      widget.onDeleted?.call();
    } on Object catch (err) {
      if (!mounted) return;
      showReflectSnackBar(context, err.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.journal;
    final c = context.colors;
    final s = context.watch<ViewerCubit>().state;
    final time = writtenClockIst(j.endedAt ?? j.createdAt);
    final metaParts = <String>[
      if (time != null) '$time IST',
      j.input.label,
      if (j.app.trim().isNotEmpty) j.app,
    ];
    final nextProof = yapNextDayProof(j.date, s.events);
    final hasLens = j.lens != null && j.lens!.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(yapDateLabel(j.date), style: context.text.h2),
                        if (metaParts.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            metaParts.join(' · '),
                            style: small(context, dim: true),
                          ),
                        ],
                      ],
                    ),
                    if (hasLens || j.mood != null)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (hasLens)
                            ReflectPill(
                              j.lens!.trim(),
                              color: c.info,
                              borderColor: c.info.withValues(alpha: 0.4),
                            ),
                          if (j.mood != null)
                            ReflectPill(
                              'Mood ${j.mood} / 9',
                              background: c.accentWell,
                              color: c.accent,
                              borderColor: c.accent.withValues(alpha: 0.4),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              if (j.mood != null) ...[
                const SizedBox(height: 12),
                MoodSegmentsBar(mood: j.mood!),
              ],
              if (j.topics.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final t in j.topics) Tag(t)],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CardHead('Summary'),
              const SizedBox(height: 6),
              SelectableText(
                j.summary.trim().isEmpty ? 'No summary saved.' : j.summary,
                style: reflectProseStyle(context),
              ),
              if (j.quotes.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'YOUR WORDS',
                  style: context.text.overline.copyWith(
                    color: c.textMuted,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < j.quotes.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  QuoteBlock(j.quotes[i]),
                ],
              ],
            ],
          ),
        ),
        if (j.plan != null) ...[
          const SizedBox(height: 10),
          _PlanCard(plan: j.plan!, nextProof: nextProof),
        ],
        if (j.proposedEvents.isNotEmpty) ...[
          const SizedBox(height: 10),
          VCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CardHead('THINGS YOU MENTIONED'),
                const SizedBox(height: 8),
                DividedColumn(
                  children: [
                    for (final item in j.proposedEvents)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                item.text,
                                style: context.text.bodyS.copyWith(
                                  color: c.text,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _proposedPill(context, item.status),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (j.note != null && j.note!.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          VCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CardHead('Notes'),
                const SizedBox(height: 6),
                Text(
                  j.note!.trim(),
                  style: context.text.caption.copyWith(color: c.textMuted),
                ),
              ],
            ),
          ),
        ],
        if (j.transcript.isNotEmpty) ...[
          const SizedBox(height: 10),
          VCard(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  key: const Key('yap-transcript-toggle'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () =>
                      setState(() => _showTranscript = !_showTranscript),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _showTranscript
                                  ? 'Hide the conversation (${j.transcript.length} turns)'
                                  : 'Show the conversation (${j.transcript.length} turns)',
                              style: context.text.label.copyWith(
                                color: c.accent,
                              ),
                            ),
                          ),
                          Text(
                            _showTranscript ? 'Hide' : 'Show',
                            style: small(context, dim: true),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_showTranscript) ...[
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < j.transcript.length; i++) ...[
                          if (i > 0) const SizedBox(height: 8),
                          _TranscriptBubble(turn: j.transcript[i]),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ReflectLinkChip(
              label: 'Open ${shortDayLabel(j.date)} in Day',
              onTap: () => openDayInViewer(context, j.date),
            ),
            OutlineButton(
              key: const Key('yap-export-btn'),
              label: 'Export',
              onPressed: () => safeCopyJson(
                context,
                j.toFirestore(),
                'Yap JSON copied to clipboard.',
              ),
            ),
            OutlineButton(
              key: const Key('yap-delete-btn'),
              label: _deleting ? 'Deleting…' : 'Delete',
              color: c.warn,
              borderColor: c.warnBorder,
              onPressed: _deleting ? null : _delete,
            ),
          ],
        ),
      ],
    );
  }

  Widget _proposedPill(BuildContext context, ProposedEventStatus status) {
    final c = context.colors;
    return switch (status) {
      ProposedEventStatus.logged => ReflectPill(
        status.label,
        background: c.accentWell,
        color: c.accent,
        borderColor: c.accent.withValues(alpha: 0.4),
      ),
      ProposedEventStatus.pending => ReflectPill(
        status.label,
        background: c.warnWell,
        color: c.warn,
        borderColor: c.warnBorder,
      ),
      ProposedEventStatus.dropped => ReflectPill(
        status.label,
        color: c.textDim,
      ),
    };
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan, this.nextProof});

  final JournalPlan plan;
  final YapNextDayProof? nextProof;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.series;
    final hasCueAndAction = plan.when.isNotEmpty && plan.then.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: c.accentWell,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PLAN FOR TOMORROW',
            style: context.text.overline.copyWith(
              color: c.accent,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 8),
          if (hasCueAndAction)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _PlanClause(tag: 'Cue', text: plan.when),
                Text('→', style: context.text.label.copyWith(color: c.accent)),
                _PlanClause(tag: 'Action', text: plan.then),
              ],
            )
          else
            SelectableText(plan.sentence, style: reflectProseStyle(context)),
          if (nextProof != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Next day (${shortDayLabel(nextProof!.nextDate)}):',
                  style: small(context, size: 11.5),
                ),
                if (nextProof!.sleepH != null)
                  _ProofDot(
                    color: s.sleep,
                    text: '${trimNum(nextProof!.sleepH)} h sleep',
                  ),
                if (nextProof!.cigs != null)
                  _ProofDot(
                    color: s.smoke,
                    text: '${trimNum(nextProof!.cigs)} cigs',
                  ),
                if (nextProof!.studyMin != null)
                  _ProofDot(
                    color: s.food,
                    text: '${nextProof!.studyMin}m study',
                  ),
                if (nextProof!.steps != null)
                  _ProofDot(
                    color: c.textSoft,
                    text:
                        '${(nextProof!.steps! / 1000).toStringAsFixed(1)}k steps',
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanClause extends StatelessWidget {
  const _PlanClause({required this.tag, required this.text});

  final String tag;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.surface.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderStrong),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$tag: ',
              style: context.text.caption.copyWith(
                color: c.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: text,
              style: context.text.bodyS.copyWith(color: c.text),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProofDot extends StatelessWidget {
  const _ProofDot({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(text, style: small(context, size: 11.5)),
      ],
    );
  }
}

class _TranscriptBubble extends StatelessWidget {
  const _TranscriptBubble({required this.turn});

  final JournalTurn turn;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isAi = turn.role == 'assistant' || turn.role == 'ai';
    return Align(
      alignment: isAi ? Alignment.centerLeft : Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: BoxDecoration(
            color: isAi ? c.bg : c.surface2,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isAi ? c.border : c.borderStrong),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isAi ? 'AI' : 'You',
                    style: context.text.chip.copyWith(
                      color: isAi ? c.info : c.accent,
                    ),
                  ),
                  if (turn.time != null && turn.time!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      turn.time!,
                      style: small(context, dim: true, size: 11),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              SelectableText(
                turn.text,
                style: context.text.bodyS.copyWith(color: c.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class YapDetailScreen extends StatelessWidget {
  const YapDetailScreen({
    super.key,
    required this.journalId,
    this.from = 'reflect',
  });

  final String journalId;
  final String from;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    final journal = findJournalById(s.journals, journalId);
    final backLabel = from == 'day' ? 'Day' : 'Reflect';
    final fallback = from == 'day' ? '/day' : '/reflect';
    return ReflectDetailScaffold(
      backLabel: backLabel,
      fallbackLocation: fallback,
      children: [
        if (journal == null)
          const EmptyState(
            title: 'Yap not found',
            message: 'It may have been deleted or is still loading.',
          )
        else
          YapDetailBody(
            journal: journal,
            onDeleted: () {
              if (!context.mounted) return;
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(fallback);
              }
            },
          ),
      ],
    );
  }
}
