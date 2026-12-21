import '../core/clock.dart';
import '../data/firebase/auth_repository.dart';
import '../data/repo/commitments_repository.dart';
import '../data/repo/events_repository.dart';
import '../data/repo/mcp_token_repository.dart';
import '../data/repo/projects_repository.dart';
import '../data/repo/reflect_repository.dart';
import '../data/repo/settings_repository.dart';

/// Application dependencies, constructed once at startup or in tests.
class AppDeps {
  AppDeps._({
    required this.clock,
    required this.auth,
    required this.events,
    required this.commitments,
    required this.projects,
    required this.reflect,
    required this.settings,
    required this.mcpTokens,
  });

  final Clock clock;
  final AuthRepository auth;
  final EventsRepository events;
  final CommitmentsRepository commitments;
  final ProjectsRepository projects;
  final ReflectRepository reflect;
  final SettingsRepository settings;
  final McpTokenRepository mcpTokens;

  static AppDeps create({
    Clock clock = const SystemClock(),
    AuthStore? authStore,
    EventsStore? eventsStore,
    CommitmentsStore? commitmentsStore,
    ProjectsStore? projectsStore,
    ReflectStore? reflectStore,
    SettingsStore? settingsStore,
    McpTokenStore? mcpTokenStore,
  }) {
    final auth = AuthRepository(authStore ?? FirebaseAuthStore());
    final events = EventsRepository(
      store: eventsStore ?? FirestoreEventsStore(),
      auth: auth,
      clock: clock,
    );
    final commitments = CommitmentsRepository(
      store: commitmentsStore ?? FirestoreCommitmentsStore(),
      auth: auth,
    );
    final projects = ProjectsRepository(
      store: projectsStore ?? FirestoreProjectsStore(),
      auth: auth,
    );
    final reflect = ReflectRepository(
      store: reflectStore ?? FirestoreReflectStore(),
      auth: auth,
    );
    final settings = SettingsRepository(
      store: settingsStore ?? FirestoreSettingsStore(),
      auth: auth,
    );
    final mcpTokens = McpTokenRepository(
      store: mcpTokenStore ?? FirestoreMcpTokenStore(),
      auth: auth,
    );
    return AppDeps._(
      clock: clock,
      auth: auth,
      events: events,
      commitments: commitments,
      projects: projects,
      reflect: reflect,
      settings: settings,
      mcpTokens: mcpTokens,
    );
  }

  void dispose() {
    events.dispose();
  }
}
