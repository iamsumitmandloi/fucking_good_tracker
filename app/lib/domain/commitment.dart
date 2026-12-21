import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../core/cells.dart';

enum CommitmentStatus {
  active('active'),
  removed('removed');

  const CommitmentStatus(this.wire);
  final String wire;

  static CommitmentStatus tryParse(Object? raw) =>
      cellStrOrNull(raw)?.toLowerCase() == 'removed'
      ? CommitmentStatus.removed
      : CommitmentStatus.active;
}

/// Standing habit/focus commitment stored at `users/{uid}/commitments/{id}`.
class Commitment extends Equatable {
  const Commitment({
    required this.id,
    required this.weekStart,
    required this.text,
    this.metric,
    this.targetCount,
    this.status = CommitmentStatus.active,
    this.createdAt,
    this.updatedAt,
    this.removedAt,
  });

  final String id;
  final String weekStart;
  final String text;
  final String? metric;
  final double? targetCount;
  final CommitmentStatus status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? removedAt;

  bool get isActive => status == CommitmentStatus.active;

  static Commitment? fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    if (d == null) return null;
    return fromMap(d, id: cellStrOrNull(d['id']) ?? doc.id);
  }

  static Commitment? fromMap(Map<String, dynamic> d, {String? id}) {
    final resolvedId = cellStrOrNull(id ?? d['id']);
    final weekStart = cellDate(d['weekStart'] ?? d['week_start']);
    final text = cellStrOrNull(d['text']);
    if (resolvedId == null || weekStart == null || text == null) return null;
    return Commitment(
      id: resolvedId,
      weekStart: weekStart,
      text: text,
      metric: cellStrOrNull(d['metric']),
      targetCount: cellDouble(d['targetCount'] ?? d['target_count']),
      status: CommitmentStatus.tryParse(d['status']),
      createdAt: cellTimestamp(d['createdAt'] ?? d['created_at']),
      updatedAt: cellTimestamp(d['updatedAt'] ?? d['updated_at']),
      removedAt: cellTimestamp(d['removedAt'] ?? d['removed_at']),
    );
  }

  @override
  List<Object?> get props => [
    id,
    weekStart,
    text,
    metric,
    targetCount,
    status,
    createdAt,
    updatedAt,
    removedAt,
  ];
}

int compareCommitments(Commitment a, Commitment b) {
  if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
  final aMs = a.createdAt?.millisecondsSinceEpoch ?? 0;
  final bMs = b.createdAt?.millisecondsSinceEpoch ?? 0;
  if (aMs != bMs) return aMs.compareTo(bMs);
  return a.id.compareTo(b.id);
}
