import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/commitment.dart';
import '../firebase/auth_repository.dart';

abstract interface class CommitmentsStore {
  Stream<List<Commitment>> watch(String uid);
  Future<List<Commitment>> fetchOnce(String uid);
}

class FirestoreCommitmentsStore implements CommitmentsStore {
  FirestoreCommitmentsStore({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String uid) =>
      _db.collection('users').doc(uid).collection('commitments');

  @override
  Stream<List<Commitment>> watch(String uid) =>
      _col(uid).snapshots().map(_mapSnapshot);

  @override
  Future<List<Commitment>> fetchOnce(String uid) async => _mapSnapshot(
    await _col(uid).get(const GetOptions(source: Source.server)),
  );

  List<Commitment> _mapSnapshot(QuerySnapshot<Map<String, dynamic>> snap) {
    final out = <Commitment>[
      for (final doc in snap.docs) ?Commitment.fromFirestore(doc),
    ]..sort(compareCommitments);
    return List.unmodifiable(out);
  }
}

class InMemoryCommitmentsStore implements CommitmentsStore {
  InMemoryCommitmentsStore([Map<String, List<Commitment>>? seed])
    : _byUid = {
        if (seed != null)
          for (final entry in seed.entries) entry.key: List.of(entry.value),
      };

  final Map<String, List<Commitment>> _byUid;
  final _ctrl = StreamController<void>.broadcast();

  List<Commitment> _sortedFor(String uid) {
    final list = List<Commitment>.from(_byUid[uid] ?? const <Commitment>[])
      ..sort(compareCommitments);
    return List.unmodifiable(list);
  }

  void setCommitments(String uid, List<Commitment> items) {
    _byUid[uid] = List.of(items);
    _ctrl.add(null);
  }

  @override
  Stream<List<Commitment>> watch(String uid) => Stream.multi((sink) {
    sink.add(_sortedFor(uid));
    final sub = _ctrl.stream.listen((_) => sink.add(_sortedFor(uid)));
    sink.onCancel = sub.cancel;
  });

  @override
  Future<List<Commitment>> fetchOnce(String uid) async => _sortedFor(uid);

  void dispose() => unawaited(_ctrl.close());
}

/// Real-time read-only stream of the signed-in user's standing commitments.
class CommitmentsRepository {
  CommitmentsRepository({required this._store, required this._auth});

  final CommitmentsStore _store;
  final AuthRepository _auth;

  Stream<List<Commitment>> watchAll() {
    return Stream.multi((sink) {
      StreamSubscription<List<Commitment>>? sub;
      final authSub = _auth.watchUser().listen((user) {
        sub?.cancel();
        if (user == null) {
          sink.add(const []);
        } else {
          sub = _store.watch(user.uid).listen(sink.add, onError: sink.addError);
        }
      }, onError: sink.addError);
      sink.onCancel = () async {
        await sub?.cancel();
        await authSub.cancel();
      };
    });
  }

  Future<void> refresh() async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _store.fetchOnce(user.uid);
  }
}
