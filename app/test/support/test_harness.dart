import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/app/app.dart';
import 'package:starting_again/app/deps.dart';
import 'package:starting_again/app/theme/app_theme.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/data/firebase/auth_repository.dart';
import 'package:starting_again/data/repo/commitments_repository.dart';
import 'package:starting_again/data/repo/events_repository.dart';
import 'package:starting_again/data/repo/mcp_token_repository.dart';
import 'package:starting_again/data/repo/projects_repository.dart';
import 'package:starting_again/data/repo/reflect_repository.dart';
import 'package:starting_again/data/repo/settings_repository.dart';
import 'package:starting_again/domain/commitment.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/journal.dart';
import 'package:starting_again/domain/profile_fact.dart';
import 'package:starting_again/domain/project.dart';
import 'package:starting_again/domain/review.dart';

ThemeData testTheme() => buildTheme(display: (s) => s, body: (s) => s);

class TestAppHarness {
  TestAppHarness._({
    required this.deps,
    required this.authStore,
    required this.eventsStore,
    required this.commitmentsStore,
    required this.projectsStore,
    required this.reflectStore,
    required this.settingsStore,
    required this.mcpTokenStore,
  });

  final AppDeps deps;
  final InMemoryAuthStore authStore;
  final InMemoryEventsStore eventsStore;
  final InMemoryCommitmentsStore commitmentsStore;
  final InMemoryProjectsStore projectsStore;
  final InMemoryReflectStore reflectStore;
  final InMemorySettingsStore settingsStore;
  final InMemoryMcpTokenStore mcpTokenStore;

  static const defaultUser = AuthUser(
    uid: 'test-user',
    email: 'test@startingagain.app',
    displayName: 'Test User',
  );

  factory TestAppHarness.create({
    AuthUser? user = defaultUser,
    List<Event> events = const [],
    List<Commitment> commitments = const [],
    List<Project> projects = const [],
    List<JournalEntry> journals = const [],
    List<Review> reviews = const [],
    List<ProfileFact> profileFacts = const [],
    List<Principle> principles = const [],
    ProfileSummary? profileSummary,
    Clock? clock,
  }) {
    final authStore = InMemoryAuthStore(initialUser: user);
    final uid = user?.uid ?? defaultUser.uid;
    final eventsStore = InMemoryEventsStore({uid: events});
    final commitmentsStore = InMemoryCommitmentsStore({uid: commitments});
    final projectsStore = InMemoryProjectsStore({uid: projects});
    final reflectStore = InMemoryReflectStore()
      ..setJournals(uid, journals)
      ..setReviews(uid, reviews)
      ..setProfileFacts(uid, profileFacts)
      ..setPrinciples(uid, principles)
      ..setProfileSummary(uid, profileSummary);
    final settingsStore = InMemorySettingsStore();
    final mcpTokenStore = InMemoryMcpTokenStore();
    final deps = AppDeps.create(
      clock: clock ?? FixedClock.ist(2026, 11, 17, 23),
      authStore: authStore,
      eventsStore: eventsStore,
      commitmentsStore: commitmentsStore,
      projectsStore: projectsStore,
      reflectStore: reflectStore,
      settingsStore: settingsStore,
      mcpTokenStore: mcpTokenStore,
    );
    return TestAppHarness._(
      deps: deps,
      authStore: authStore,
      eventsStore: eventsStore,
      commitmentsStore: commitmentsStore,
      projectsStore: projectsStore,
      reflectStore: reflectStore,
      settingsStore: settingsStore,
      mcpTokenStore: mcpTokenStore,
    );
  }

  Future<void> pump(
    WidgetTester tester, [
    String? initialLocation = '/day',
  ]) async {
    await tester.pumpWidget(
      StartingAgainApp(
        deps: deps,
        theme: testTheme(),
        initialLocation: initialLocation,
      ),
    );
    await settle(tester);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    deps.dispose();
    authStore.dispose();
    eventsStore.dispose();
    commitmentsStore.dispose();
    projectsStore.dispose();
    reflectStore.dispose();
    settingsStore.dispose();
    mcpTokenStore.dispose();
  }
}
