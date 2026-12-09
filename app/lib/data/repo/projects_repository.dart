import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/project.dart';
import '../firebase/auth_repository.dart';

abstract interface class ProjectsStore {
  Stream<List<Project>> watch(String uid);
  Future<List<Project>> fetchOnce(String uid);
}

class FirestoreProjectsStore implements ProjectsStore {
  FirestoreProjectsStore({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String uid) =>
      _db.collection('users').doc(uid).collection('projects');

  @override
  Stream<List<Project>> watch(String uid) {
    return _col(uid).snapshots().map(_mapSnapshot);
  }

  @override
  Future<List<Project>> fetchOnce(String uid) async {
    final snap = await _col(uid).get();
    return _mapSnapshot(snap);
  }

  List<Project> _mapSnapshot(QuerySnapshot<Map<String, dynamic>> snap) {
    final out = [
      for (final doc in snap.docs) Project.fromFirestore(doc),
    ].where((p) => p.id.isNotEmpty).toList()..sort(compareProjects);
    return out;
  }
}

class InMemoryProjectsStore implements ProjectsStore {
  InMemoryProjectsStore([Map<String, List<Project>>? seed])
    : _byUid = {
        if (seed != null)
          for (final entry in seed.entries) entry.key: List.of(entry.value),
      };

  final Map<String, List<Project>> _byUid;
  final _ctrl = StreamController<void>.broadcast();

  List<Project> _sortedFor(String uid) {
    final list = List<Project>.from(_byUid[uid] ?? const <Project>[])
      ..sort(compareProjects);
    return list;
  }

  void setProjects(String uid, List<Project> projects) {
    _byUid[uid] = List.of(projects);
    _ctrl.add(null);
  }

  @override
  Stream<List<Project>> watch(String uid) => Stream.multi((sink) {
    sink.add(_sortedFor(uid));
    final sub = _ctrl.stream.listen((_) => sink.add(_sortedFor(uid)));
    sink.onCancel = sub.cancel;
  });

  @override
  Future<List<Project>> fetchOnce(String uid) async => _sortedFor(uid);

  void dispose() => unawaited(_ctrl.close());
}

/// Real-time read-only stream of the signed-in user's projects.
class ProjectsRepository {
  ProjectsRepository({required this._store, required this._auth});

  final ProjectsStore _store;
  final AuthRepository _auth;

  Stream<List<Project>> watchAll() {
    return Stream.multi((sink) {
      StreamSubscription<List<Project>>? sub;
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
