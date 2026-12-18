import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../core/cells.dart';

enum JournalInputKind {
  chat('chat'),
  text('text'),
  voice('voice');

  const JournalInputKind(this.wire);
  final String wire;

  String get label => switch (this) {
    JournalInputKind.chat => 'chat',
    JournalInputKind.text => 'typed',
    JournalInputKind.voice => 'voice',
  };

  static JournalInputKind tryParse(Object? raw) {
    final key = cellStrOrNull(raw)?.toLowerCase();
    return switch (key) {
      'voice' => JournalInputKind.voice,
      'text' || 'typed' => JournalInputKind.text,
      _ => JournalInputKind.chat,
    };
  }
}

enum ProposedEventStatus {
  pending('pending'),
  logged('logged'),
  dropped('dropped');

  const ProposedEventStatus(this.wire);
  final String wire;

  String get label => switch (this) {
    ProposedEventStatus.pending => 'Waiting for your ok',
    ProposedEventStatus.logged => 'Logged',
    ProposedEventStatus.dropped => 'Dropped',
  };

  static ProposedEventStatus tryParse(Object? raw) {
    final key = cellStrOrNull(raw)?.toLowerCase();
    return switch (key) {
      'logged' => ProposedEventStatus.logged,
      'dropped' => ProposedEventStatus.dropped,
      _ => ProposedEventStatus.pending,
    };
  }
}

class JournalTurn extends Equatable {
  const JournalTurn({required this.role, required this.text, this.time});

  final String role;
  final String text;
  final String? time;

  static JournalTurn? tryFromMap(Object? raw) {
    final m = cellMap(raw);
    if (m == null) return null;
    final text = cellStrOrNull(m['text']);
    if (text == null) return null;
    return JournalTurn(
      role: cellStrOrNull(m['role']) ?? 'user',
      text: text,
      time: cellStrOrNull(m['time']),
    );
  }

  Map<String, dynamic> toMap() => {'role': role, 'text': text, 'time': ?time};

  @override
  List<Object?> get props => [role, text, time];
}

class JournalPlan extends Equatable {
  const JournalPlan({required this.when, required this.then});

  final String when;
  final String then;

  String get sentence => when.isEmpty ? then : '$when, $then';

  static JournalPlan? tryFromMap(Object? raw) {
    final m = cellMap(raw);
    if (m == null) return null;
    final when = cellStr(m['when']);
    final then = cellStr(m['then']);
    if (when.isEmpty && then.isEmpty) return null;
    return JournalPlan(when: when, then: then);
  }

  Map<String, dynamic> toMap() => {'when': when, 'then': then};

  @override
  List<Object?> get props => [when, then];
}

class JournalProposedEvent extends Equatable {
  const JournalProposedEvent({
    required this.text,
    required this.status,
    this.eventId,
  });

  final String text;
  final ProposedEventStatus status;
  final String? eventId;

  static JournalProposedEvent? tryFromMap(Object? raw) {
    final m = cellMap(raw);
    if (m == null) return null;
    final text = cellStrOrNull(m['text']);
    if (text == null) return null;
    return JournalProposedEvent(
      text: text,
      status: ProposedEventStatus.tryParse(m['status']),
      eventId: cellStrOrNull(m['eventId'] ?? m['event_id']),
    );
  }

  Map<String, dynamic> toMap() => {
    'text': text,
    'status': status.wire,
    'eventId': ?eventId,
  };

  @override
  List<Object?> get props => [text, status, eventId];
}

/// One end-of-day yap stored at `users/{uid}/journal/{journalId}`.
class JournalEntry extends Equatable {
  const JournalEntry({
    required this.id,
    required this.date,
    required this.input,
    required this.app,
    required this.summary,
    this.startedAt,
    this.endedAt,
    this.transcript = const [],
    this.quotes = const [],
    this.plan,
    this.mood,
    this.topics = const [],
    this.proposedEvents = const [],
    this.lens,
    this.note,
    this.cdEventId,
    this.createdAt,
    this.editedAt,
  });

  final String id;

  /// IST `yyyy-MM-dd` day the yap is about (post-midnight pre-sleep counts for yesterday).
  final String date;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final JournalInputKind input;
  final String app;
  final List<JournalTurn> transcript;
  final String summary;
  final List<String> quotes;
  final JournalPlan? plan;
  final int? mood;
  final List<String> topics;
  final List<JournalProposedEvent> proposedEvents;
  final String? lens;
  final String? note;
  final String? cdEventId;
  final DateTime? createdAt;
  final DateTime? editedAt;

  static JournalEntry? fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data();
    if (d == null) return null;
    return fromMap(d, id: cellStrOrNull(d['id']) ?? doc.id);
  }

  static JournalEntry? fromMap(Map<String, dynamic> d, {String? id}) {
    final resolvedId = cellStrOrNull(id ?? d['id']);
    final date = cellDate(d['date']);
    if (resolvedId == null || date == null) return null;

    final rawTurns = d['transcript'];
    final transcript = <JournalTurn>[
      if (rawTurns is Iterable)
        for (final t in rawTurns) ?JournalTurn.tryFromMap(t),
    ];

    final rawProposed = d['proposedEvents'] ?? d['proposed_events'];
    final proposed = <JournalProposedEvent>[
      if (rawProposed is Iterable)
        for (final p in rawProposed) ?JournalProposedEvent.tryFromMap(p),
    ];

    final mood = cellInt(d['mood']);
    return JournalEntry(
      id: resolvedId,
      date: date,
      startedAt: cellTimestamp(d['startedAt'] ?? d['started_at']),
      endedAt: cellTimestamp(d['endedAt'] ?? d['ended_at']),
      input: JournalInputKind.tryParse(d['input']),
      app: cellStrOrNull(d['app']) ?? 'mcp',
      transcript: List.unmodifiable(transcript),
      summary: cellStr(d['summary']),
      quotes: List.unmodifiable(cellStringList(d['quotes'])),
      plan: JournalPlan.tryFromMap(d['plan']),
      mood: mood != null && mood >= 1 && mood <= 9 ? mood : null,
      topics: List.unmodifiable(cellStringList(d['topics'])),
      proposedEvents: List.unmodifiable(proposed),
      lens: cellStrOrNull(d['lens']),
      note: cellStrOrNull(d['note']),
      cdEventId: cellStrOrNull(d['cdEventId'] ?? d['cd_event_id']),
      createdAt: cellTimestamp(d['createdAt'] ?? d['created_at']),
      editedAt: cellTimestamp(d['editedAt'] ?? d['edited_at']),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'date': date,
    if (startedAt != null) 'startedAt': startedAt!.toUtc().toIso8601String(),
    if (endedAt != null) 'endedAt': endedAt!.toUtc().toIso8601String(),
    'input': input.wire,
    'app': app,
    'transcript': [for (final t in transcript) t.toMap()],
    'summary': summary,
    'quotes': quotes,
    'plan': plan?.toMap(),
    'mood': mood,
    'topics': topics,
    'proposedEvents': [for (final p in proposedEvents) p.toMap()],
    'lens': ?lens,
    'note': ?note,
    'cdEventId': ?cdEventId,
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    if (editedAt != null) 'editedAt': editedAt!.toUtc().toIso8601String(),
  };

  @override
  List<Object?> get props => [
    id,
    date,
    startedAt,
    endedAt,
    input,
    app,
    transcript,
    summary,
    quotes,
    plan,
    mood,
    topics,
    proposedEvents,
    lens,
    note,
    cdEventId,
    createdAt,
    editedAt,
  ];
}

int compareJournals(JournalEntry a, JournalEntry b) {
  final dateCmp = b.date.compareTo(a.date);
  if (dateCmp != 0) return dateCmp;
  final aMs = (a.endedAt ?? a.createdAt)?.millisecondsSinceEpoch ?? 0;
  final bMs = (b.endedAt ?? b.createdAt)?.millisecondsSinceEpoch ?? 0;
  if (aMs != bMs) return bMs.compareTo(aMs);
  return b.id.compareTo(a.id);
}
