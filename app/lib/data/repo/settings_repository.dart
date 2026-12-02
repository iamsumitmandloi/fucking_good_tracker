import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../../core/cells.dart';
import '../firebase/auth_repository.dart';

class AppSettings extends Equatable {
  const AppSettings({
    this.targetDate = '',
    this.cigBudget = 5,
    this.cigPrice = 25,
    this.proteinTargetG = 50,
  });

  final String targetDate;
  final int cigBudget;
  final double cigPrice;
  final int proteinTargetG;

  AppSettings copyWith({
    String? targetDate,
    int? cigBudget,
    double? cigPrice,
    int? proteinTargetG,
  }) => AppSettings(
    targetDate: targetDate ?? this.targetDate,
    cigBudget: cigBudget ?? this.cigBudget,
    cigPrice: cigPrice ?? this.cigPrice,
    proteinTargetG: proteinTargetG ?? this.proteinTargetG,
  );

  Map<String, dynamic> toFirestore({
    String? email,
    String? displayName,
    String? updatedAt,
  }) => {
    'email': ?email,
    'displayName': ?displayName,
    'cigBudget': cigBudget,
    'proteinTargetG': proteinTargetG,
    'targetDate': targetDate,
    'updatedAt': ?updatedAt,
  };

  factory AppSettings.fromMap(Map<String, dynamic>? j) {
    if (j == null) return const AppSettings();
    const d = AppSettings();
    return AppSettings(
      targetDate: cellDate(j['targetDate']) ?? '',
      cigBudget: (cellInt(j['cigBudget']) ?? d.cigBudget).clamp(0, 100),
      cigPrice: cellDouble(j['cigPrice']) ?? d.cigPrice,
      proteinTargetG: (cellInt(j['proteinTargetG']) ?? d.proteinTargetG).clamp(
        0,
        500,
      ),
    );
  }

  @override
  List<Object?> get props => [targetDate, cigBudget, cigPrice, proteinTargetG];
}

abstract interface class SettingsStore {
  Stream<AppSettings> watchSettings(String uid);
  Future<void> saveSettings(
    String uid,
    AppSettings settings, {
    String? email,
    String? displayName,
  });
}

class FirestoreSettingsStore implements SettingsStore {
  FirestoreSettingsStore({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _db.collection('users').doc(uid);

  @override
  Stream<AppSettings> watchSettings(String uid) =>
      _doc(uid).snapshots().map((snap) => AppSettings.fromMap(snap.data()));

  @override
  Future<void> saveSettings(
    String uid,
    AppSettings settings, {
    String? email,
    String? displayName,
  }) async {
    await _doc(uid).set(
      settings.toFirestore(
        email: email,
        displayName: displayName,
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      ),
      SetOptions(merge: true),
    );
  }
}

class InMemorySettingsStore implements SettingsStore {
  final _byUid = <String, AppSettings>{};
  final _controllers = <String, StreamController<AppSettings>>{};

  @override
  Stream<AppSettings> watchSettings(String uid) {
    final ctrl = _controllers.putIfAbsent(
      uid,
      () => StreamController<AppSettings>.broadcast(),
    );
    return Stream.multi((sink) {
      sink.add(_byUid[uid] ?? const AppSettings());
      final sub = ctrl.stream.listen(
        sink.add,
        onError: sink.addError,
        onDone: sink.close,
      );
      sink.onCancel = sub.cancel;
    });
  }

  @override
  Future<void> saveSettings(
    String uid,
    AppSettings settings, {
    String? email,
    String? displayName,
  }) async {
    _byUid[uid] = settings;
    _controllers[uid]?.add(settings);
  }

  void dispose() {
    for (final c in _controllers.values) {
      unawaited(c.close());
    }
    _controllers.clear();
  }
}

class SettingsRepository {
  SettingsRepository({required this._store, required this._auth});

  final SettingsStore _store;
  final AuthRepository _auth;

  Stream<AppSettings> watch() {
    return Stream.multi((sink) {
      StreamSubscription<AppSettings>? sub;
      final authSub = _auth.watchUser().listen((user) {
        sub?.cancel();
        if (user == null) {
          sink.add(const AppSettings());
        } else {
          sub = _store
              .watchSettings(user.uid)
              .listen(sink.add, onError: sink.addError);
        }
      }, onError: sink.addError);
      sink.onCancel = () async {
        await sub?.cancel();
        await authSub.cancel();
      };
    });
  }

  Future<void> save(AppSettings s) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _store.saveSettings(
      user.uid,
      s,
      email: user.email,
      displayName: user.displayName,
    );
  }
}
