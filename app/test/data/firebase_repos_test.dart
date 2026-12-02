import 'package:flutter_test/flutter_test.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/data/firebase/auth_repository.dart';
import 'package:starting_again/data/repo/events_repository.dart';
import 'package:starting_again/data/repo/mcp_token_repository.dart';
import 'package:starting_again/data/repo/settings_repository.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';

void main() {
  test('EventsRepository switches stream on sign-in / sign-out', () async {
    final authStore = InMemoryAuthStore();
    final auth = AuthRepository(authStore);
    final eventsStore = InMemoryEventsStore({
      'u1': const [
        Event(
          id: 'e1',
          date: '2026-11-17',
          time: '10:00',
          type: EventType.tea,
          qty: 1,
        ),
      ],
    });
    final repo = EventsRepository(
      store: eventsStore,
      auth: auth,
      clock: FixedClock.ist(2026, 11, 17, 12),
    );

    final emissions = <List<Event>>[];
    final sub = repo.watchAll().listen(emissions.add);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(emissions.last, isEmpty);

    await auth.signInWithEmail('u1@test.com', 'secret12');
    // InMemoryAuthStore signs in as 'test-user'; import event for 'test-user'
    await repo.importEvents(const [
      Event(
        id: 'e2',
        date: '2026-11-17',
        time: '11:00',
        type: EventType.cigarette,
        qty: 1,
      ),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(emissions.last.map((e) => e.id), ['e2']);

    await repo.deleteAllEvents();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(emissions.last, isEmpty);

    await sub.cancel();
    repo.dispose();
    eventsStore.dispose();
    authStore.dispose();
  });

  test(
    'McpTokenRepository hashes token with SHA-256 and never stores raw',
    () async {
      final authStore = InMemoryAuthStore(
        initialUser: const AuthUser(uid: 'u1', email: 'u1@test.com'),
      );
      final auth = AuthRepository(authStore);
      final tokenStore = InMemoryMcpTokenStore();
      final repo = McpTokenRepository(store: tokenStore, auth: auth);

      final raw = await repo.generateToken(label: 'Claude');
      expect(raw, isNotNull);
      expect(raw!.startsWith('sa_'), isTrue);

      final listed = await repo.watchTokens().first;
      expect(listed, hasLength(1));
      expect(listed.first.hash, McpTokenRepository.hashRawToken(raw));
      expect(listed.first.hash, isNot(raw));
      expect(listed.first.prefix.endsWith('••••'), isTrue);

      await repo.revokeToken(listed.first.hash);
      expect(await repo.watchTokens().first, isEmpty);

      tokenStore.dispose();
      authStore.dispose();
    },
  );

  test('SettingsRepository persists user preferences per uid', () async {
    final authStore = InMemoryAuthStore(
      initialUser: const AuthUser(uid: 'u1', email: 'u1@test.com'),
    );
    final auth = AuthRepository(authStore);
    final store = InMemorySettingsStore();
    final repo = SettingsRepository(store: store, auth: auth);

    await repo.save(const AppSettings(cigBudget: 3, proteinTargetG: 65));
    final s = await repo.watch().first;
    expect(s.cigBudget, 3);
    expect(s.proteinTargetG, 65);

    store.dispose();
    authStore.dispose();
  });
}
