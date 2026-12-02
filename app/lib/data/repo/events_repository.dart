import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/clock.dart';
import '../../domain/event.dart';
import '../firebase/auth_repository.dart';

abstract interface class EventsStore {
  Stream<List<Event>> watchEvents(String uid);
  Future<List<Event>> fetchServerEvents(String uid);
  Future<int> importEvents(String uid, List<Event> events);
  Future<void> deleteAllEvents(String uid);
}

class FirestoreEventsStore implements EventsStore {
  FirestoreEventsStore({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String uid) =>
      _db.collection('users').doc(uid).collection('events');

  List<Event> _decodeSnapshot(QuerySnapshot<Map<String, dynamic>> snap) {
    final out = <Event>[];
    for (final doc in snap.docs) {
      final ev = Event.fromFirestore(doc.data(), docId: doc.id);
      if (ev != null) out.add(ev);
    }
    out.sort(compareEvents);
    return out;
  }

  @override
  Stream<List<Event>> watchEvents(String uid) =>
      _col(uid).snapshots().map(_decodeSnapshot);

  @override
  Future<List<Event>> fetchServerEvents(String uid) async {
    final snap = await _col(uid).get(const GetOptions(source: Source.server));
    return _decodeSnapshot(snap);
  }

  @override
  Future<int> importEvents(String uid, List<Event> events) async {
    if (events.isEmpty) return 0;
    const batchLimit = 400;
    var written = 0;
    for (var i = 0; i < events.length; i += batchLimit) {
      final chunk = events.sublist(
        i,
        (i + batchLimit) > events.length ? events.length : (i + batchLimit),
      );
      final batch = _db.batch();
      for (final ev in chunk) {
        batch.set(_col(uid).doc(ev.id), ev.toFirestore());
        written++;
      }
      await batch.commit();
    }
    return written;
  }

  @override
  Future<void> deleteAllEvents(String uid) async {
    final snap = await _col(uid).get();
    const batchLimit = 400;
    for (var i = 0; i < snap.docs.length; i += batchLimit) {
      final chunk = snap.docs.sublist(
        i,
        (i + batchLimit) > snap.docs.length
            ? snap.docs.length
            : (i + batchLimit),
      );
      final batch = _db.batch();
      for (final doc in chunk) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }
  }
}

class InMemoryEventsStore implements EventsStore {
  InMemoryEventsStore([Map<String, List<Event>>? seed])
    : _byUid = {
        if (seed != null)
          for (final e in seed.entries)
            e.key: [...e.value]..sort(compareEvents),
      };

  final Map<String, List<Event>> _byUid;
  final _controllers = <String, StreamController<List<Event>>>{};

  List<Event> _list(String uid) => List.unmodifiable(_byUid[uid] ?? const []);

  void _emit(String uid) {
    _controllers[uid]?.add(_list(uid));
  }

  @override
  Stream<List<Event>> watchEvents(String uid) {
    final existing = _controllers[uid];
    if (existing != null) {
      return Stream.multi((sink) {
        sink.add(_list(uid));
        final sub = existing.stream.listen(
          sink.add,
          onError: sink.addError,
          onDone: sink.close,
        );
        sink.onCancel = sub.cancel;
      });
    }
    final ctrl = StreamController<List<Event>>.broadcast();
    _controllers[uid] = ctrl;
    return Stream.multi((sink) {
      sink.add(_list(uid));
      final sub = ctrl.stream.listen(
        sink.add,
        onError: sink.addError,
        onDone: sink.close,
      );
      sink.onCancel = sub.cancel;
    });
  }

  @override
  Future<List<Event>> fetchServerEvents(String uid) async => _list(uid);

  @override
  Future<int> importEvents(String uid, List<Event> events) async {
    final map = <String, Event>{
      for (final e in _byUid[uid] ?? const <Event>[]) e.id: e,
    };
    for (final e in events) {
      map[e.id] = e;
    }
    _byUid[uid] = map.values.toList()..sort(compareEvents);
    _emit(uid);
    return events.length;
  }

  @override
  Future<void> deleteAllEvents(String uid) async {
    _byUid[uid] = [];
    _emit(uid);
  }

  void dispose() {
    for (final c in _controllers.values) {
      unawaited(c.close());
    }
    _controllers.clear();
  }
}

/// Real-time read access to the signed-in user's events in Firestore.
class EventsRepository {
  EventsRepository({
    required this._store,
    required this._auth,
    required this._clock,
  });

  final EventsStore _store;
  final AuthRepository _auth;
  final Clock _clock;

  final _refreshController = StreamController<DateTime?>.broadcast();
  DateTime? _lastRefreshedAt;

  DateTime? get lastRefreshedAt => _lastRefreshedAt;

  Stream<DateTime?> watchRefreshedAt() => Stream.multi((sink) {
    sink.add(_lastRefreshedAt);
    final sub = _refreshController.stream.listen(
      sink.add,
      onError: sink.addError,
      onDone: sink.close,
    );
    sink.onCancel = sub.cancel;
  });

  Stream<List<Event>> watchAll() {
    return Stream.multi((sink) {
      StreamSubscription<List<Event>>? eventsSub;
      final authSub = _auth.watchUser().listen((user) {
        eventsSub?.cancel();
        if (user == null) {
          sink.add(const []);
        } else {
          eventsSub = _store.watchEvents(user.uid).listen((events) {
            _lastRefreshedAt = _clock.nowUtc();
            _refreshController.add(_lastRefreshedAt);
            sink.add(events);
          }, onError: sink.addError);
        }
      }, onError: sink.addError);

      sink.onCancel = () async {
        await eventsSub?.cancel();
        await authSub.cancel();
      };
    });
  }

  Future<List<Event>> all() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return const [];
    return _store.fetchServerEvents(uid);
  }

  Future<void> refresh() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    await _store.fetchServerEvents(uid);
    _lastRefreshedAt = _clock.nowUtc();
    _refreshController.add(_lastRefreshedAt);
  }

  Future<int> importEvents(List<Event> events) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return 0;
    final count = await _store.importEvents(uid, events);
    _lastRefreshedAt = _clock.nowUtc();
    _refreshController.add(_lastRefreshedAt);
    return count;
  }

  Future<void> deleteAllEvents() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    await _store.deleteAllEvents(uid);
  }

  void dispose() {
    unawaited(_refreshController.close());
  }
}
