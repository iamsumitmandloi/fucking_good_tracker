import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_icon.dart';
import '../../../app/widgets/common.dart';
import '../../../core/clock.dart';
import '../../../domain/journal.dart';
import '../../../domain/profile_fact.dart';
import '../../../domain/review.dart';
import '../../../domain/viewer/reflect_analytics.dart';
import '../viewer_cubit.dart';
import '../widgets/period_bar.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';
import 'reflect_details.dart';
import 'reflect_format.dart';
import 'reflect_me_tab.dart';

class ReflectScreen extends StatefulWidget {
  const ReflectScreen({super.key});

  @override
  State<ReflectScreen> createState() => _ReflectScreenState();
}

class _ReflectScreenState extends State<ReflectScreen> {
  int _tab = 0;
  ReviewLevel? _selectedLevel;
  String? _selectedReviewId;
  String? _selectedJournalId;
  String _yapFilter = '__all__';
  int? _meRequestedSubTab;
  int _meSubTabTrigger = 0;

  void _openJournalInYaps(JournalEntry j) {
    setState(() {
      _tab = 1;
      _yapFilter = '__all__';
      _selectedJournalId = j.id;
    });
  }

  void _openReviewInReviews(Review r) {
    setState(() {
      _tab = 0;
      _selectedLevel = r.level;
      _selectedReviewId = r.id;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded) return const SizedBox.shrink();

    final effectiveToday = s.today.trim().isNotEmpty
        ? s.today
        : const SystemClock().todayIst();
    final pendingGuesses = s.profileFacts
        .where((f) => f.status == ProfileFactStatus.proposed)
        .length;
    final pendingMentions = s.journals.fold<int>(
      0,
      (sum, j) =>
          sum +
          j.proposedEvents
              .where((p) => p.status == ProposedEventStatus.pending)
              .length,
    );

    return ViewerPage(
      children: [
        const TitleRow(title: 'Reflect'),
        ReflectPulseStrip(
          pendingGuesses: pendingGuesses,
          pendingMentions: pendingMentions,
          dueNote: nextReviewDueNote(effectiveToday),
          onTapGuesses: pendingGuesses > 0
              ? () => setState(() {
                  _tab = 2;
                  _meRequestedSubTab = 1;
                  _meSubTabTrigger++;
                })
              : null,
          onTapMentions: pendingMentions > 0
              ? () => setState(() {
                  _tab = 1;
                  _yapFilter = '__pending__';
                  _selectedJournalId = null;
                })
              : null,
        ),
        ActiveCommitmentsStrip(commitments: s.commitments),
        SegmentedBar(
          labels: const ['Reviews', 'Yaps', 'Me', 'Principles'],
          itemKeys: const [
            Key('reflect-tab-reviews'),
            Key('reflect-tab-yaps'),
            Key('reflect-tab-me'),
            Key('reflect-tab-principles'),
          ],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        switch (_tab) {
          0 => _buildReviews(context, s, effectiveToday),
          1 => _buildYaps(context, s),
          2 => ReflectMeTab(
            facts: s.profileFacts,
            summary: s.profileSummary,
            journals: s.journals,
            reviews: s.reviews,
            requestedSubTab: _meRequestedSubTab,
            subTabTrigger: _meSubTabTrigger,
            onOpenJournal: _openJournalInYaps,
            onOpenReview: _openReviewInReviews,
          ),
          _ => ReflectPrinciplesTab(
            principles: s.principles,
            journals: s.journals,
            reviews: s.reviews,
            onOpenJournal: _openJournalInYaps,
            onOpenReview: _openReviewInReviews,
          ),
        },
      ],
    );
  }

  Widget _buildReviews(
    BuildContext context,
    ViewerState s,
    String effectiveToday,
  ) {
    if (s.reviews.isEmpty) {
      return const EmptyState(
        icon: AppIcons.reflect,
        title: 'No reviews written yet',
        message: 'Run daily_review at night (or higher cadence reviews weekly/monthly) to see patterns across time.',
      );
    }

    final grouped = <ReviewLevel, List<Review>>{};
    for (final r in s.reviews) {
      grouped.putIfAbsent(r.level, () => []).add(r);
    }
    final availableLevels = [
      for (final lv in ReviewLevel.values)
        if (grouped[lv] != null && grouped[lv]!.isNotEmpty) lv,
    ];
    final activeLevel = availableLevels.contains(_selectedLevel)
        ? _selectedLevel!
        : availableLevels.first;
    final list = grouped[activeLevel] ?? const <Review>[];
    final activeReview =
        findReviewById(list, _selectedReviewId ?? '') ??
        (list.isNotEmpty ? list.first : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetricChips<ReviewLevel>(
          items: [
            for (final lv in availableLevels)
              (
                value: lv,
                label: '${lv.label} · ${grouped[lv]!.length}',
                keyId: 'review-level-${lv.wire}',
              ),
          ],
          selected: activeLevel,
          onSelected: (lv) => setState(() {
            _selectedLevel = lv;
            final first = grouped[lv]?.first;
            _selectedReviewId = first?.id;
          }),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final listColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  () {
                    final r = list[i];
                    final analytics = analyzeReviewPeriod(
                      r,
                      s.events,
                      today: effectiveToday,
                    );
                    return _ReviewListTile(
                      review: r,
                      analytics: analytics,
                      selected: wide && activeReview?.id == r.id,
                      showChevron: !wide,
                      onTap: () {
                        if (wide) {
                          setState(() => _selectedReviewId = r.id);
                        } else {
                          context.push('/reflect/review/${r.id}?from=reflect');
                        }
                      },
                    );
                  }(),
                ],
              ],
            );

            if (!wide || activeReview == null) return listColumn;
            return ResponsiveSplit(
              leftFlex: 2,
              rightFlex: 3,
              left: listColumn,
              right: ReviewDetailBody(
                key: ValueKey(activeReview.id),
                review: activeReview,
                journals: s.journals,
                reviews: s.reviews,
                onOpenJournal: _openJournalInYaps,
                onOpenReview: _openReviewInReviews,
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildYaps(BuildContext context, ViewerState s) {
    final c = context.colors;
    final caption = Text(
      'End-of-day chats & voice dumps. Post-midnight before sleep counts for yesterday.',
      style: context.text.caption.copyWith(color: c.textMuted),
    );
    if (s.journals.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          caption,
          const SizedBox(height: 10),
          const EmptyState(
            icon: AppIcons.notes,
            title: 'No yaps saved yet',
            message: 'Use the yap prompt in your AI client at the end of the day to talk it out cleanly.',
          ),
        ],
      );
    }

    final moodPoints = buildMoodPoints(s.journals, s.events, limit: 10);
    final topicCounts = <String, int>{};
    final topicLabels = <String, String>{};
    final pendingJournals = <JournalEntry>[];
    for (final j in s.journals) {
      if (j.proposedEvents.any(
        (p) => p.status == ProposedEventStatus.pending,
      )) {
        pendingJournals.add(j);
      }
      final seenOnEntry = <String>{};
      for (final raw in j.topics) {
        final label = raw.trim();
        final key = label.toLowerCase();
        if (key.isEmpty || !seenOnEntry.add(key)) continue;
        topicCounts[key] = (topicCounts[key] ?? 0) + 1;
        topicLabels.putIfAbsent(key, () => label);
      }
    }
    final topTopicKeys = topicCounts.keys.toList()
      ..sort((a, b) {
        final cmp = topicCounts[b]!.compareTo(topicCounts[a]!);
        return cmp != 0 ? cmp : a.compareTo(b);
      });
    final chipTopics = topTopicKeys.take(5).toList();
    final effectiveFilter =
        _yapFilter == '__pending__' || chipTopics.contains(_yapFilter)
        ? _yapFilter
        : '__all__';

    final filtered = switch (effectiveFilter) {
      '__pending__' => pendingJournals,
      '__all__' => s.journals,
      _ => [
        for (final j in s.journals)
          if (j.topics.any((t) => t.trim().toLowerCase() == effectiveFilter)) j,
      ],
    };

    final activeJournal = filtered.isEmpty
        ? null
        : (findJournalById(filtered, _selectedJournalId ?? '') ??
              filtered.first);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final listColumn = filtered.isEmpty
            ? VCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'No yaps match this filter',
                      style: context.text.cardTitle,
                    ),
                    const SizedBox(height: 6),
                    OutlineButton(
                      label: 'Show all yaps',
                      onPressed: () => setState(() => _yapFilter = '__all__'),
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < filtered.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    _YapListTile(
                      journal: filtered[i],
                      selected: wide && activeJournal?.id == filtered[i].id,
                      showChevron: !wide,
                      onTap: () {
                        if (wide) {
                          setState(() => _selectedJournalId = filtered[i].id);
                        } else {
                          context.push(
                            '/reflect/yap/${filtered[i].id}?from=reflect',
                          );
                        }
                      },
                    ),
                  ],
                ],
              );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            caption,
            if (moodPoints.isNotEmpty) ...[
              const SizedBox(height: 10),
              MoodRhythmStrip(
                points: moodPoints,
                selectedId: wide ? activeJournal?.id : _selectedJournalId,
                cigBudget: s.settings.cigBudget,
                onSelect: (j) {
                  if (wide) {
                    setState(() {
                      _yapFilter = '__all__';
                      _selectedJournalId = j.id;
                    });
                  } else {
                    context.push('/reflect/yap/${j.id}?from=reflect');
                  }
                },
              ),
            ],
            if (pendingJournals.isNotEmpty || chipTopics.isNotEmpty) ...[
              const SizedBox(height: 10),
              MetricChips<String>(
                items: [
                  (
                    value: '__all__',
                    label: 'All · ${s.journals.length}',
                    keyId: 'yap-filter-all',
                  ),
                  if (pendingJournals.isNotEmpty)
                    (
                      value: '__pending__',
                      label: 'Waiting for ok · ${pendingJournals.length}',
                      keyId: 'yap-filter-pending',
                    ),
                  for (final topic in chipTopics)
                    (
                      value: topic,
                      label: '${topicLabels[topic]} · ${topicCounts[topic]}',
                      keyId: 'yap-filter-$topic',
                    ),
                ],
                selected: effectiveFilter,
                onSelected: (next) => setState(() {
                  _yapFilter = next;
                  _selectedJournalId = null;
                }),
              ),
            ],
            const SizedBox(height: 10),
            if (!wide || activeJournal == null)
              listColumn
            else
              ResponsiveSplit(
                leftFlex: 2,
                rightFlex: 3,
                left: listColumn,
                right: YapDetailBody(
                  key: ValueKey(activeJournal.id),
                  journal: activeJournal,
                  onDeleted: () => setState(() => _selectedJournalId = null),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ReviewListTile extends StatelessWidget {
  const _ReviewListTile({
    required this.review,
    required this.analytics,
    required this.selected,
    required this.showChevron,
    required this.onTap,
  });

  final Review review;
  final ReviewPeriodAnalytics analytics;
  final bool selected;
  final bool showChevron;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final preview = review.oneThing.trim().isNotEmpty
        ? review.oneThing.trim()
        : (review.sections.isNotEmpty
              ? review.sections.first.text
              : review.body.trim());
    final time = reviewListClock(review);
    final outcome = analytics.outcome;
    final metaParts = <String>[
      if (analytics.days.length > 1)
        '${analytics.trackedDays}/${analytics.days.length}d logged',
      if (review.inputs.eventCount > 0) '${review.inputs.eventCount} events',
      if (review.inputs.journalIds.isNotEmpty)
        '${review.inputs.journalIds.length} ${review.inputs.journalIds.length == 1 ? 'yap' : 'yaps'}',
      if (time != null) '$time IST',
    ];

    return AppCard(
      key: Key('review-row-${review.id}'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      borderColor: selected ? c.accent : c.border,
      color: selected ? c.surface2 : c.surface,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      reviewPeriodLabel(review),
                      style: context.text.label.copyWith(color: c.text),
                    ),
                    if (outcome != null) ReflectOutcomePill(outcome: outcome),
                    if (review.migratedFromSheet)
                      ReflectPill(
                        'Sheet',
                        color: c.info,
                        borderColor: c.info.withValues(alpha: 0.4),
                      ),
                  ],
                ),
                if (preview.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.caption.copyWith(color: c.textMuted),
                  ),
                ],
                if (analytics.trackedDays > 0) ...[
                  const SizedBox(height: 8),
                  ReviewMiniMetricsRow(metrics: analytics.metrics),
                ],
                if (metaParts.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    metaParts.join(' · '),
                    style: small(context, dim: true, size: 11),
                  ),
                ],
              ],
            ),
          ),
          if (showChevron) ...[
            const SizedBox(width: 8),
            AppIcon(AppIcons.chevron, size: 16, color: c.textDim),
          ],
        ],
      ),
    );
  }
}

class _YapListTile extends StatelessWidget {
  const _YapListTile({
    required this.journal,
    required this.selected,
    required this.showChevron,
    required this.onTap,
  });

  final JournalEntry journal;
  final bool selected;
  final bool showChevron;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final time = writtenClockIst(journal.endedAt ?? journal.createdAt);
    final pendingCount = journal.proposedEvents
        .where((p) => p.status == ProposedEventStatus.pending)
        .length;
    final hasLens = journal.lens != null && journal.lens!.trim().isNotEmpty;

    return AppCard(
      key: Key('yap-row-${journal.id}'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      borderColor: selected ? c.accent : c.border,
      color: selected ? c.surface2 : c.surface,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      yapDateLabel(journal.date),
                      style: context.text.label.copyWith(color: c.text),
                    ),
                    if (time != null)
                      Text(
                        '$time · ${journal.input.label}',
                        style: small(context, dim: true, size: 11),
                      ),
                    if (hasLens) ReflectPill(journal.lens!.trim()),
                    if (journal.mood != null)
                      ReflectPill(
                        'Mood ${journal.mood}/9',
                        background: c.accentWell,
                        color: c.accent,
                        borderColor: c.accent.withValues(alpha: 0.4),
                      ),
                  ],
                ),
                if (journal.summary.trim().isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    journal.summary.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.caption.copyWith(color: c.textMuted),
                  ),
                ],
                if (journal.plan != null) ...[
                  const SizedBox(height: 5),
                  Text(
                    'Plan · ${journal.plan!.sentence}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small(context, size: 11).copyWith(color: c.accent),
                  ),
                ],
                if (journal.topics.isNotEmpty || pendingCount > 0) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (pendingCount > 0)
                        ReflectPill(
                          'Waiting for your ok: $pendingCount',
                          background: c.warnWell,
                          color: c.warn,
                          borderColor: c.warnBorder,
                        ),
                      for (final topic in journal.topics.take(3))
                        ReflectPill(topic),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (showChevron) ...[
            const SizedBox(width: 8),
            AppIcon(AppIcons.chevron, size: 16, color: c.textDim),
          ],
        ],
      ),
    );
  }
}
