import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../core/cells.dart';

enum ReviewLevel {
  daily('daily', 'Daily', 'daily'),
  weekly('weekly', 'Weekly', 'weekly'),
  biweekly('biweekly', 'Bi-weekly', 'bi-weekly'),
  monthly('monthly', 'Monthly', 'monthly'),
  quarterly('quarterly', 'Quarterly', 'quarterly'),
  halfyearly('halfyearly', 'Half-yearly', 'half-yearly'),
  yearly('yearly', 'Yearly', 'yearly');

  const ReviewLevel(this.wire, this.label, this.badge);
  final String wire;
  final String label;
  final String badge;

  static ReviewLevel? tryParse(Object? raw) {
    final key = cellStrOrNull(raw)?.toLowerCase().replaceAll('-', '');
    for (final lv in values) {
      if (lv.wire == key) return lv;
    }
    return null;
  }
}

class ReviewSection extends Equatable {
  const ReviewSection({required this.label, required this.text});

  final String label;
  final String text;

  static ReviewSection? tryFromMap(Object? raw) {
    final m = cellMap(raw);
    if (m == null) return null;
    final label = cellStrOrNull(m['label']);
    final text = cellStrOrNull(m['text']);
    if (label == null || text == null) return null;
    return ReviewSection(label: label, text: text);
  }

  Map<String, dynamic> toMap() => {'label': label, 'text': text};

  @override
  List<Object?> get props => [label, text];
}

class ReviewInputs extends Equatable {
  const ReviewInputs({
    this.eventCount = 0,
    this.journalIds = const [],
    this.lowerReviewIds = const [],
    this.note,
  });

  final int eventCount;
  final List<String> journalIds;
  final List<String> lowerReviewIds;
  final String? note;

  static ReviewInputs fromMap(Object? raw) {
    final m = cellMap(raw);
    if (m == null) return const ReviewInputs();
    return ReviewInputs(
      eventCount: cellInt(m['eventCount'] ?? m['event_count']) ?? 0,
      journalIds: List.unmodifiable(
        cellStringList(m['journalIds'] ?? m['journal_ids']),
      ),
      lowerReviewIds: List.unmodifiable(
        cellStringList(m['lowerReviewIds'] ?? m['lower_review_ids']),
      ),
      note: cellStrOrNull(m['note']),
    );
  }

  Map<String, dynamic> toMap() => {
    'eventCount': eventCount,
    'journalIds': journalIds,
    'lowerReviewIds': lowerReviewIds,
    'note': ?note,
  };

  @override
  List<Object?> get props => [eventCount, journalIds, lowerReviewIds, note];
}

/// Review across any cadence stored at `users/{uid}/reviews/{reviewId}`.
class Review extends Equatable {
  const Review({
    required this.id,
    required this.level,
    required this.periodStart,
    required this.periodEnd,
    required this.writtenBy,
    required this.body,
    required this.oneThing,
    required this.hasJournal,
    this.writtenAt,
    this.sections = const [],
    this.numbers,
    this.inputs = const ReviewInputs(),
    this.migratedFromSheet = false,
    this.createdAt,
    this.editedAt,
  });

  final String id;
  final ReviewLevel level;
  final String periodStart;
  final String periodEnd;
  final DateTime? writtenAt;
  final String writtenBy;
  final String body;
  final List<ReviewSection> sections;
  final Map<String, dynamic>? numbers;
  final String oneThing;
  final bool hasJournal;
  final ReviewInputs inputs;
  final bool migratedFromSheet;
  final DateTime? createdAt;
  final DateTime? editedAt;

  static Review? fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    if (d == null) return null;
    return fromMap(d, id: cellStrOrNull(d['id']) ?? doc.id);
  }

  static Review? fromMap(Map<String, dynamic> d, {String? id}) {
    final resolvedId = cellStrOrNull(id ?? d['id']);
    final level = ReviewLevel.tryParse(d['level']);
    final periodStart = cellDate(d['periodStart'] ?? d['period_start']);
    final periodEnd = cellDate(d['periodEnd'] ?? d['period_end']);
    if (resolvedId == null ||
        level == null ||
        periodStart == null ||
        periodEnd == null) {
      return null;
    }

    final rawSections = d['sections'];
    final sections = <ReviewSection>[
      if (rawSections is Iterable)
        for (final s in rawSections) ?ReviewSection.tryFromMap(s),
    ];

    return Review(
      id: resolvedId,
      level: level,
      periodStart: periodStart,
      periodEnd: periodEnd,
      writtenAt: cellTimestamp(d['writtenAt'] ?? d['written_at']),
      writtenBy: cellStrOrNull(d['writtenBy'] ?? d['written_by']) ?? 'agent',
      body: cellStr(d['body']),
      sections: List.unmodifiable(sections),
      numbers: cellMap(d['numbers']),
      oneThing: cellStr(d['oneThing'] ?? d['one_thing']),
      hasJournal: cellBool(d['hasJournal'] ?? d['has_journal']),
      inputs: ReviewInputs.fromMap(d['inputs']),
      migratedFromSheet: cellBool(
        d['migratedFromSheet'] ?? d['migrated_from_sheet'],
      ),
      createdAt: cellTimestamp(d['createdAt'] ?? d['created_at']),
      editedAt: cellTimestamp(d['editedAt'] ?? d['edited_at']),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'level': level.wire,
    'periodStart': periodStart,
    'periodEnd': periodEnd,
    if (writtenAt != null) 'writtenAt': writtenAt!.toUtc().toIso8601String(),
    'writtenBy': writtenBy,
    'body': body,
    if (sections.isNotEmpty) 'sections': [for (final s in sections) s.toMap()],
    'numbers': ?numbers,
    'oneThing': oneThing,
    'hasJournal': hasJournal,
    'inputs': inputs.toMap(),
    'migratedFromSheet': migratedFromSheet,
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    if (editedAt != null) 'editedAt': editedAt!.toUtc().toIso8601String(),
  };

  @override
  List<Object?> get props => [
    id,
    level,
    periodStart,
    periodEnd,
    writtenAt,
    writtenBy,
    body,
    sections,
    numbers,
    oneThing,
    hasJournal,
    inputs,
    migratedFromSheet,
    createdAt,
    editedAt,
  ];
}

int compareReviews(Review a, Review b) {
  final endCmp = b.periodEnd.compareTo(a.periodEnd);
  if (endCmp != 0) return endCmp;
  final startCmp = b.periodStart.compareTo(a.periodStart);
  if (startCmp != 0) return startCmp;
  final aMs = (a.writtenAt ?? a.createdAt)?.millisecondsSinceEpoch ?? 0;
  final bMs = (b.writtenAt ?? b.createdAt)?.millisecondsSinceEpoch ?? 0;
  return bMs.compareTo(aMs);
}
