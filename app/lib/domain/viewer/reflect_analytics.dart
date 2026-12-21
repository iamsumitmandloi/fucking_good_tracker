import 'package:equatable/equatable.dart';
import 'package:intl/intl.dart';

import '../../core/clock.dart';
import '../event.dart';
import '../event_type.dart';
import '../journal.dart';
import '../review.dart';
import 'metrics.dart';
import 'viewer_events.dart';

enum ReviewOutcomeKind { done, partial, missed, unknown }

class ReviewOutcome extends Equatable {
  const ReviewOutcome(this.kind, this.label);
  final ReviewOutcomeKind kind;
  final String label;

  @override
  List<Object?> get props => [kind, label];
}

class ReviewPeriodAnalytics extends Equatable {
  const ReviewPeriodAnalytics({
    required this.days,
    required this.metrics,
    required this.previous,
    required this.trackedDays,
    this.outcome,
  });

  final List<String> days;
  final WeekMetrics metrics;
  final WeekMetrics? previous;
  final int trackedDays;
  final ReviewOutcome? outcome;

  @override
  List<Object?> get props => [days, metrics, previous, trackedDays, outcome];
}

/// Computes live period metrics and previous-period baseline for any [Review].
ReviewPeriodAnalytics analyzeReviewPeriod(
  Review review,
  List<Event> events, {
  String? today,
}) {
  final start = parseDate(review.periodStart);
  final end = parseDate(review.periodEnd);
  final days = <String>[];
  if (start != null && end != null && !end.isBefore(start)) {
    final span = end.difference(start).inDays;
    final capped = span > 366 ? 366 : span;
    for (var i = 0; i <= capped; i++) {
      final d = formatDate(start.add(Duration(days: i)));
      if (today == null || d.compareTo(today) <= 0) {
        days.add(d);
      }
    }
  }
  final effectiveDays = days.isEmpty ? [review.periodEnd] : days;
  final metrics = weekMetrics(events, effectiveDays);

  WeekMetrics? previous;
  if (start != null && end != null && !end.isBefore(start)) {
    final len = effectiveDays.length;
    final prevEnd = formatDate(start.subtract(const Duration(days: 1)));
    final prevStart = formatDate(start.subtract(Duration(days: len)));
    final prevDays = [for (var i = 0; i < len; i++) addDays(prevStart, i)];
    if (prevDays.isNotEmpty && prevEnd.compareTo(prevStart) >= 0) {
      final candidate = weekMetrics(events, prevDays);
      if (candidate.daysLogged > 0) {
        previous = candidate;
      }
    }
  }

  return ReviewPeriodAnalytics(
    days: effectiveDays,
    metrics: metrics,
    previous: previous,
    trackedDays: metrics.daysLogged,
    outcome: parseReviewOutcome(review),
  );
}

/// Extracts previous-change / yesterday-plan outcome from structured review sections.
ReviewOutcome? parseReviewOutcome(Review review) {
  String? doneText;
  String? helpText;
  for (final sec in review.sections) {
    final k = sec.label.trim().toLowerCase();
    if (k.contains('previous change done') ||
        k.contains("yesterday's plan") ||
        k.contains('yesterdays plan')) {
      doneText = sec.text.trim();
    } else if (k.contains('did it help')) {
      helpText = sec.text.trim();
    }
  }
  if (doneText == null || doneText.isEmpty) return null;
  final lower = doneText.toLowerCase();
  final helpLower = helpText?.toLowerCase() ?? '';

  ReviewOutcomeKind kind;
  String baseLabel;
  if (lower.startsWith('no data') ||
      lower.startsWith('unknown') ||
      lower.startsWith('n/a') ||
      lower == '—' ||
      lower == '-') {
    kind = ReviewOutcomeKind.unknown;
    baseLabel = 'Prior change: unknown';
  } else if (lower.startsWith('partial')) {
    kind = ReviewOutcomeKind.partial;
    baseLabel = 'Prior change: partial';
  } else if (lower.startsWith('not done') ||
      lower.startsWith('no') ||
      lower.startsWith('missed')) {
    kind = ReviewOutcomeKind.missed;
    baseLabel = 'Prior change: not done';
  } else if (lower.startsWith('done') || lower.startsWith('yes')) {
    kind = ReviewOutcomeKind.done;
    baseLabel = 'Prior change: done';
  } else {
    return null;
  }

  if (helpLower.startsWith('yes') || helpLower.contains('helped')) {
    return ReviewOutcome(kind, '$baseLabel · helped');
  }
  if (helpLower.startsWith('no') || helpLower.contains("didn't help")) {
    return ReviewOutcome(kind, '$baseLabel · no help');
  }
  return ReviewOutcome(kind, baseLabel);
}

final _dueFmt = DateFormat('EEE d MMM');

/// Returns the next due review note per docs/REVIEW_SYSTEM.md (weekly Sundays).
String nextReviewDueNote(String today) {
  final d = parseDate(today);
  if (d == null) return 'Weekly reviews run Sundays';
  final daysUntilSun = (DateTime.sunday - d.weekday) % 7;
  if (daysUntilSun == 0) return 'Weekly due today';
  final nextSun = d.add(Duration(days: daysUntilSun));
  return 'Next weekly ${_dueFmt.format(nextSun)}';
}

class MoodDayPoint extends Equatable {
  const MoodDayPoint({required this.journal, this.sleepH, this.cigs});

  final JournalEntry journal;
  final double? sleepH;
  final double? cigs;

  @override
  List<Object?> get props => [journal, sleepH, cigs];
}

/// Builds oldest-first points for the Mood & Rhythm chart across recent yaps.
List<MoodDayPoint> buildMoodPoints(
  List<JournalEntry> journals,
  List<Event> events, {
  int limit = 10,
}) {
  if (journals.isEmpty) return const [];
  final recent = journals.take(limit).toList().reversed.toList();
  final dates = {for (final j in recent) j.date}.toList()..sort();
  final metrics = weekMetrics(events, dates);
  final byDateIndex = <String, int>{
    for (var i = 0; i < metrics.days.length; i++) metrics.days[i]: i,
  };
  return [
    for (final j in recent)
      () {
        final idx = byDateIndex[j.date];
        return MoodDayPoint(
          journal: j,
          sleepH: idx == null ? null : metrics.sleep[idx],
          cigs: idx == null ? null : metrics.cigs[idx],
        );
      }(),
  ];
}

class YapNextDayProof extends Equatable {
  const YapNextDayProof({
    required this.nextDate,
    this.sleepH,
    this.cigs,
    this.studyMin,
    this.steps,
  });

  final String nextDate;
  final double? sleepH;
  final double? cigs;
  final int? studyMin;
  final double? steps;

  bool get hasAny =>
      sleepH != null || cigs != null || studyMin != null || steps != null;

  @override
  List<Object?> get props => [nextDate, sleepH, cigs, studyMin, steps];
}

/// Summarizes factual logged signals on the day after [yapDate] (no guesses).
YapNextDayProof? yapNextDayProof(String yapDate, List<Event> events) {
  if (parseDate(yapDate) == null) return null;
  final nextDate = addDays(yapDate, 1);
  final wm = weekMetrics(events, [nextDate]);
  final dayEvents = byDate(events)[nextDate] ?? const <Event>[];
  final studyRows = dayEvents
      .where((e) => e.type == EventType.study && e.qty != null)
      .toList();
  final studyMin = studyRows.isEmpty
      ? null
      : studyRows.fold<int>(0, (a, e) => a + e.qty!.round());

  final proof = YapNextDayProof(
    nextDate: nextDate,
    sleepH: wm.sleep.isEmpty ? null : wm.sleep.first,
    cigs: wm.cigs.isEmpty ? null : wm.cigs.first,
    studyMin: studyMin,
    steps: wm.steps.isEmpty ? null : wm.steps.first,
  );
  return proof.hasAny ? proof : null;
}
