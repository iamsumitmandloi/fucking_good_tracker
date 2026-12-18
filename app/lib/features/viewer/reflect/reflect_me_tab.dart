import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_icon.dart';
import '../../../app/widgets/common.dart';
import '../../../data/repo/reflect_repository.dart';
import '../../../domain/profile_fact.dart';
import '../widgets/period_bar.dart';
import '../widgets/viewer_cards.dart';
import '../widgets/viewer_page.dart';
import 'reflect_format.dart';

class ReflectMeTab extends StatefulWidget {
  const ReflectMeTab({super.key, required this.facts, required this.summary});

  final List<ProfileFact> facts;
  final ProfileSummary? summary;

  @override
  State<ReflectMeTab> createState() => _ReflectMeTabState();
}

class _ReflectMeTabState extends State<ReflectMeTab> {
  int _mobileSubTab = 0;
  final Set<String> _busyIds = {};
  final Set<String> _unsureIds = {};
  String? _correctingId;
  final TextEditingController _correctionController = TextEditingController();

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
              const SizedBox(height: 6),
              if (widget.summary != null &&
                  widget.summary!.text.trim().isNotEmpty)
                SelectableText(
                  widget.summary!.text.trim(),
                  style: context.text.body.copyWith(color: c.text),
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
                    _buildHistorySection(context, history),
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
                  _ => _buildHistorySection(context, history),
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
                  CardHead(sec.heading),
                  const SizedBox(height: 6),
                  DividedColumn(
                    children: [
                      for (final f in grouped[sec]!)
                        _ConfirmedFactRow(
                          fact: f,
                          busy: _busyIds.contains(f.id),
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
          const CardHead('Guesses', note: 'Confirm or correct'),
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
                            ReflectPill(f.section.heading),
                            Text(
                              factSourceLabel(f.source),
                              style: small(context, dim: true, size: 11),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        f.text,
                        style: context.text.body.copyWith(color: c.text),
                      ),
                      if (f.evidence.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Based on ${f.evidence.length} ${f.evidence.length == 1 ? 'note' : 'notes'}',
                          style: small(context, dim: true, size: 11),
                        ),
                      ],
                      if (_unsureIds.contains(f.id)) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Kept in guesses — AI will revisit once it sees more evidence.',
                          style: context.text.caption.copyWith(color: c.info),
                        ),
                      ],
                      const SizedBox(height: 8),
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
                            OutlineButton(
                              key: Key('guess-yes-${f.id}'),
                              label: 'Yes',
                              color: c.accent,
                              borderColor: c.accent.withValues(alpha: 0.5),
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

  Widget _buildHistorySection(BuildContext context, List<ProfileFact> history) {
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
          const CardHead('History'),
          const SizedBox(height: 8),
          DividedColumn(
            children: [
              for (final f in history)
                Padding(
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
                ),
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
    required this.onEdit,
    required this.onExport,
    required this.onRetire,
    required this.onDelete,
  });

  final ProfileFact fact;
  final bool busy;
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
      if (fact.timesSeen > 1) 'seen ${fact.timesSeen}×',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            fact.text,
            style: context.text.body.copyWith(color: c.text),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tag(kindLabel),
              Text(meta, style: small(context, dim: true, size: 11)),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              _CompactAction(
                key: Key('fact-edit-${fact.id}'),
                label: 'Edit',
                color: c.textSoft,
                onTap: busy ? null : onEdit,
              ),
              _CompactAction(
                key: Key('fact-export-${fact.id}'),
                label: 'Export',
                color: c.textSoft,
                onTap: busy ? null : onExport,
              ),
              _CompactAction(
                key: Key('fact-retire-${fact.id}'),
                label: 'Retire',
                color: c.textMuted,
                onTap: busy ? null : onRetire,
              ),
              _CompactAction(
                key: Key('fact-delete-${fact.id}'),
                label: 'Delete',
                color: c.warn,
                onTap: busy ? null : onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompactAction extends StatelessWidget {
  const _CompactAction({
    super.key,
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
  const ReflectPrinciplesTab({super.key, required this.principles});

  final List<Principle> principles;

  @override
  Widget build(BuildContext context) {
    if (principles.isEmpty) {
      return const EmptyState(
        icon: AppIcons.reflect,
        title: 'No principles saved yet',
        message: 'Say "mark that as a principle" in chat to save your own rules verbatim. They stay separate from Digital Sumit guesses.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < principles.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          VCard(
            child: QuoteBlock(
              principles[i].text,
              footer: Row(
                children: [
                  Expanded(
                    child: Text(
                      factSourceLabel(principles[i].source),
                      style: small(context, dim: true, size: 11),
                    ),
                  ),
                  _CompactAction(
                    label: 'Export',
                    color: context.colors.textMuted,
                    onTap: () => safeCopyJson(
                      context,
                      principles[i].toFirestore(),
                      'Principle JSON copied.',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
