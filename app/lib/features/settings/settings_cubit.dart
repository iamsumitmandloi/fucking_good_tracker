import 'dart:async';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../app/deps.dart';
import '../../data/firebase/auth_repository.dart';
import '../../data/repo/mcp_token_repository.dart';
import '../../data/repo/settings_repository.dart';
import '../../domain/event.dart';

class SettingsState extends Equatable {
  const SettingsState({
    this.user,
    this.settings = const AppSettings(),
    this.tokens = const [],
    this.newRawToken,
    this.statusMessage,
    this.busy = false,
  });

  final AuthUser? user;
  final AppSettings settings;
  final List<McpTokenInfo> tokens;
  final String? newRawToken;
  final String? statusMessage;
  final bool busy;

  SettingsState copyWith({
    AuthUser? Function()? user,
    AppSettings? settings,
    List<McpTokenInfo>? tokens,
    String? Function()? newRawToken,
    String? Function()? statusMessage,
    bool? busy,
  }) => SettingsState(
    user: user != null ? user() : this.user,
    settings: settings ?? this.settings,
    tokens: tokens ?? this.tokens,
    newRawToken: newRawToken != null ? newRawToken() : this.newRawToken,
    statusMessage: statusMessage != null ? statusMessage() : this.statusMessage,
    busy: busy ?? this.busy,
  );

  @override
  List<Object?> get props => [
    user,
    settings,
    tokens,
    newRawToken,
    statusMessage,
    busy,
  ];
}

class SettingsCubit extends Cubit<SettingsState> {
  SettingsCubit(this._deps)
    : super(SettingsState(user: _deps.auth.currentUser)) {
    _subs.add(
      _deps.auth.watchUser().listen((u) => emit(state.copyWith(user: () => u))),
    );
    _subs.add(
      _deps.settings.watch().listen((s) => emit(state.copyWith(settings: s))),
    );
    _subs.add(
      _deps.mcpTokens.watchTokens().listen(
        (t) => emit(state.copyWith(tokens: t)),
      ),
    );
  }

  final AppDeps _deps;
  final _subs = <StreamSubscription<Object?>>[];

  Future<void> update(AppSettings s) => _deps.settings.save(s);

  Future<void> generateMcpToken({String label = 'Claude / ChatGPT'}) async {
    emit(state.copyWith(busy: true, statusMessage: () => null));
    try {
      final raw = await _deps.mcpTokens.generateToken(label: label);
      if (isClosed) return;
      emit(
        state.copyWith(
          busy: false,
          newRawToken: () => raw,
          statusMessage: () =>
              raw == null ? 'Sign in required.' : 'Token created. Copy it now.',
        ),
      );
    } on Object catch (e) {
      if (!isClosed) {
        emit(state.copyWith(busy: false, statusMessage: () => 'Failed: $e'));
      }
    }
  }

  Future<void> revokeMcpToken(String hash) async {
    emit(state.copyWith(busy: true, statusMessage: () => null));
    try {
      await _deps.mcpTokens.revokeToken(hash);
      if (!isClosed) {
        emit(
          state.copyWith(busy: false, statusMessage: () => 'Token revoked.'),
        );
      }
    } on Object catch (e) {
      if (!isClosed) {
        emit(state.copyWith(busy: false, statusMessage: () => 'Failed: $e'));
      }
    }
  }

  Future<String> exportEventsJson() async {
    final events = await _deps.events.all();
    return const JsonEncoder.withIndent('  ')
        .convert([for (final e in events) e.toJson()]);
  }

  Future<int> importEventsJson(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    final List<dynamic> list;
    if (decoded is List) {
      list = decoded;
    } else if (decoded is Map<String, dynamic> && decoded['events'] is List) {
      list = decoded['events'] as List;
    } else {
      throw const FormatException('Expected a JSON array of event objects.');
    }
    final parsed = <Event>[];
    for (final item in list) {
      if (item is Map) {
        final ev = Event.fromJson(Map<String, dynamic>.from(item));
        if (ev != null) parsed.add(ev);
      }
    }
    final count = await _deps.events.importEvents(parsed);
    if (!isClosed) {
      emit(state.copyWith(statusMessage: () => 'Imported $count events.'));
    }
    return count;
  }

  Future<void> deleteAllEvents() async {
    emit(state.copyWith(busy: true, statusMessage: () => null));
    try {
      await _deps.events.deleteAllEvents();
      if (!isClosed) {
        emit(
          state.copyWith(
            busy: false,
            statusMessage: () => 'All events deleted.',
          ),
        );
      }
    } on Object catch (e) {
      if (!isClosed) {
        emit(state.copyWith(busy: false, statusMessage: () => 'Failed: $e'));
      }
    }
  }

  Future<void> signOut() => _deps.auth.signOut();

  @override
  Future<void> close() async {
    for (final s in _subs) {
      await s.cancel();
    }
    return super.close();
  }
}
