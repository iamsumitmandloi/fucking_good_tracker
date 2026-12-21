import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../core/cells.dart';

enum ProfileFactSection {
  goals('goals', 'GOALS'),
  valuesSection('values', 'VALUES'),
  preferences('preferences', 'PREFERENCES'),
  career('career', 'CAREER'),
  finances('finances', 'FINANCES'),
  health('health', 'HEALTH'),
  people('people', 'PEOPLE'),
  triggers('triggers', 'TRIGGERS'),
  whatHelps('what_helps', 'WHAT HELPS'),
  strengths('strengths', 'STRENGTHS'),
  limits('limits', 'LIMITS'),
  patterns('patterns', 'PATTERNS');

  const ProfileFactSection(this.wire, this.heading);
  final String wire;
  final String heading;

  static ProfileFactSection? tryParse(Object? raw) {
    final key = cellStrOrNull(raw)?.toLowerCase();
    for (final s in values) {
      if (s.wire == key) return s;
    }
    return null;
  }
}

enum ProfileFactConfidence {
  high('high'),
  medium('medium'),
  low('low');

  const ProfileFactConfidence(this.wire);
  final String wire;

  static ProfileFactConfidence? tryParse(Object? raw) {
    final key = cellStrOrNull(raw)?.toLowerCase();
    for (final c in values) {
      if (c.wire == key) return c;
    }
    return null;
  }
}

enum ProfileFactKind {
  stated('stated'),
  inferred('inferred');

  const ProfileFactKind(this.wire);
  final String wire;

  static ProfileFactKind tryParse(Object? raw) {
    return cellStrOrNull(raw)?.toLowerCase() == 'stated'
        ? ProfileFactKind.stated
        : ProfileFactKind.inferred;
  }
}

enum ProfileFactStatus {
  proposed('proposed'),
  confirmed('confirmed'),
  retired('retired');

  const ProfileFactStatus(this.wire);
  final String wire;

  static ProfileFactStatus tryParse(Object? raw) {
    final key = cellStrOrNull(raw)?.toLowerCase();
    return switch (key) {
      'confirmed' => ProfileFactStatus.confirmed,
      'retired' => ProfileFactStatus.retired,
      _ => ProfileFactStatus.proposed,
    };
  }
}

class FactSource extends Equatable {
  const FactSource({
    required this.type,
    required this.date,
    this.id,
    this.label,
  });

  final String type;
  final String? id;
  final String date;
  final String? label;

  static FactSource fromMap(Object? raw) {
    final m = cellMap(raw);
    if (m == null) {
      return const FactSource(type: 'chat', date: '');
    }
    return FactSource(
      type: cellStrOrNull(m['type']) ?? 'chat',
      id: cellStrOrNull(m['id']),
      date: cellDate(m['date']) ?? cellStr(m['date']),
      label: cellStrOrNull(m['label']),
    );
  }

  Map<String, dynamic> toMap() => {
    'type': type,
    'id': ?id,
    'date': date,
    'label': ?label,
  };

  @override
  List<Object?> get props => [type, id, date, label];
}

/// One Digital Sumit fact stored at `users/{uid}/profile_facts/{factId}`.
class ProfileFact extends Equatable {
  const ProfileFact({
    required this.id,
    required this.section,
    required this.text,
    required this.kind,
    required this.status,
    required this.source,
    this.confidence,
    this.note,
    this.createdAt,
    this.confirmedAt,
    this.lastSeenAt,
    this.validFrom,
    this.validTo,
    this.supersededBy,
    this.retiredReason,
    this.evidence = const [],
    this.timesSeen = 1,
    this.editedAt,
  });

  final String id;
  final ProfileFactSection section;
  final String text;
  final ProfileFactKind kind;
  final ProfileFactStatus status;
  final ProfileFactConfidence? confidence;
  final String? note;
  final FactSource source;
  final DateTime? createdAt;
  final DateTime? confirmedAt;
  final DateTime? lastSeenAt;
  final String? validFrom;
  final String? validTo;
  final String? supersededBy;
  final String? retiredReason;
  final List<String> evidence;
  final int timesSeen;
  final DateTime? editedAt;

  static ProfileFact? fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data();
    if (d == null) return null;
    return fromMap(d, id: cellStrOrNull(d['id']) ?? doc.id);
  }

  static ProfileFact? fromMap(Map<String, dynamic> d, {String? id}) {
    final resolvedId = cellStrOrNull(id ?? d['id']);
    final section = ProfileFactSection.tryParse(d['section']);
    final text = cellStrOrNull(d['text']);
    if (resolvedId == null || section == null || text == null) return null;
    return ProfileFact(
      id: resolvedId,
      section: section,
      text: text,
      kind: ProfileFactKind.tryParse(d['kind']),
      status: ProfileFactStatus.tryParse(d['status']),
      confidence: ProfileFactConfidence.tryParse(d['confidence']),
      note: cellStrOrNull(d['note']),
      source: FactSource.fromMap(d['source']),
      createdAt: cellTimestamp(d['createdAt'] ?? d['created_at']),
      confirmedAt: cellTimestamp(d['confirmedAt'] ?? d['confirmed_at']),
      lastSeenAt: cellTimestamp(d['lastSeenAt'] ?? d['last_seen_at']),
      validFrom: cellStrOrNull(d['validFrom'] ?? d['valid_from']),
      validTo: cellStrOrNull(d['validTo'] ?? d['valid_to']),
      supersededBy: cellStrOrNull(d['supersededBy'] ?? d['superseded_by']),
      retiredReason: cellStrOrNull(d['retiredReason'] ?? d['retired_reason']),
      evidence: List.unmodifiable(cellStringList(d['evidence'])),
      timesSeen: cellInt(d['timesSeen'] ?? d['times_seen']) ?? 1,
      editedAt: cellTimestamp(d['editedAt'] ?? d['edited_at']),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'section': section.wire,
    'text': text,
    'kind': kind.wire,
    'status': status.wire,
    if (confidence != null) 'confidence': confidence!.wire,
    'note': ?note,
    'source': source.toMap(),
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    if (confirmedAt != null)
      'confirmedAt': confirmedAt!.toUtc().toIso8601String(),
    if (lastSeenAt != null) 'lastSeenAt': lastSeenAt!.toUtc().toIso8601String(),
    'validFrom': ?validFrom,
    'validTo': ?validTo,
    'supersededBy': ?supersededBy,
    'retiredReason': ?retiredReason,
    'evidence': evidence,
    'timesSeen': timesSeen,
    if (editedAt != null) 'editedAt': editedAt!.toUtc().toIso8601String(),
  };

  @override
  List<Object?> get props => [
    id,
    section,
    text,
    kind,
    status,
    confidence,
    note,
    source,
    createdAt,
    confirmedAt,
    lastSeenAt,
    validFrom,
    validTo,
    supersededBy,
    retiredReason,
    evidence,
    timesSeen,
    editedAt,
  ];
}

int compareProfileFacts(ProfileFact a, ProfileFact b) {
  final aMs =
      (a.lastSeenAt ?? a.confirmedAt ?? a.createdAt)?.millisecondsSinceEpoch ??
      0;
  final bMs =
      (b.lastSeenAt ?? b.confirmedAt ?? b.createdAt)?.millisecondsSinceEpoch ??
      0;
  if (aMs != bMs) return bMs.compareTo(aMs);
  return b.timesSeen.compareTo(a.timesSeen);
}

/// User-dictated principle stored at `users/{uid}/principles/{principleId}`.
class Principle extends Equatable {
  const Principle({
    required this.id,
    required this.text,
    required this.source,
    this.createdAt,
    this.editedAt,
  });

  final String id;
  final String text;
  final FactSource source;
  final DateTime? createdAt;
  final DateTime? editedAt;

  static Principle? fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    if (d == null) return null;
    return fromMap(d, id: cellStrOrNull(d['id']) ?? doc.id);
  }

  static Principle? fromMap(Map<String, dynamic> d, {String? id}) {
    final resolvedId = cellStrOrNull(id ?? d['id']);
    final text = cellStrOrNull(d['text']);
    if (resolvedId == null || text == null) return null;
    return Principle(
      id: resolvedId,
      text: text,
      source: FactSource.fromMap(d['source']),
      createdAt: cellTimestamp(d['createdAt'] ?? d['created_at']),
      editedAt: cellTimestamp(d['editedAt'] ?? d['edited_at']),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'text': text,
    'source': source.toMap(),
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    if (editedAt != null) 'editedAt': editedAt!.toUtc().toIso8601String(),
  };

  @override
  List<Object?> get props => [id, text, source, createdAt, editedAt];
}

int comparePrinciples(Principle a, Principle b) {
  final aMs = a.createdAt?.millisecondsSinceEpoch ?? 0;
  final bMs = b.createdAt?.millisecondsSinceEpoch ?? 0;
  if (aMs != bMs) return aMs.compareTo(bMs);
  return a.id.compareTo(b.id);
}

/// Generated summary page stored at `users/{uid}/profile/summary`.
class ProfileSummary extends Equatable {
  const ProfileSummary({
    this.id = 'summary',
    required this.text,
    this.factCount = 0,
    this.factIds = const [],
    this.updatedAt,
    this.updatedBy,
  });

  final String id;
  final String text;
  final int factCount;
  final List<String> factIds;
  final DateTime? updatedAt;
  final String? updatedBy;

  static ProfileSummary? fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data();
    if (d == null) return null;
    return fromMap(d, id: cellStrOrNull(d['id']) ?? doc.id);
  }

  static ProfileSummary? fromMap(Map<String, dynamic> d, {String? id}) {
    final text = cellStrOrNull(d['text']);
    if (text == null) return null;
    return ProfileSummary(
      id: cellStrOrNull(id ?? d['id']) ?? 'summary',
      text: text,
      factCount: cellInt(d['factCount'] ?? d['fact_count']) ?? 0,
      factIds: List.unmodifiable(cellStringList(d['factIds'] ?? d['fact_ids'])),
      updatedAt: cellTimestamp(d['updatedAt'] ?? d['updated_at']),
      updatedBy: cellStrOrNull(d['updatedBy'] ?? d['updated_by']),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'text': text,
    'factCount': factCount,
    if (factIds.isNotEmpty) 'factIds': factIds,
    if (updatedAt != null) 'updatedAt': updatedAt!.toUtc().toIso8601String(),
    'updatedBy': ?updatedBy,
  };

  @override
  List<Object?> get props => [
    id,
    text,
    factCount,
    factIds,
    updatedAt,
    updatedBy,
  ];
}
