import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:http/http.dart' as http;

import '../../core/agent_skill.dart';
import '../../domain/journal.dart';
import '../../domain/profile_fact.dart';
import '../../domain/review.dart';
import '../firebase/auth_repository.dart';

/// Read-only Firestore streams plus MCP-routed owner actions for Reflect stores.
abstract interface class ReflectStore {
  Stream<List<JournalEntry>> watchJournals(String uid);
  Stream<List<Review>> watchReviews(String uid);
  Stream<List<ProfileFact>> watchProfileFacts(String uid);
  Stream<List<Principle>> watchPrinciples(String uid);
  Stream<ProfileSummary?> watchProfileSummary(String uid);

  Future<void> refreshAll(String uid);
  Future<void> deleteJournal(String uid, String id);
  Future<void> setFactStatus(
    String uid, {
    required String id,
    required ProfileFactStatus status,
    String? retiredReason,
    String? correctionText,
  });
  Future<void> editFact(String uid, {required String id, required String text});
  Future<void> deleteFact(String uid, String id);
}

class FirestoreReflectStore implements ReflectStore {
  FirestoreReflectStore({
    FirebaseFirestore? firestore,
    http.Client? httpClient,
    Future<String?> Function()? idTokenProvider,
    String? mcpOrigin,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _http = httpClient ?? http.Client(),
       _idToken = idTokenProvider,
       _origin = mcpOrigin ?? _originFromMcpEndpoint(defaultMcpEndpoint);

  final FirebaseFirestore _db;
  final http.Client _http;
  final Future<String?> Function()? _idToken;
  final String _origin;

  static String _originFromMcpEndpoint(String endpoint) {
    final uri = Uri.tryParse(endpoint);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return 'https://starting-again-mcp.starting-again.workers.dev';
    }
    return uri.origin;
  }

  CollectionReference<Map<String, dynamic>> _col(String uid, String name) =>
      _db.collection('users').doc(uid).collection(name);

  DocumentReference<Map<String, dynamic>> _summaryDoc(String uid) =>
      _col(uid, 'profile').doc('summary');

  List<T> _decodeList<T>(
    QuerySnapshot<Map<String, dynamic>> snap,
    T? Function(DocumentSnapshot<Map<String, dynamic>>) parse,
    int Function(T, T) sort,
  ) {
    final out = <T>[for (final doc in snap.docs) ?parse(doc)];
    out.sort(sort);
    return List.unmodifiable(out);
  }

  Future<void> _postViewerAction(Map<String, dynamic> payload) async {
    final token = _idToken != null
        ? await _idToken()
        : await fb_auth.FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('Sign in required to update Reflect data.');
    }
    final res = await _http.post(
      Uri.parse('$_origin/viewer/reflect'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      String msg = 'Server returned HTTP ${res.statusCode}';
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['error'] is String) {
          msg = decoded['error'] as String;
        }
      } on Object {
        // Keep HTTP fallback message
      }
      throw StateError(msg);
    }
  }

  @override
  Stream<List<JournalEntry>> watchJournals(String uid) => _col(uid, 'journal')
      .snapshots()
      .map((s) => _decodeList(s, JournalEntry.fromFirestore, compareJournals));

  @override
  Stream<List<Review>> watchReviews(String uid) => _col(uid, 'reviews')
      .snapshots()
      .map((s) => _decodeList(s, Review.fromFirestore, compareReviews));

  @override
  Stream<List<ProfileFact>> watchProfileFacts(String uid) =>
      _col(uid, 'profile_facts').snapshots().map(
        (s) => _decodeList(s, ProfileFact.fromFirestore, compareProfileFacts),
      );

  @override
  Stream<List<Principle>> watchPrinciples(String uid) => _col(uid, 'principles')
      .snapshots()
      .map((s) => _decodeList(s, Principle.fromFirestore, comparePrinciples));

  @override
  Stream<ProfileSummary?> watchProfileSummary(String uid) =>
      _summaryDoc(uid).snapshots().map((doc) {
        if (!doc.exists) return null;
        return ProfileSummary.fromFirestore(doc);
      });

  @override
  Future<void> refreshAll(String uid) async {
    const server = GetOptions(source: Source.server);
    await Future.wait([
      _col(uid, 'journal').get(server),
      _col(uid, 'reviews').get(server),
      _col(uid, 'profile_facts').get(server),
      _col(uid, 'principles').get(server),
      _summaryDoc(uid).get(server),
    ]);
  }

  @override
  Future<void> deleteJournal(String uid, String id) =>
      _postViewerAction({'action': 'delete_journal', 'id': id});

  @override
  Future<void> setFactStatus(
    String uid, {
    required String id,
    required ProfileFactStatus status,
    String? retiredReason,
    String? correctionText,
  }) => _postViewerAction({
    'action': 'set_fact_status',
    'id': id,
    'status': status.wire,
    'retired_reason': ?retiredReason,
    'correction_text': ?correctionText,
  });

  @override
  Future<void> editFact(
    String uid, {
    required String id,
    required String text,
  }) => _postViewerAction({'action': 'edit_fact', 'id': id, 'text': text});

  @override
  Future<void> deleteFact(String uid, String id) =>
      _postViewerAction({'action': 'delete_fact', 'id': id});
}

class InMemoryReflectStore implements ReflectStore {
  final Map<String, List<JournalEntry>> _journals = {};
  final Map<String, List<Review>> _reviews = {};
  final Map<String, List<ProfileFact>> _facts = {};
  final Map<String, List<Principle>> _principles = {};
  final Map<String, ProfileSummary?> _summaries = {};
  final _ctrl = StreamController<void>.broadcast();

  void setJournals(String uid, List<JournalEntry> list) {
    _journals[uid] = List.of(list)..sort(compareJournals);
    _ctrl.add(null);
  }

  void setReviews(String uid, List<Review> list) {
    _reviews[uid] = List.of(list)..sort(compareReviews);
    _ctrl.add(null);
  }

  void setProfileFacts(String uid, List<ProfileFact> list) {
    _facts[uid] = List.of(list)..sort(compareProfileFacts);
    _ctrl.add(null);
  }

  void setPrinciples(String uid, List<Principle> list) {
    _principles[uid] = List.of(list)..sort(comparePrinciples);
    _ctrl.add(null);
  }

  void setProfileSummary(String uid, ProfileSummary? summary) {
    _summaries[uid] = summary;
    _ctrl.add(null);
  }

  Stream<T> _stream<T>(T Function() read) => Stream.multi((sink) {
    sink.add(read());
    final sub = _ctrl.stream.listen((_) => sink.add(read()));
    sink.onCancel = sub.cancel;
  });

  @override
  Stream<List<JournalEntry>> watchJournals(String uid) =>
      _stream(() => List.unmodifiable(_journals[uid] ?? const []));

  @override
  Stream<List<Review>> watchReviews(String uid) =>
      _stream(() => List.unmodifiable(_reviews[uid] ?? const []));

  @override
  Stream<List<ProfileFact>> watchProfileFacts(String uid) =>
      _stream(() => List.unmodifiable(_facts[uid] ?? const []));

  @override
  Stream<List<Principle>> watchPrinciples(String uid) =>
      _stream(() => List.unmodifiable(_principles[uid] ?? const []));

  @override
  Stream<ProfileSummary?> watchProfileSummary(String uid) =>
      _stream(() => _summaries[uid]);

  @override
  Future<void> refreshAll(String uid) async {}

  @override
  Future<void> deleteJournal(String uid, String id) async {
    _journals[uid] = [
      for (final j in _journals[uid] ?? const <JournalEntry>[])
        if (j.id != id) j,
    ];
    _ctrl.add(null);
  }

  @override
  Future<void> setFactStatus(
    String uid, {
    required String id,
    required ProfileFactStatus status,
    String? retiredReason,
    String? correctionText,
  }) async {
    final now = DateTime.now().toUtc();
    final current = List<ProfileFact>.from(_facts[uid] ?? const []);
    final idx = current.indexWhere((f) => f.id == id);
    if (idx < 0) return;
    final prev = current[idx];
    String? replacementId;
    if (status == ProfileFactStatus.retired &&
        correctionText != null &&
        correctionText.trim().isNotEmpty) {
      replacementId = 'pf_fix_${now.millisecondsSinceEpoch}';
      current.add(
        ProfileFact(
          id: replacementId,
          section: prev.section,
          text: correctionText.trim(),
          kind: ProfileFactKind.stated,
          status: ProfileFactStatus.confirmed,
          source: FactSource(type: 'user', id: prev.id, date: prev.source.date),
          createdAt: now,
          confirmedAt: now,
          lastSeenAt: now,
          validFrom: prev.source.date,
          evidence: [prev.id],
          editedAt: now,
        ),
      );
    }
    current[idx] = ProfileFact(
      id: prev.id,
      section: prev.section,
      text: prev.text,
      kind: prev.kind,
      status: status,
      source: prev.source,
      createdAt: prev.createdAt,
      confirmedAt: status == ProfileFactStatus.confirmed
          ? (prev.confirmedAt ?? now)
          : prev.confirmedAt,
      lastSeenAt: status == ProfileFactStatus.confirmed ? now : prev.lastSeenAt,
      validFrom: prev.validFrom,
      validTo: status == ProfileFactStatus.retired
          ? now.toIso8601String().substring(0, 10)
          : null,
      supersededBy: replacementId ?? prev.supersededBy,
      retiredReason: status == ProfileFactStatus.retired
          ? (correctionText != null && correctionText.trim().isNotEmpty
                ? 'Corrected by user: ${correctionText.trim()}'
                : retiredReason ?? prev.retiredReason)
          : null,
      evidence: prev.evidence,
      timesSeen: prev.timesSeen,
      editedAt: now,
    );
    current.sort(compareProfileFacts);
    _facts[uid] = current;
    _ctrl.add(null);
  }

  @override
  Future<void> editFact(
    String uid, {
    required String id,
    required String text,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final now = DateTime.now().toUtc();
    final current = List<ProfileFact>.from(_facts[uid] ?? const []);
    final idx = current.indexWhere((f) => f.id == id);
    if (idx < 0) return;
    final prev = current[idx];
    current[idx] = ProfileFact(
      id: prev.id,
      section: prev.section,
      text: clean,
      kind: prev.kind,
      status: prev.status,
      source: prev.source,
      createdAt: prev.createdAt,
      confirmedAt: prev.confirmedAt,
      lastSeenAt: prev.lastSeenAt,
      validFrom: prev.validFrom,
      validTo: prev.validTo,
      supersededBy: prev.supersededBy,
      retiredReason: prev.retiredReason,
      evidence: prev.evidence,
      timesSeen: prev.timesSeen,
      editedAt: now,
    );
    _facts[uid] = current;
    _ctrl.add(null);
  }

  @override
  Future<void> deleteFact(String uid, String id) async {
    _facts[uid] = [
      for (final f in _facts[uid] ?? const <ProfileFact>[])
        if (f.id != id) f,
    ];
    _ctrl.add(null);
  }

  void dispose() => unawaited(_ctrl.close());
}

/// Real-time read streams + MCP-routed owner actions for Reflect.
class ReflectRepository {
  ReflectRepository({required this._store, required this._auth});

  final ReflectStore _store;
  final AuthRepository _auth;

  Stream<T> _watchForUser<T>(
    Stream<T> Function(String uid) pick,
    T signedOutValue,
  ) {
    return Stream.multi((sink) {
      StreamSubscription<T>? sub;
      final authSub = _auth.watchUser().listen((user) {
        sub?.cancel();
        if (user == null) {
          sink.add(signedOutValue);
        } else {
          sub = pick(user.uid).listen(sink.add, onError: sink.addError);
        }
      }, onError: sink.addError);
      sink.onCancel = () async {
        await sub?.cancel();
        await authSub.cancel();
      };
    });
  }

  Stream<List<JournalEntry>> watchJournals() =>
      _watchForUser(_store.watchJournals, const []);

  Stream<List<Review>> watchReviews() =>
      _watchForUser(_store.watchReviews, const []);

  Stream<List<ProfileFact>> watchProfileFacts() =>
      _watchForUser(_store.watchProfileFacts, const []);

  Stream<List<Principle>> watchPrinciples() =>
      _watchForUser(_store.watchPrinciples, const []);

  Stream<ProfileSummary?> watchProfileSummary() =>
      _watchForUser(_store.watchProfileSummary, null);

  Future<void> refresh() async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _store.refreshAll(user.uid);
  }

  Future<void> deleteJournal(String id) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _store.deleteJournal(user.uid, id);
  }

  Future<void> confirmFact(String id) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _store.setFactStatus(
      user.uid,
      id: id,
      status: ProfileFactStatus.confirmed,
    );
  }

  Future<void> retireFact(
    String id, {
    String? retiredReason,
    String? correctionText,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _store.setFactStatus(
      user.uid,
      id: id,
      status: ProfileFactStatus.retired,
      retiredReason: retiredReason,
      correctionText: correctionText,
    );
  }

  Future<void> editFact(String id, String text) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _store.editFact(user.uid, id: id, text: text);
  }

  Future<void> deleteFact(String id) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _store.deleteFact(user.uid, id);
  }
}
