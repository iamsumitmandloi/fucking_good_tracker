import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../core/cells.dart';

enum ProjectKind {
  office('office'),
  personal('personal');

  const ProjectKind(this.wire);
  final String wire;

  String get label => switch (this) {
    ProjectKind.office => 'Office',
    ProjectKind.personal => 'Personal',
  };

  static ProjectKind? tryParse(Object? raw) {
    final key = cellStrOrNull(raw)?.toLowerCase();
    return switch (key) {
      'office' => ProjectKind.office,
      'personal' => ProjectKind.personal,
      _ => null,
    };
  }
}

enum ProjectStatus {
  active('active'),
  paused('paused'),
  shipped('shipped');

  const ProjectStatus(this.wire);
  final String wire;

  String get label => switch (this) {
    ProjectStatus.active => 'Active',
    ProjectStatus.paused => 'Paused',
    ProjectStatus.shipped => 'Shipped',
  };

  int get sortRank => switch (this) {
    ProjectStatus.active => 0,
    ProjectStatus.paused => 1,
    ProjectStatus.shipped => 2,
  };

  static ProjectStatus? tryParse(Object? raw) {
    final key = cellStrOrNull(raw)?.toLowerCase();
    return switch (key) {
      'active' => ProjectStatus.active,
      'paused' => ProjectStatus.paused,
      'shipped' => ProjectStatus.shipped,
      _ => null,
    };
  }
}

/// Live project snapshot stored at `users/{uid}/projects/{projectId}`.
class Project extends Equatable {
  const Project({
    required this.id,
    required this.name,
    required this.kind,
    required this.status,
    this.currentWork,
    this.nextStep,
    this.blockers,
    this.links,
    this.lastWorkedDate,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final ProjectKind kind;
  final ProjectStatus status;
  final String? currentWork;
  final String? nextStep;
  final String? blockers;
  final String? links;
  final String? lastWorkedDate;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isActive => status == ProjectStatus.active;

  static Project fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    return fromMap(d, id: cellStrOrNull(d['id']) ?? doc.id);
  }

  static Project fromMap(Map<String, dynamic> d, {String? id}) {
    final resolvedId = cellStrOrNull(id ?? d['id']) ?? '';
    return Project(
      id: resolvedId,
      name: cellStrOrNull(d['name']) ?? resolvedId,
      kind: ProjectKind.tryParse(d['kind']) ?? ProjectKind.personal,
      status: ProjectStatus.tryParse(d['status']) ?? ProjectStatus.active,
      currentWork: cellStrOrNull(d['currentWork']),
      nextStep: cellStrOrNull(d['nextStep']),
      blockers: cellStrOrNull(d['blockers']),
      links: cellStrOrNull(d['links']),
      lastWorkedDate: cellDate(d['lastWorkedDate']),
      createdAt: _parseStamp(d['createdAt']),
      updatedAt: _parseStamp(d['updatedAt']),
    );
  }

  Map<String, dynamic> toFirestore({DateTime? now}) {
    final stamp = (now ?? DateTime.now()).toUtc();
    return {
      'id': id,
      'name': name,
      'kind': kind.wire,
      'status': status.wire,
      'currentWork': currentWork,
      'nextStep': nextStep,
      'blockers': blockers,
      'links': links,
      'lastWorkedDate': lastWorkedDate,
      'createdAt': (createdAt ?? stamp).toUtc().toIso8601String(),
      'updatedAt': (updatedAt ?? stamp).toUtc().toIso8601String(),
    };
  }

  static DateTime? _parseStamp(Object? raw) {
    if (raw is Timestamp) return raw.toDate().toUtc();
    if (raw is DateTime) return raw.toUtc();
    final s = cellStrOrNull(raw);
    return s == null ? null : DateTime.tryParse(s)?.toUtc();
  }

  @override
  List<Object?> get props => [
    id,
    name,
    kind,
    status,
    currentWork,
    nextStep,
    blockers,
    links,
    lastWorkedDate,
    createdAt,
    updatedAt,
  ];
}

/// Active first, then most recently worked/updated, then name.
int compareProjects(Project a, Project b) {
  final rank = a.status.sortRank.compareTo(b.status.sortRank);
  if (rank != 0) return rank;
  final dateCmp = (b.lastWorkedDate ?? '').compareTo(a.lastWorkedDate ?? '');
  if (dateCmp != 0) return dateCmp;
  final aUpd = a.updatedAt?.millisecondsSinceEpoch ?? 0;
  final bUpd = b.updatedAt?.millisecondsSinceEpoch ?? 0;
  if (aUpd != bUpd) return bUpd.compareTo(aUpd);
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}
