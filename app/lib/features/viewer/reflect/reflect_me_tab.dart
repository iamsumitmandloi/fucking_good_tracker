import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_icon.dart';
import '../../../app/widgets/common.dart';
import '../../../core/clock.dart';
import '../../../data/repo/reflect_repository.dart';
import '../../../domain/journal.dart';
import '../../../domain/profile_fact.dart';
import '../../../domain/review.dart';
import '../widgets/period_bar.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';
import 'reflect_format.dart';

class ReflectMeTab extends StatefulWidget {
  const ReflectMeTab({
    super.key,
    required this.facts,
    required this.summary,
    this.journals = const [],
    this.reviews = const [],
    this.requestedSubTab,
    this.subTabTrigger = 0,
    this.onOpenJournal,
    this.onOpenReview,
  });

  final List<ProfileFact> facts;
  final ProfileSummary? summary;
  final List<JournalEntry> journals;
  final List<Review> reviews;
  final int? requestedSubTab;
  final int subTabTrigger;
  final ValueChanged<JournalEntry>? onOpenJournal;
  final ValueChanged<Review>? onOpenReview;

  @override
  State<ReflectMeTab> createState() => _ReflectMeTabState();
}

class _ReflectMeTabState extends State<ReflectMeTab> {
  late int _mobileSubTab = widget.requestedSubTab ?? 0;
  final Set<String> _busyIds = {};
  final Set<String> _unsureIds = {};
  String? _correctingId;
  final TextEditingController _correctionController = TextEditingController();

  @override
  void didUpdateWidget(covariant ReflectMeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.requestedSubTab != null &&
        widget.subTabTrigger != oldWidget.subTabTrigger) {
      _mobileSubTab = widget.requestedSubTab!;
    }
  }

  @override
  void dispose() {
    _correctionController.dispose();
    super.dispose();
  }

  Future<void> _runFactAction(
    String id,
    Future<void> Function(ReflectRepository repo) action, {
    String? successMessage,
  }) async {
    if (_busyIds.contains(id)) return;
    setState(() => _busyIds.add(id));
    try {
      await action(context.read<ReflectRepository>());
      if (!mounted) return;
      if (_correctingId == id) {
        _correctingId = null;
        _correctionController.clear();
      }
      _unsureIds.remove(id);
      if (successMessage != null) {
        showReflectSnackBar(context, successMessage);
      }
    } on Object catch (err) {
      if (!mounted) return;
      showReflectSnackBar(context, err.toString(), isError: true);
    } finally {
      if (mounted) {
        setState(() => _busyIds.remove(id));
      }
    }
  }

  Future<void> _editConfirmed(ProfileFact fact) async {
    final next = await showReflectTextDialog(
      context,
      title: 'Edit fact',
      label: fact.section.heading,
      initialText: fact.text,
      confirmLabel: 'Save',
    );
    if (next == null || next == fact.text || !mounted) return;
    await _runFactAction(
      fact.id,
      (repo) => repo.editFact(fact.id, next),
      successMessage: 'Fact updated.',
    );
  }

  Future<void> _retireConfirmed(ProfileFact fact) async {
    final reason = await showReflectTextDialog(
      context,
      title: 'Move to history?',
      label: 'Why is this no longer true? (optional)',
      confirmLabel: 'Move to history',
      allowEmpty: true,
    );
    if (reason == null || !mounted) return;
    await _runFactAction(
      fact.id,
      (repo) => repo.retireFact(
        fact.id,
        retiredReason: reason.isEmpty ? null : reason,
      ),
      successMessage: 'Moved to history.',
    );
  }

  Future<void> _deleteFact(ProfileFact fact) async {
    final ok = await showReflectConfirmDialog(
      context,
      title: 'Delete this fact?',
      body: 'Removes it completely from your profile instead of keeping it in history.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _runFactAction(
      fact.id,
      (repo) => repo.deleteFact(fact.id),
      successMessage: 'Fact deleted.',
    );
  }

  Future<void> _submitGuessNo(ProfileFact fact) async {
    final story = _correctionController.text.trim();
    await _runFactAction(
      fact.id,
      (repo) => repo.retireFact(
        fact.id,
        retiredReason: story.isEmpty ? 'Dismissed by user' : null,
        correctionText: story.isEmpty ? null : story,
      ),
      successMessage: story.isEmpty
          ? 'Removed from guesses.'
          : 'Saved your correction.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final confirmed = [
      for (final f in widget.facts)
        if (f.status == ProfileFactStatus.confirmed) f,
    ];
    final guesses = [
      for (final f in widget.facts)
        if (f.status == ProfileFactStatus.proposed) f,
    ];
    final history = [
      for (final f in widget.facts)
        if (f.status == ProfileFactStatus.retired) f,
    ];
    final factsById = {for (final f in widget.facts) f.id: f};
    final confirmedCounts = <ProfileFactSection, int>{};
    for (final f in confirmed) {
      confirmedCounts[f.section] = (confirmedCounts[f.section] ?? 0) + 1;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Digital Sumit', style: context.text.cardTitle),
                    const SizedBox(height: 4),
                    Text(
                      'A bare-minimum try at knowing you, to help you better. You are a lot more than this page.',
                      style: context.text.caption.copyWith(color: c.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              OutlineButton(
                key: const Key('me-export-all'),
                label: 'Export',
                onPressed: () => safeCopyJson(context, {
                  'summary': widget.summary?.toFirestore(),
                  'facts': [for (final f in widget.facts) f.toFirestore()],
                }, 'Profile JSON copied to clipboard.'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        VCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CardHead(
                'WHO YOU ARE RIGHT NOW',
                note: widget.summary != null
                    ? '${widget.summary!.factCount} facts'
                    : null,
              ),
              if (confirmedCounts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sec in ProfileFactSection.values)
                      if (confirmedCounts[sec] != null)
                        ReflectPill(
                          '${_sectionTitleCase(sec.heading)} · ${confirmedCounts[sec]}',
                        ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              if (widget.summary != null &&
                  widget.summary!.text.trim().isNotEmpty)
                SelectableText(
                  widget.summary!.text.trim(),
                  style: reflectProseStyle(context),
                )
              else
                Text(
                  'No summary yet. Confirm a few facts and run a review to build this snapshot.',
                  style: context.text.caption.copyWith(color: c.textDim),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 900) {
              return ResponsiveSplit(
                leftFlex: 3,
                rightFlex: 2,
                left: _buildConfirmedSection(context, confirmed),
                right: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildGuessesSection(context, guesses),
                    const SizedBox(height: 10),
                    _buildHistorySection(context, history, factsById),
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedBar(
                  labels: [
                    'Confirmed',
                    guesses.isEmpty ? 'Guesses' : 'Guesses · ${guesses.length}',
                    'History',
                  ],
                  itemKeys: const [
                    Key('me-subtab-confirmed'),
                    Key('me-subtab-guesses'),
                    Key('me-subtab-history'),
                  ],
                  index: _mobileSubTab,
                  onChanged: (i) => setState(() => _mobileSubTab = i),
                ),
                const SizedBox(height: 10),
                switch (_mobileSubTab) {
                  0 => _buildConfirmedSection(context, confirmed),
                  1 => _buildGuessesSection(context, guesses),
                  _ => _buildHistorySection(context, history, factsById),
                },
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildConfirmedSection(
    BuildContext context,
    List<ProfileFact> confirmed,
  ) {
    if (confirmed.isEmpty) {
      return const EmptyState(
        title: 'No confirmed facts yet',
        message: 'Anything you state directly in a yap — or confirm under Guesses — settles here.',
      );
    }

    final grouped = <ProfileFactSection, List<ProfileFact>>{};
    for (final f in confirmed) {
      grouped.putIfAbsent(f.section, () => []).add(f);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final sec in ProfileFactSection.values)
          if (grouped[sec] != null && grouped[sec]!.isNotEmpty) ...[
            VCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHead(sec.heading, note: '${grouped[sec]!.length}'),
                  const SizedBox(height: 6),
                  DividedColumn(
                    children: [
                      for (final f in grouped[sec]!)
                        _ConfirmedFactRow(
                          fact: f,
                          busy: _busyIds.contains(f.id),
                          journals: widget.journals,
                          reviews: widget.reviews,
                          onOpenJournal: widget.onOpenJournal,
                          onOpenReview: widget.onOpenReview,
                          onEdit: () => _editConfirmed(f),
                          onExport: () => safeCopyJson(
                            context,
                            f.toFirestore(),
                            'Fact JSON copied.',
                          ),
                          onRetire: () => _retireConfirmed(f),
                          onDelete: () => _deleteFact(f),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildGuessesSection(BuildContext context, List<ProfileFact> guesses) {
    if (guesses.isEmpty) {
      return const EmptyState(
        title: 'No guesses waiting',
        message: 'When reviews notice recurring patterns, guesses show up here for you to confirm or correct.',
      );
    }

    final c = context.colors;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead(
            'Guesses',
            note: '${guesses.length} waiting · Confirm or correct',
          ),
          const SizedBox(height: 8),
          DividedColumn(
            children: [
              for (final f in guesses)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                ReflectPill(f.section.heading),
                                if (f.confidence != null)
                                  Tag('${f.confidence!.wire} conf'),
                              ],
                            ),
                            Text(
                              factSourceLabel(f.source),
                              style: small(context, dim: true, size: 11),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(f.text, style: reflectProseStyle(context)),
                      if (f.note != null && f.note!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(f.note!.trim(), style: small(context, dim: true)),
                      ],
                      if (f.evidence.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        _EvidenceStrip(
                          evidence: f.evidence,
                          journals: widget.journals,
                          reviews: widget.reviews,
                          onOpenJournal: widget.onOpenJournal,
                          onOpenReview: widget.onOpenReview,
                        ),
                      ],
                      if (_unsureIds.contains(f.id)) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Kept in guesses — AI will revisit once it sees more evidence.',
                          style: context.text.caption.copyWith(color: c.info),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (_correctingId == f.id) ...[
                        TextField(
                          key: Key('guess-correction-input-${f.id}'),
                          controller: _correctionController,
                          minLines: 1,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: "What's the real story? (optional)",
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            PrimaryButton(
                              key: Key('guess-retire-${f.id}'),
                              height: 44,
                              label: 'Save & retire',
                              onPressed: _busyIds.contains(f.id)
                                  ? null
                                  : () => _submitGuessNo(f),
                            ),
                            OutlineButton(
                              label: 'Cancel',
                              onPressed: _busyIds.contains(f.id)
                                  ? null
                                  : () {
                                      setState(() {
                                        _correctingId = null;
                                        _correctionController.clear();
                                      });
                                    },
                            ),
                          ],
                        ),
                      ] else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            PrimaryButton(
                              key: Key('guess-yes-${f.id}'),
                              height: 44,
                              label: 'Yes',
                              onPressed: _busyIds.contains(f.id)
                                  ? null
                                  : () => _runFactAction(
                                      f.id,
                                      (repo) => repo.confirmFact(f.id),
                                      successMessage: 'Confirmed.',
                                    ),
                            ),
                            OutlineButton(
                              key: Key('guess-no-${f.id}'),
                              label: 'No',
                              color: c.warn,
                              borderColor: c.warnBorder,
                              onPressed: _busyIds.contains(f.id)
                                  ? null
                                  : () {
                                      setState(() {
                                        _correctingId = f.id;
                                        _correctionController.clear();
                                      });
                                    },
                            ),
                            OutlineButton(
                              key: Key('guess-unsure-${f.id}'),
                              label: 'Not sure',
                              onPressed: _busyIds.contains(f.id)
                                  ? null
                                  : () {
                                      setState(() => _unsureIds.add(f.id));
                                    },
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHistorySection(
    BuildContext context,
    List<ProfileFact> history,
    Map<String, ProfileFact> factsById,
  ) {
    if (history.isEmpty) {
      return const EmptyState(
        title: 'Nothing in history yet',
        message: 'Facts you retire or correct move here with dates intact.',
      );
    }

    final c = context.colors;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead('History', note: '${history.length}'),
          const SizedBox(height: 8),
          DividedColumn(
            children: [
              for (final f in history)
                () {
                  final replacement = f.supersededBy == null
                      ? null
                      : factsById[f.supersededBy!];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              ReflectPill(f.section.heading),
                              if (f.validFrom != null || f.validTo != null)
                                Text(
                                  '${f.validFrom ?? '?'} → ${f.validTo ?? 'now'}',
                                  style: small(context, dim: true, size: 11),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Used to: ${f.text}',
                          style: context.text.bodyS.copyWith(color: c.textSoft),
                        ),
                        if (replacement != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Replaced by: ${replacement.text}',
                            style: context.text.caption.copyWith(
                              color: c.accent,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                        if (f.retiredReason != null &&
                            f.retiredReason!.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            f.retiredReason!.trim(),
                            style: small(context, dim: true),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: _CompactAction(
                            label: 'Delete',
                            color: c.warn,
                            onTap: _busyIds.contains(f.id)
                                ? null
                                : () => _deleteFact(f),
                          ),
                        ),
                      ],
                    ),
                  );
                }(),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConfirmedFactRow extends StatelessWidget {
  const _ConfirmedFactRow({
    required this.fact,
    required this.busy,
    required this.journals,
    required this.reviews,
    this.onOpenJournal,
    this.onOpenReview,
    required this.onEdit,
    required this.onExport,
    required this.onRetire,
    required this.onDelete,
  });

  final ProfileFact fact;
  final bool busy;
  final List<JournalEntry> journals;
  final List<Review> reviews;
  final ValueChanged<JournalEntry>? onOpenJournal;
  final ValueChanged<Review>? onOpenReview;
  final VoidCallback onEdit;
  final VoidCallback onExport;
  final VoidCallback onRetire;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final kindLabel = fact.kind == ProfileFactKind.stated
        ? 'your words'
        : 'guess you confirmed';
    final meta = [
      factSourceLabel(fact.source),
      if (fact.confidence != null) '${fact.confidence!.wire} conf',
      if (fact.timesSeen > 1) 'seen ${fact.timesSeen}×',
    ].join(' · ');
    final sourceTap = _resolveSourceTap(
      context,
      fact.source,
      journals: journals,
      reviews: reviews,
      onOpenJournal: onOpenJournal,
      onOpenReview: onOpenReview,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(fact.text, style: reflectProseStyle(context)),
                if (fact.note != null && fact.note!.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(fact.note!.trim(), style: small(context, dim: true)),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Tag(kindLabel),
                    if (sourceTap == null)
                      Text(meta, style: small(context, dim: true, size: 11))
                    else
                      ReflectPill(meta, dotColor: c.accent, onTap: sourceTap),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            key: Key('fact-menu-${fact.id}'),
            tooltip: 'Fact actions',
            enabled: !busy,
            color: c.surface2,
            onSelected: (value) {
              switch (value) {
                case 'edit':
                  onEdit();
                case 'export':
                  onExport();
                case 'retire':
                  onRetire();
                case 'delete':
                  onDelete();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                key: Key('fact-edit-${fact.id}'),
                value: 'edit',
                child: const Text('Edit'),
              ),
              PopupMenuItem<String>(
                key: Key('fact-export-${fact.id}'),
                value: 'export',
                child: const Text('Export'),
              ),
              PopupMenuItem<String>(
                key: Key('fact-retire-${fact.id}'),
                value: 'retire',
                child: const Text('Move to history'),
              ),
              PopupMenuItem<String>(
                key: Key('fact-delete-${fact.id}'),
                value: 'delete',
                child: Text('Delete', style: TextStyle(color: c.warn)),
              ),
            ],
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Center(
                child: AppIcon(
                  AppIcons.more,
                  size: 18,
                  color: busy ? c.textDim : c.textSoft,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EvidenceStrip extends StatelessWidget {
  const _EvidenceStrip({
    required this.evidence,
    required this.journals,
    required this.reviews,
    this.onOpenJournal,
    this.onOpenReview,
  });

  final List<String> evidence;
  final List<JournalEntry> journals;
  final List<Review> reviews;
  final ValueChanged<JournalEntry>? onOpenJournal;
  final ValueChanged<Review>? onOpenReview;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (final raw in evidence) {
      final token = raw.trim();
      if (token.isEmpty) continue;
      final j = findJournalById(journals, token);
      if (j != null) {
        items.add(
          ReflectLinkChip(
            label: yapDateLabel(j.date),
            onTap: () {
              if (onOpenJournal != null) {
                onOpenJournal!(j);
              } else {
                context.push('/reflect/yap/${j.id}?from=reflect');
              }
            },
          ),
        );
        continue;
      }
      final r = findReviewById(reviews, token);
      if (r != null) {
        items.add(
          ReflectLinkChip(
            label: reviewPeriodLabel(r),
            onTap: () {
              if (onOpenReview != null) {
                onOpenReview!(r);
              } else {
                context.push('/reflect/review/${r.id}?from=reflect');
              }
            },
          ),
        );
        continue;
      }
      if (parseDate(token) != null) {
        items.add(
          ReflectLinkChip(
            label: shortDayLabel(token),
            onTap: () => openDayInViewer(context, token),
          ),
        );
        continue;
      }
      items.add(ReflectPill(token));
    }

    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Based on ${evidence.length} ${evidence.length == 1 ? 'note' : 'notes'}',
          style: small(context, dim: true, size: 11),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: items),
      ],
    );
  }
}

class _CompactAction extends StatelessWidget {
  const _CompactAction({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Center(
            child: Text(
              label,
              style: context.text.caption.copyWith(
                color: onTap == null ? context.colors.textDim : color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ReflectPrinciplesTab extends StatelessWidget {
  const ReflectPrinciplesTab({
    super.key,
    required this.principles,
    this.journals = const [],
    this.reviews = const [],
    this.onOpenJournal,
    this.onOpenReview,
  });

  final List<Principle> principles;
  final List<JournalEntry> journals;
  final List<Review> reviews;
  final ValueChanged<JournalEntry>? onOpenJournal;
  final ValueChanged<Review>? onOpenReview;

  @override
  Widget build(BuildContext context) {
    if (principles.isEmpty) {
      return const EmptyState(
        icon: AppIcons.reflect,
        title: 'No principles saved yet',
        message: 'Say "mark that as a principle" in chat to save your own rules verbatim. They stay separate from Digital Sumit guesses.',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900 && principles.length > 1;
        Widget cardFor(int i) => _PrincipleCard(
          index: i + 1,
          principle: principles[i],
          journals: journals,
          reviews: reviews,
          onOpenJournal: onOpenJournal,
          onOpenReview: onOpenReview,
        );

        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < principles.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                cardFor(i),
              ],
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < principles.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 10),
              if (i + 1 < principles.length)
                Pair(cardFor(i), cardFor(i + 1))
              else
                cardFor(i),
            ],
          ],
        );
      },
    );
  }
}

class _PrincipleCard extends StatelessWidget {
  const _PrincipleCard({
    required this.index,
    required this.principle,
    required this.journals,
    required this.reviews,
    this.onOpenJournal,
    this.onOpenReview,
  });

  final int index;
  final Principle principle;
  final List<JournalEntry> journals;
  final List<Review> reviews;
  final ValueChanged<JournalEntry>? onOpenJournal;
  final ValueChanged<Review>? onOpenReview;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final numLabel = index.toString().padLeft(2, '0');
    final sourceTap = _resolveSourceTap(
      context,
      principle.source,
      journals: journals,
      reviews: reviews,
      onOpenJournal: onOpenJournal,
      onOpenReview: onOpenReview,
    );
    final sourceLabel = factSourceLabel(principle.source);

    return VCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 12),
            child: Text(
              numLabel,
              style: context.text.statM.copyWith(
                fontSize: 20,
                color: c.textDim,
              ),
            ),
          ),
          Expanded(
            child: QuoteBlock(
              principle.text,
              footer: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: sourceTap == null
                          ? Text(
                              sourceLabel,
                              style: small(context, dim: true, size: 11),
                            )
                          : ReflectPill(
                              sourceLabel,
                              dotColor: c.accent,
                              onTap: sourceTap,
                            ),
                    ),
                  ),
                  _CompactAction(
                    label: 'Export',
                    color: c.textMuted,
                    onTap: () => safeCopyJson(
                      context,
                      principle.toFirestore(),
                      'Principle JSON copied.',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

VoidCallback? _resolveSourceTap(
  BuildContext context,
  FactSource source, {
  required List<JournalEntry> journals,
  required List<Review> reviews,
  ValueChanged<JournalEntry>? onOpenJournal,
  ValueChanged<Review>? onOpenReview,
}) {
  final id = source.id;
  if (id != null && id.isNotEmpty) {
    final j = findJournalById(journals, id);
    if (j != null) {
      return () {
        if (onOpenJournal != null) {
          onOpenJournal(j);
        } else {
          context.push('/reflect/yap/${j.id}?from=reflect');
        }
      };
    }
    final r = findReviewById(reviews, id);
    if (r != null) {
      return () {
        if (onOpenReview != null) {
          onOpenReview(r);
        } else {
          context.push('/reflect/review/${r.id}?from=reflect');
        }
      };
    }
  }
  if (parseDate(source.date) != null) {
    return () => openDayInViewer(context, source.date);
  }
  return null;
}

String _sectionTitleCase(String heading) {
  final words = heading.toLowerCase().split(' ');
  return [
    for (final w in words)
      if (w.isNotEmpty) '${w[0].toUpperCase()}${w.substring(1)}',
  ].join(' ');
}
