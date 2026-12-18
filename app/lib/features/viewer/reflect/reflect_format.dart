import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/widgets/app_icon.dart';
import '../../../core/clock.dart';
import '../../../core/formatters.dart';
import '../../../domain/journal.dart';
import '../../../domain/profile_fact.dart';
import '../../../domain/review.dart';
import '../widgets/viewer_page.dart';

final _monFmt = DateFormat('MMM');
final _monYearFmt = DateFormat('MMM yyyy');
final _fullMonthFmt = DateFormat('MMMM yyyy');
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
  Map<String, dynamic>? numbers,
) {
  if (numbers == null || numbers.isEmpty) return const [];
  final out = <({String label, String value})>[];
  for (final e in numbers.entries) {
    if (e.value is Map || e.value is List) continue;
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
  });

  final String label;
  final Color? background;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background ?? c.surface2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor ?? c.border),
      ),
      child: Text(
        label,
        style: context.text.chip.copyWith(color: color ?? c.textSoft),
      ),
    );
  }
}

class OneThingBanner extends StatelessWidget {
  const OneThingBanner({super.key, required this.label, required this.text});

  final String label;
  final String text;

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
          Text(
            label,
            style: context.text.overline.copyWith(
              color: c.accent,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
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
  const ReflectNumbersGrid({super.key, required this.numbers});

  final Map<String, dynamic> numbers;

  @override
  Widget build(BuildContext context) {
    final items = formatReviewNumbers(numbers);
    if (items.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    return VCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardHead('Numbers'),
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
