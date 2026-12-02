import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

class AuthUser extends Equatable {
  const AuthUser({required this.uid, this.email, this.displayName});

  final String uid;
  final String? email;
  final String? displayName;

  @override
  List<Object?> get props => [uid, email, displayName];
}

abstract interface class AuthStore {
  AuthUser? get currentUser;
  Stream<AuthUser?> watchUser();
  Future<AuthUser?> signInWithGoogle();
  Future<AuthUser?> signInWithEmail(String email, String password);
  Future<AuthUser?> createAccountWithEmail(String email, String password);
  Future<void> signOut();
}

class FirebaseAuthStore implements AuthStore {
  FirebaseAuthStore({FirebaseAuth? auth})
    : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;
  Future<void>? _googleInitFuture;

  Future<void> _ensureGoogleInitialized() {
    return _googleInitFuture ??= GoogleSignIn.instance.initialize();
  }

  static AuthUser? _mapUser(User? u) => u == null
      ? null
      : AuthUser(uid: u.uid, email: u.email, displayName: u.displayName);

  @override
  AuthUser? get currentUser => _mapUser(_auth.currentUser);

  @override
  Stream<AuthUser?> watchUser() => _auth.authStateChanges().map(_mapUser);

  @override
  Future<AuthUser?> signInWithGoogle() async {
    if (kIsWeb) {
      final cred = await _auth.signInWithPopup(GoogleAuthProvider());
      return _mapUser(cred.user);
    }
    await _ensureGoogleInitialized();
    final googleUser = await GoogleSignIn.instance.authenticate();
    final idToken = googleUser.authentication.idToken;
    final cred = await _auth.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
    return _mapUser(cred.user);
  }

  @override
  Future<AuthUser?> signInWithEmail(String email, String password) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return _mapUser(cred.user);
  }

  @override
  Future<AuthUser?> createAccountWithEmail(
    String email,
    String password,
  ) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return _mapUser(cred.user);
  }

  @override
  Future<void> signOut() async {
    if (!kIsWeb) {
      await _ensureGoogleInitialized();
      await GoogleSignIn.instance.signOut();
    }
    await _auth.signOut();
  }
}

class InMemoryAuthStore implements AuthStore {
  InMemoryAuthStore({AuthUser? initialUser}) : _current = initialUser;

  AuthUser? _current;
  final _controller = StreamController<AuthUser?>.broadcast();

  void _set(AuthUser? user) {
    _current = user;
    _controller.add(user);
  }

  @override
  AuthUser? get currentUser => _current;

  @override
  Stream<AuthUser?> watchUser() => Stream.multi((sink) {
    sink.add(_current);
    final sub = _controller.stream.listen(
      sink.add,
      onError: sink.addError,
      onDone: sink.close,
    );
    sink.onCancel = sub.cancel;
  });

  @override
  Future<AuthUser?> signInWithGoogle() async {
    const user = AuthUser(
      uid: 'test-user',
      email: 'test@example.com',
      displayName: 'Test User',
    );
    _set(user);
    return user;
  }

  @override
  Future<AuthUser?> signInWithEmail(String email, String password) async {
    final user = AuthUser(uid: 'test-user', email: email.trim());
    _set(user);
    return user;
  }

  @override
  Future<AuthUser?> createAccountWithEmail(
    String email,
    String password,
  ) async {
    final user = AuthUser(uid: 'test-user', email: email.trim());
    _set(user);
    return user;
  }

  @override
  Future<void> signOut() async => _set(null);

  void dispose() => unawaited(_controller.close());
}

class AuthRepository {
  AuthRepository(this._store);

  final AuthStore _store;

  AuthUser? get currentUser => _store.currentUser;
  Stream<AuthUser?> watchUser() => _store.watchUser();
  Future<AuthUser?> signInWithGoogle() => _store.signInWithGoogle();
  Future<AuthUser?> signInWithEmail(String email, String password) =>
      _store.signInWithEmail(email, password);
  Future<AuthUser?> createAccountWithEmail(String email, String password) =>
      _store.createAccountWithEmail(email, password);
  Future<void> signOut() => _store.signOut();
}
