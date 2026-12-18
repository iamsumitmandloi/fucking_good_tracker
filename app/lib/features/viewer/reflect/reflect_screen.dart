import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_icon.dart';
import '../../../app/widgets/common.dart';
import '../../../domain/journal.dart';
import '../../../domain/review.dart';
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

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ViewerCubit>().state;
    if (!s.loaded) return const SizedBox.shrink();

    return ViewerPage(
      children: [
        const TitleRow(title: 'Reflect'),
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
          0 => _buildReviews(context, s),
          1 => _buildYaps(context, s),
          2 => ReflectMeTab(facts: s.profileFacts, summary: s.profileSummary),
          _ => ReflectPrinciplesTab(principles: s.principles),
        },
      ],
    );
  }

  Widget _buildReviews(BuildContext context, ViewerState s) {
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
                  _ReviewListTile(
                    review: list[i],
                    selected: wide && activeReview?.id == list[i].id,
                    showChevron: !wide,
                    onTap: () {
                      if (wide) {
                        setState(() => _selectedReviewId = list[i].id);
                      } else {
                        context.push(
                          '/reflect/review/${list[i].id}?from=reflect',
                        );
                      }
                    },
                  ),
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
                onOpenJournal: (j) => setState(() {
                  _tab = 1;
                  _selectedJournalId = j.id;
                }),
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

    final activeJournal =
        findJournalById(s.journals, _selectedJournalId ?? '') ??
        s.journals.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        caption,
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final listColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < s.journals.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _YapListTile(
                    journal: s.journals[i],
                    selected: wide && activeJournal.id == s.journals[i].id,
                    showChevron: !wide,
                    onTap: () {
                      if (wide) {
                        setState(() => _selectedJournalId = s.journals[i].id);
                      } else {
                        context.push(
                          '/reflect/yap/${s.journals[i].id}?from=reflect',
                        );
                      }
                    },
                  ),
                ],
              ],
            );

            if (!wide) return listColumn;
            return ResponsiveSplit(
              leftFlex: 2,
              rightFlex: 3,
              left: listColumn,
              right: YapDetailBody(
                key: ValueKey(activeJournal.id),
                journal: activeJournal,
                onDeleted: () => setState(() => _selectedJournalId = null),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ReviewListTile extends StatelessWidget {
  const _ReviewListTile({
    required this.review,
    required this.selected,
    required this.showChevron,
    required this.onTap,
  });

  final Review review;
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
    final time = writtenClockIst(review.writtenAt ?? review.createdAt);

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
                    if (review.migratedFromSheet)
                      ReflectPill(
                        'Sheet',
                        color: c.info,
                        borderColor: c.info.withValues(alpha: 0.4),
                      ),
                    if (time != null)
                      Text(
                        '$time IST',
                        style: small(context, dim: true, size: 11),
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
                if (review.inputs.eventCount > 0 ||
                    review.inputs.journalIds.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    [
                      if (review.inputs.eventCount > 0)
                        '${review.inputs.eventCount} events',
                      if (review.inputs.journalIds.isNotEmpty)
                        '${review.inputs.journalIds.length} ${review.inputs.journalIds.length == 1 ? 'yap' : 'yaps'}',
                    ].join(' · '),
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
                  const SizedBox(height: 4),
                  Text(
                    'Plan · ${journal.plan!.sentence}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small(context, size: 11).copyWith(color: c.accent),
                  ),
                ],
                if (pendingCount > 0) ...[
                  const SizedBox(height: 6),
                  ReflectPill(
                    'Waiting for your ok: $pendingCount',
                    background: c.warnWell,
                    color: c.warn,
                    borderColor: c.warnBorder,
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
