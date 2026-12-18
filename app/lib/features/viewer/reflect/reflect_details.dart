import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/common.dart';
import '../../../data/repo/reflect_repository.dart';
import '../../../domain/journal.dart';
import '../../../domain/review.dart';
import '../viewer_cubit.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';
import 'reflect_format.dart';

class ReviewDetailBody extends StatelessWidget {
  const ReviewDetailBody({
    super.key,
    required this.review,
    this.journals = const [],
    this.onOpenJournal,
  });

  final Review review;
  final List<JournalEntry> journals;
  final ValueChanged<JournalEntry>? onOpenJournal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final linkedJournals = <JournalEntry>[
      for (final jid in review.inputs.journalIds)
        ?findJournalById(journals, jid),
    ];
    final writtenAtText = writtenTimeMeta(review.writtenAt ?? review.createdAt);
    final metaParts = <String>[
      if (writtenAtText.isNotEmpty) 'Written $writtenAtText',
      if (review.writtenBy.trim().isNotEmpty) 'by ${review.writtenBy}',
    ];
    final oneThingLabel = review.level == ReviewLevel.daily
        ? 'ONE THING FOR TODAY'
        : 'ONE THING CARRIED FORWARD';
    final showBodyCard =
        review.body.trim().isNotEmpty &&
        (review.sections.isEmpty ||
            !review.sections.any((s) => review.body.contains(s.text.trim())));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                  if (review.migratedFromSheet)
                    ReflectPill(
                      'Migrated from Sheet',
                      color: c.info,
                      borderColor: c.info.withValues(alpha: 0.4),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(reviewPeriodLabel(review), style: context.text.h2),
              if (metaParts.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(metaParts.join(' '), style: small(context, dim: true)),
              ],
            ],
          ),
        ),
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
        if (review.numbers != null && review.numbers!.isNotEmpty) ...[
          const SizedBox(height: 10),
          ReflectNumbersGrid(numbers: review.numbers!),
        ],
        if (showBodyCard) ...[
          const SizedBox(height: 10),
          VCard(
            child: SelectableText(
              review.body.trim(),
              style: context.text.body.copyWith(color: c.text),
            ),
          ),
        ],
        if (review.sections.isNotEmpty) ...[
          const SizedBox(height: 10),
          VCard(
            child: DividedColumn(
              children: [
                for (final sec in review.sections)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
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
                        const SizedBox(height: 4),
                        SelectableText(
                          sec.text,
                          style: context.text.body.copyWith(color: c.text),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (review.oneThing.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          OneThingBanner(label: oneThingLabel, text: review.oneThing.trim()),
        ],
        const SizedBox(height: 10),
        VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CardHead('Inputs'),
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
              if (linkedJournals.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < linkedJournals.length; i++)
                      OutlineButton(
                        key: i == 0 ? const Key('open-linked-yap') : null,
                        label: linkedJournals.length == 1
                            ? 'Open the yap it used'
                            : 'Open yap · ${yapDateLabel(linkedJournals[i].date)}',
                        onPressed: () {
                          final j = linkedJournals[i];
                          if (onOpenJournal != null) {
                            onOpenJournal!(j);
                          } else {
                            context.push('/reflect/yap/${j.id}?from=reflect');
                          }
                        },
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
          ReviewDetailBody(review: review, journals: s.journals),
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
    final time = writtenClockIst(j.endedAt ?? j.createdAt);
    final metaParts = <String>[
      if (time != null) '$time IST',
      j.input.label,
      if (j.app.trim().isNotEmpty) j.app,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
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
                style: context.text.body.copyWith(color: c.text),
              ),
            ],
          ),
        ),
        if (j.quotes.isNotEmpty) ...[
          const SizedBox(height: 10),
          VCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CardHead('YOUR WORDS'),
                const SizedBox(height: 8),
                for (var i = 0; i < j.quotes.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  QuoteBlock(j.quotes[i]),
                ],
              ],
            ),
          ),
        ],
        if (j.plan != null) ...[
          const SizedBox(height: 10),
          OneThingBanner(label: 'PLAN FOR TOMORROW', text: j.plan!.sentence),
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
        if ((j.lens != null && j.lens!.trim().isNotEmpty) ||
            (j.note != null && j.note!.trim().isNotEmpty)) ...[
          const SizedBox(height: 10),
          VCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CardHead('Notes'),
                const SizedBox(height: 6),
                if (j.lens != null && j.lens!.trim().isNotEmpty)
                  Text(
                    'Lens: ${j.lens!.trim()}',
                    style: context.text.caption.copyWith(color: c.textSoft),
                  ),
                if (j.note != null && j.note!.trim().isNotEmpty) ...[
                  if (j.lens != null && j.lens!.trim().isNotEmpty)
                    const SizedBox(height: 4),
                  Text(
                    j.note!.trim(),
                    style: context.text.caption.copyWith(color: c.textMuted),
                  ),
                ],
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
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                    child: DividedColumn(
                      children: [
                        for (final turn in j.transcript)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      turn.role == 'assistant' ||
                                              turn.role == 'ai'
                                          ? 'AI'
                                          : 'You',
                                      style: context.text.chip.copyWith(
                                        color:
                                            turn.role == 'assistant' ||
                                                turn.role == 'ai'
                                            ? c.info
                                            : c.accent,
                                      ),
                                    ),
                                    if (turn.time != null &&
                                        turn.time!.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        turn.time!,
                                        style: small(
                                          context,
                                          dim: true,
                                          size: 11,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 3),
                                SelectableText(
                                  turn.text,
                                  style: context.text.bodyS.copyWith(
                                    color: c.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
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
            const OutlineButton(label: 'Edit (later)', onPressed: null),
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
