import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_icon.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/commitment.dart';
import '../../../domain/journal.dart';
import '../../../domain/profile_fact.dart';
import '../../../domain/review.dart';
import '../../../domain/viewer/metrics.dart';
import '../../../domain/viewer/reflect_analytics.dart';
import '../viewer_cubit.dart';
import '../widgets/viewer_page.dart';

final _monFmt = DateFormat('MMM');
final _monYearFmt = DateFormat('MMM yyyy');
final _fullMonthFmt = DateFormat('MMMM yyyy');
final _dayMonFmt = DateFormat('d MMM');
final _dayMonYearFmt = DateFormat('d MMM yyyy');

String reviewPeriodLabel(Review r) {
  final s = parseDate(r.periodStart);
  final e = parseDate(r.periodEnd);
  if (s == null || e == null) return '${r.periodStart} – ${r.periodEnd}';
  if (r.level == ReviewLevel.daily || r.periodStart == r.periodEnd) {
    return '${dayHeader(s)} ${s.year}';
  }
  if (r.level == ReviewLevel.yearly ||
      (s.year == e.year &&
          s.month == 1 &&
          s.day == 1 &&
          e.month == 12 &&
          e.day == 31)) {
    return '${s.year}';
  }
  if (r.level == ReviewLevel.monthly ||
      (s.year == e.year &&
          s.month == e.month &&
          s.day == 1 &&
          e.day == DateTime.utc(e.year, e.month + 1, 0).day)) {
    return _fullMonthFmt.format(s);
  }
  if (s.year == e.year && s.month == e.month) {
    return '${s.day} – ${e.day} ${_monYearFmt.format(e)}';
  }
  if (s.year == e.year) {
    return '${s.day} ${_monFmt.format(s)} – ${e.day} ${_monYearFmt.format(e)}';
  }
  return '${_dayMonYearFmt.format(s)} – ${_dayMonYearFmt.format(e)}';
}

String yapDateLabel(String date) {
  final d = parseDate(date);
  return d == null ? date : dayHeader(d);
}

String shortDayLabel(String date) {
  final d = parseDate(date);
  return d == null ? date : _dayMonFmt.format(d);
}

String writtenTimeMeta(DateTime? utc) {
  if (utc == null) return '';
  final ist = utc.toUtc().add(istOffset);
  return '${_dayMonYearFmt.format(ist)}, ${formatTime(ist)} IST';
}

String? writtenClockIst(DateTime? utc) {
  if (utc == null) return null;
  return formatTime(utc.toUtc().add(istOffset));
}

String reviewMetaLine(Review r) {
  if (r.migratedFromSheet && r.writtenAt == null) {
    return 'Migrated from sheet';
  }
  final writtenAtText = writtenTimeMeta(r.writtenAt ?? r.createdAt);
  final parts = <String>[
    if (writtenAtText.isNotEmpty) 'Written $writtenAtText',
    if (r.writtenBy.trim().isNotEmpty) 'by ${r.writtenBy}',
  ];
  return parts.join(' ');
}

String? reviewListClock(Review r) {
  if (r.writtenAt != null) return writtenClockIst(r.writtenAt);
  if (r.migratedFromSheet) return null;
  return writtenClockIst(r.createdAt);
}

TextStyle reflectProseStyle(BuildContext context, {Color? color}) =>
    context.text.body.copyWith(
      fontWeight: FontWeight.w400,
      height: 1.45,
      color: color ?? context.colors.text,
    );

Review? dailyReviewFor(List<Review> reviews, String date) {
  for (final r in reviews) {
    if (r.level == ReviewLevel.daily && r.periodEnd == date) return r;
  }
  return null;
}

JournalEntry? journalForDate(List<JournalEntry> journals, String date) {
  for (final j in journals) {
    if (j.date == date) return j;
  }
  return null;
}

Review? findReviewById(List<Review> reviews, String id) {
  for (final r in reviews) {
    if (r.id == id) return r;
  }
  return null;
}

JournalEntry? findJournalById(List<JournalEntry> journals, String id) {
  for (final j in journals) {
    if (j.id == id) return j;
  }
  return null;
}

void openDayInViewer(BuildContext context, String date) {
  if (parseDate(date) == null) return;
  context.read<ViewerCubit>().showDay(date);
  context.go('/day');
}

String factSourceLabel(FactSource source) {
  final d = parseDate(source.date);
  final datePart = d == null ? source.date : _dayMonYearFmt.format(d);
  final extra = source.label?.trim();
  if (extra != null && extra.isNotEmpty) {
    return datePart.isEmpty ? extra : '$extra · $datePart';
  }
  return datePart.isEmpty ? source.type : '${source.type} · $datePart';
}

const _knownNumberLabels = <String, String>{
  'cigs': 'Cigs',
  'cigs_avg': 'Cigs / day',
  'cigsAvg': 'Cigs / day',
  'sleepH': 'Sleep',
  'sleep_h': 'Sleep',
  'spendInr': 'Spend',
  'spend_inr': 'Spend',
  'proteinG': 'Protein',
  'protein_g': 'Protein',
  'studyH': 'Study',
  'study_h': 'Study',
  'steps': 'Steps',
  'weightKg': 'Weight',
  'weight_kg': 'Weight',
  'events': 'Events',
  'days': 'Days',
};

const _kpiCoveredNumberKeys = <String>{
  'cigs',
  'cigs_avg',
  'cigsavg',
  'sleeph',
  'sleep_h',
  'spendinr',
  'spend_inr',
  'steps',
};

String _humanizeKey(String raw) {
  final known = _knownNumberLabels[raw];
  if (known != null) return known;
  final spaced = raw
      .replaceAll('_', ' ')
      .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .trim();
  if (spaced.isEmpty) return raw;
  return '${spaced[0].toUpperCase()}${spaced.substring(1)}';
}

String _formatNumberEntry(String key, Object? value) {
  if (value == null) return dash;
  final lower = key.toLowerCase();
  if (value is num) {
    if (lower.contains('inr') || lower.contains('spend')) {
      return rupees(value);
    }
    if (lower == 'sleeph' || lower == 'sleep_h' || lower.endsWith('_h')) {
      return '${trimNum(value)} h';
    }
    if (lower.contains('proteing') || lower.endsWith('_g')) {
      return '${trimNum(value, digits: 0)} g';
    }
    if (lower.contains('weight')) {
      return '${trimNum(value)} kg';
    }
    return trimNum(value);
  }
  if (value is bool) return value ? 'yes' : 'no';
  final s = '$value'.trim();
  return s.isEmpty ? dash : s;
}

List<({String label, String value})> formatReviewNumbers(
  Map<String, dynamic>? numbers, {
  bool excludePrimaryKpis = false,
}) {
  if (numbers == null || numbers.isEmpty) return const [];
  final out = <({String label, String value})>[];
  for (final e in numbers.entries) {
    if (e.value is Map || e.value is List) continue;
    if (excludePrimaryKpis &&
        _kpiCoveredNumberKeys.contains(e.key.toLowerCase())) {
      continue;
    }
    out.add((
      label: _humanizeKey(e.key),
      value: _formatNumberEntry(e.key, e.value),
    ));
  }
  return out;
}

Future<void> safeCopyJson(
  BuildContext context,
  Object data,
  String message,
) async {
  const encoder = JsonEncoder.withIndent('  ');
  await Clipboard.setData(ClipboardData(text: encoder.convert(data)));
  if (!context.mounted) return;
  showReflectSnackBar(context, message);
}

void showReflectSnackBar(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final c = context.colors;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: context.text.caption.copyWith(color: isError ? c.warn : c.text),
      ),
      backgroundColor: c.surface2,
    ),
  );
}

Future<bool> showReflectConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final c = context.colors;
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surface,
      title: Text(title, style: context.text.h2),
      content: Text(body, style: context.text.body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(
            confirmLabel,
            style: TextStyle(color: destructive ? c.warn : c.accent),
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> showReflectTextDialog(
  BuildContext context, {
  required String title,
  required String label,
  String initialText = '',
  String confirmLabel = 'Save',
  bool allowEmpty = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ReflectTextDialog(
      title: title,
      label: label,
      initialText: initialText,
      confirmLabel: confirmLabel,
      allowEmpty: allowEmpty,
    ),
  );
}

class _ReflectTextDialog extends StatefulWidget {
  const _ReflectTextDialog({
    required this.title,
    required this.label,
    required this.initialText,
    required this.confirmLabel,
    required this.allowEmpty,
  });

  final String title;
  final String label;
  final String initialText;
  final String confirmLabel;
  final bool allowEmpty;

  @override
  State<_ReflectTextDialog> createState() => _ReflectTextDialogState();
}

class _ReflectTextDialogState extends State<_ReflectTextDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AlertDialog(
      backgroundColor: c.surface,
      title: Text(widget.title, style: context.text.h2),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 2,
        maxLines: 5,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            final text = _controller.text.trim();
            if (!widget.allowEmpty && text.isEmpty) return;
            Navigator.of(context).pop(text);
          },
          child: Text(widget.confirmLabel, style: TextStyle(color: c.accent)),
        ),
      ],
    );
  }
}

class ReflectPill extends StatelessWidget {
  const ReflectPill(
    this.label, {
    super.key,
    this.background,
    this.color,
    this.borderColor,
    this.dotColor,
    this.onTap,
  });

  final String label;
  final Color? background;
  final Color? color;
  final Color? borderColor;
  final Color? dotColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final box = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background ?? c.surface2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor ?? c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: context.text.chip.copyWith(color: color ?? c.textSoft),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(widthFactor: 1, child: box),
        ),
      ),
    );
  }
}

/// Interactive pill chip with >= 44 px height for clickable links & evidence dates.
class ReflectLinkChip extends StatelessWidget {
  const ReflectLinkChip({
    super.key,
    required this.label,
    required this.onTap,
    this.accent = false,
    this.dotColor,
  });

  final String label;
  final VoidCallback onTap;
  final bool accent;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: accent ? c.accentWell : c.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: accent ? c.accent.withValues(alpha: 0.45) : c.borderStrong,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dotColor != null) ...[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: context.text.caption.copyWith(
                    color: accent ? c.accent : c.textSoft,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                AppIcon(
                  AppIcons.chevron,
                  size: 13,
                  color: accent ? c.accent : c.textDim,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Status badge for prior-period change follow-through (Done / Partial / Missed / Unknown).
class ReflectOutcomePill extends StatelessWidget {
  const ReflectOutcomePill({super.key, required this.outcome});

  final ReviewOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final series = context.series;
    final (
      Color bg,
      Color border,
      Color dot,
      Color fg,
    ) = switch (outcome.kind) {
      ReviewOutcomeKind.done => (
        c.accentWell,
        c.accent.withValues(alpha: 0.45),
        series.food,
        c.text,
      ),
      ReviewOutcomeKind.partial => (
        c.warnWell,
        c.warnBorder,
        c.warn,
        c.textSoft,
      ),
      ReviewOutcomeKind.missed => (
        c.warnWell,
        c.warnBorder,
        series.smoke,
        c.warn,
      ),
      ReviewOutcomeKind.unknown => (
        c.surface2,
        c.border,
        c.textDim,
        c.textMuted,
      ),
    };
    return ReflectPill(
      outcome.label,
      background: bg,
      borderColor: border,
      dotColor: dot,
      color: fg,
    );
  }
}

/// Compact 4-dot metric strip on review list cards (text stays neutral; swatches carry series color).
class ReviewMiniMetricsRow extends StatelessWidget {
  const ReviewMiniMetricsRow({super.key, required this.metrics});

  final WeekMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.series;
    final items = <(Color, String)>[
      (
        s.smoke,
        metrics.cigAvg == null ? dash : '${trimNum(metrics.cigAvg)} cigs/d',
      ),
      (
        s.sleep,
        metrics.sleepAvg == null ? dash : '${trimNum(metrics.sleepAvg)} h',
      ),
      (
        s.money,
        metrics.burnAvg == null ? dash : '${rupeesCompact(metrics.burnAvg)}/d',
      ),
      (
        c.textSoft,
        metrics.stepsAvg == null
            ? dash
            : '${(metrics.stepsAvg! / 1000).toStringAsFixed(1)}k steps',
      ),
    ];

    return Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final item in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: item.$2 == dash ? s.missing : item.$1,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                item.$2,
                style: small(
                  context,
                  dim: item.$2 == dash,
                  size: 11,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
      ],
    );
  }
}

/// Cross-tab Reflection Pulse bar surfacing pending guesses, unlogged mentions, and next cadence.
class ReflectPulseStrip extends StatelessWidget {
  const ReflectPulseStrip({
    super.key,
    required this.pendingGuesses,
    required this.pendingMentions,
    required this.dueNote,
    this.onTapGuesses,
    this.onTapMentions,
  });

  final int pendingGuesses;
  final int pendingMentions;
  final String dueNote;
  final VoidCallback? onTapGuesses;
  final VoidCallback? onTapMentions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (pendingGuesses > 0)
          _PulseButton(
            key: const Key('pulse-guesses'),
            dotColor: c.warn,
            label:
                '$pendingGuesses ${pendingGuesses == 1 ? 'guess' : 'guesses'} to review',
            highlight: true,
            onTap: onTapGuesses,
          ),
        if (pendingMentions > 0)
          _PulseButton(
            key: const Key('pulse-mentions'),
            dotColor: c.info,
            label:
                '$pendingMentions unlogged ${pendingMentions == 1 ? 'mention' : 'mentions'}',
            onTap: onTapMentions,
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.border),
          ),
          child: Text(dueNote, style: small(context, size: 11.5)),
        ),
      ],
    );
  }
}

class _PulseButton extends StatelessWidget {
  const _PulseButton({
    super.key,
    required this.dotColor,
    required this.label,
    this.highlight = false,
    this.onTap,
  });

  final Color dotColor;
  final String label;
  final bool highlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: highlight ? c.warnWell : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: highlight ? c.warnBorder : c.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: context.text.caption.copyWith(
                    color: highlight ? c.warn : c.textSoft,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Active standing commitments bar rendered when commitments exist in Firestore.
class ActiveCommitmentsStrip extends StatelessWidget {
  const ActiveCommitmentsStrip({super.key, required this.commitments});

  final List<Commitment> commitments;

  @override
  Widget build(BuildContext context) {
    final active = [
      for (final c in commitments)
        if (c.isActive) c,
    ];
    if (active.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    return VCard(
      key: const Key('reflect-commitments-card'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead(
            'Standing commitments',
            note: '${active.length} active · managed in chat',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final item in active)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.surface2,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: c.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          item.text,
                          style: context.text.caption.copyWith(
                            color: c.text,
                            fontWeight: FontWeight.w500,
                          ),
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

/// 9-segment horizontal meter for Yap mood (1..9).
class MoodSegmentsBar extends StatelessWidget {
  const MoodSegmentsBar({super.key, required this.mood});

  final int mood;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final clamped = mood.clamp(1, 9);
    return Row(
      children: [
        Text('Mood', style: small(context, size: 12)),
        const SizedBox(width: 10),
        Expanded(
          child: Row(
            children: [
              for (var i = 1; i <= 9; i++) ...[
                if (i > 1) const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: i <= clamped ? c.text : c.track,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '$clamped/9',
          style: context.text.label.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Mood & Rhythm visual timeline strip across recent yaps.
class MoodRhythmStrip extends StatelessWidget {
  const MoodRhythmStrip({
    super.key,
    required this.points,
    this.selectedId,
    this.cigBudget = 5,
    this.onSelect,
  });

  final List<MoodDayPoint> points;
  final String? selectedId;
  final int cigBudget;
  final ValueChanged<JournalEntry>? onSelect;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    final s = context.series;

    return VCard(
      key: const Key('yap-mood-rhythm-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHead(
            'Mood & rhythm',
            note: '1–9 mood · sleep & smoking markers · tap a day',
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 84,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final pt in points)
                  Expanded(
                    child: _MoodSlot(
                      point: pt,
                      selected: pt.journal.id == selectedId,
                      cigBudget: cigBudget,
                      onTap: onSelect == null
                          ? null
                          : () => onSelect!(pt.journal),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: s.sleep,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text('Sleep logged', style: small(context, dim: true)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: s.smoke,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text('Cigs > $cigBudget', style: small(context, dim: true)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.borderStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text('Mood not rated', style: small(context, dim: true)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MoodSlot extends StatelessWidget {
  const _MoodSlot({
    required this.point,
    required this.selected,
    required this.cigBudget,
    this.onTap,
  });

  final MoodDayPoint point;
  final bool selected;
  final int cigBudget;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.series;
    final j = point.journal;
    final mood = j.mood;
    final barH = mood == null ? 4.0 : math.max(10.0, (mood / 9.0) * 40.0);
    final hasSleep = point.sleepH != null;
    final overCigs = point.cigs != null && point.cigs! > cigBudget;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                mood == null ? dash : '$mood',
                style: small(context, dim: mood == null, size: 10),
              ),
              const SizedBox(height: 3),
              Container(
                width: 22,
                height: barH,
                decoration: BoxDecoration(
                  color: mood == null
                      ? s.missing
                      : c.text.withValues(alpha: 0.25 + (mood / 9) * 0.72),
                  borderRadius: BorderRadius.circular(5),
                  border: selected
                      ? Border.all(color: c.accent, width: 1.5)
                      : null,
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (hasSleep)
                      Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          color: s.sleep,
                          shape: BoxShape.circle,
                        ),
                      ),
                    if (hasSleep && overCigs) const SizedBox(width: 2),
                    if (overCigs)
                      Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          color: s.smoke,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                shortDayLabel(j.date),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small(
                  context,
                  dim: !selected,
                  size: 10,
                ).copyWith(color: selected ? c.accent : null),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OneThingBanner extends StatelessWidget {
  const OneThingBanner({
    super.key,
    required this.label,
    required this.text,
    this.trailing,
  });

  final String label;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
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
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                label,
                style: context.text.overline.copyWith(
                  color: c.accent,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(text, style: reflectProseStyle(context)),
        ],
      ),
    );
  }
}

class QuoteBlock extends StatelessWidget {
  const QuoteBlock(this.text, {super.key, this.footer});

  final String text;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: c.accent, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(text, style: reflectProseStyle(context)),
          if (footer != null) ...[const SizedBox(height: 6), footer!],
        ],
      ),
    );
  }
}

/// Shared detail screen container with accessible back bar (`Day` or `Reflect`).
class ReflectDetailScaffold extends StatelessWidget {
  const ReflectDetailScaffold({
    super.key,
    required this.backLabel,
    required this.fallbackLocation,
    required this.children,
  });

  final String backLabel;
  final String fallbackLocation;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go(fallbackLocation);
                      }
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppIcon(
                              AppIcons.chevronLeft,
                              size: 18,
                              color: c.accent,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              backLabel,
                              style: context.text.label.copyWith(
                                color: c.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ReflectNumbersGrid extends StatelessWidget {
  const ReflectNumbersGrid({
    super.key,
    required this.numbers,
    this.excludePrimaryKpis = false,
  });

  final Map<String, dynamic> numbers;
  final bool excludePrimaryKpis;

  @override
  Widget build(BuildContext context) {
    final items = formatReviewNumbers(
      numbers,
      excludePrimaryKpis: excludePrimaryKpis,
    );
    if (items.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead(excludePrimaryKpis ? 'More review numbers' : 'Numbers'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in items)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: c.surface2,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.label,
                        style: small(context, dim: true, size: 11),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.value,
                        style: context.text.statS.copyWith(color: c.text),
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
