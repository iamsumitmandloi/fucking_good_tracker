import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';

import '../../core/cells.dart';
import '../firebase/auth_repository.dart';

class McpTokenInfo extends Equatable {
  const McpTokenInfo({
    required this.hash,
    required this.label,
    required this.prefix,
    required this.createdAt,
  });

  final String hash;
  final String label;
  final String prefix;
  final String createdAt;

  @override
  List<Object?> get props => [hash, label, prefix, createdAt];
}

abstract interface class McpTokenStore {
  Stream<List<McpTokenInfo>> watchTokens(String uid);
  Future<void> createToken({
    required String uid,
    required String hash,
    required String label,
    required String prefix,
    required String createdAt,
  });
  Future<void> revokeToken(String hash);
}

class FirestoreMcpTokenStore implements McpTokenStore {
  FirestoreMcpTokenStore({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('mcpTokens');

  @override
  Stream<List<McpTokenInfo>> watchTokens(String uid) {
    return _col.where('uid', isEqualTo: uid).snapshots().map((snap) {
      final list = <McpTokenInfo>[];
      for (final doc in snap.docs) {
        final d = doc.data();
        final rawCreated = d['createdAt'];
        final createdAt = rawCreated is Timestamp
            ? rawCreated.toDate().toUtc().toIso8601String()
            : cellStr(rawCreated);
        list.add(
          McpTokenInfo(
            hash: doc.id,
            label: cellStr(d['label']),
            prefix: cellStr(d['prefix']),
            createdAt: createdAt,
          ),
        );
      }
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Future<void> createToken({
    required String uid,
    required String hash,
    required String label,
    required String prefix,
    required String createdAt,
  }) async {
    await _col.doc(hash).set({
      'uid': uid,
      'label': label,
      'prefix': prefix,
      'createdAt': createdAt,
    });
  }

  @override
  Future<void> revokeToken(String hash) => _col.doc(hash).delete();
}

class InMemoryMcpTokenStore implements McpTokenStore {
  final _tokens = <String, ({String uid, McpTokenInfo info})>{};
  final _ctrl = StreamController<void>.broadcast();

  List<McpTokenInfo> _forUid(String uid) => [
    for (final entry in _tokens.values)
      if (entry.uid == uid) entry.info,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Stream<List<McpTokenInfo>> watchTokens(String uid) => Stream.multi((sink) {
    sink.add(_forUid(uid));
    final sub = _ctrl.stream.listen((_) => sink.add(_forUid(uid)));
    sink.onCancel = sub.cancel;
  });

  @override
  Future<void> createToken({
    required String uid,
    required String hash,
    required String label,
    required String prefix,
    required String createdAt,
  }) async {
    _tokens[hash] = (
      uid: uid,
      info: McpTokenInfo(
        hash: hash,
        label: label,
        prefix: prefix,
        createdAt: createdAt,
      ),
    );
    _ctrl.add(null);
  }

  @override
  Future<void> revokeToken(String hash) async {
    _tokens.remove(hash);
    _ctrl.add(null);
  }

  void dispose() => unawaited(_ctrl.close());
}

class McpTokenRepository {
  McpTokenRepository({required this._store, required this._auth});

  final McpTokenStore _store;
  final AuthRepository _auth;

  static String hashRawToken(String raw) =>
      sha256.convert(utf8.encode(raw)).toString();

  Stream<List<McpTokenInfo>> watchTokens() {
    return Stream.multi((sink) {
      StreamSubscription<List<McpTokenInfo>>? sub;
      final authSub = _auth.watchUser().listen((user) {
        sub?.cancel();
        if (user == null) {
          sink.add(const []);
        } else {
          sub = _store
              .watchTokens(user.uid)
              .listen(sink.add, onError: sink.addError);
        }
      }, onError: sink.addError);
      sink.onCancel = () async {
        await sub?.cancel();
        await authSub.cancel();
      };
    });
  }

  /// Generates a fresh token, stores only its SHA-256 hash in Firestore,
  /// and returns the raw secret once so the user can copy it into Claude/ChatGPT.
  Future<String?> generateToken({String label = 'Assistant'}) async {
    final user = _auth.currentUser;
    if (user == null) return null;
    final rng = Random.secure();
    final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
    final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')]
        .join();
    final raw = 'sa_$hex';
    final hash = hashRawToken(raw);
    final prefix = '${raw.substring(0, 10)}••••';
    final cleanLabel = label.trim().isEmpty ? 'Assistant' : label.trim();
    await _store.createToken(
      uid: user.uid,
      hash: hash,
      label: cleanLabel.length > 60 ? cleanLabel.substring(0, 60) : cleanLabel,
      prefix: prefix,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
    return raw;
  }

  Future<void> revokeToken(String hash) => _store.revokeToken(hash);
}
