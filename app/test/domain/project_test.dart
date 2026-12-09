import 'package:flutter_test/flutter_test.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/data/firebase/auth_repository.dart';
import 'package:starting_again/data/repo/events_repository.dart';
import 'package:starting_again/data/repo/projects_repository.dart';
import 'package:starting_again/data/repo/settings_repository.dart';
import 'package:starting_again/domain/project.dart';
import 'package:starting_again/features/viewer/viewer_cubit.dart';

void main() {
  test('Project.fromMap and toFirestore round-trip with fallbacks', () {
    final p = Project.fromMap({
      'id': 'starting_again',
      'name': 'Starting Again',
      'kind': 'personal',
      'status': 'active',
      'currentWork': 'Work log',
      'nextStep': 'Deploy',
      'blockers': 'None',
      'links': 'https://github.com/example/repo',
      'lastWorkedDate': '2026-12-09',
      'createdAt': '2026-12-01T10:00:00Z',
      'updatedAt': '2026-12-09T14:00:00Z',
    });

    expect(p.id, 'starting_again');
    expect(p.kind, ProjectKind.personal);
    expect(p.status, ProjectStatus.active);
    expect(p.lastWorkedDate, '2026-12-09');

    final serialized = p.toFirestore();
    final roundTrip = Project.fromMap(serialized);
    expect(roundTrip, p);
  });

  test('compareProjects orders active first, then recent lastWorkedDate', () {
    const shipped = Project(
      id: 'old_app',
      name: 'Old App',
      kind: ProjectKind.office,
      status: ProjectStatus.shipped,
      lastWorkedDate: '2026-12-09',
    );
    const paused = Project(
      id: 'paused_app',
      name: 'Paused App',
      kind: ProjectKind.office,
      status: ProjectStatus.paused,
      lastWorkedDate: '2026-12-08',
    );
    const activeOlder = Project(
      id: 'beta',
      name: 'Beta',
      kind: ProjectKind.personal,
      status: ProjectStatus.active,
      lastWorkedDate: '2026-12-07',
    );
    const activeNewer = Project(
      id: 'alpha',
      name: 'Alpha',
      kind: ProjectKind.office,
      status: ProjectStatus.active,
      lastWorkedDate: '2026-12-09',
    );

    final list = [shipped, activeOlder, paused, activeNewer]
      ..sort(compareProjects);
    expect(list.map((e) => e.id).toList(), [
      'alpha',
      'beta',
      'paused_app',
      'old_app',
    ]);
  });

  test('ViewerCubit reflects live ProjectsRepository updates', () async {
    final authStore = InMemoryAuthStore(initialUser: const AuthUser(uid: 'u1'));
    final auth = AuthRepository(authStore);
    final eventsStore = InMemoryEventsStore(const {});
    final projectsStore = InMemoryProjectsStore(const {});
    final settingsStore = InMemorySettingsStore();
    final clock = FixedClock.ist(2026, 12, 9, 22);

    final eventsRepo = EventsRepository(
      store: eventsStore,
      auth: auth,
      clock: clock,
    );
    final projectsRepo = ProjectsRepository(store: projectsStore, auth: auth);
    final settingsRepo = SettingsRepository(store: settingsStore, auth: auth);

    final cubit = ViewerCubit(
      events: eventsRepo,
      settings: settingsRepo,
      projects: projectsRepo,
      clock: clock,
    );

    await pumpEventQueue();
    expect(cubit.state.loaded, isTrue);
    expect(cubit.state.projects, isEmpty);

    projectsStore.setProjects('u1', const [
      Project(
        id: 'payments_api',
        name: 'Payments API',
        kind: ProjectKind.office,
        status: ProjectStatus.active,
      ),
    ]);
    await pumpEventQueue();
    expect(cubit.state.projects.map((p) => p.id), ['payments_api']);

    await cubit.close();
    eventsRepo.dispose();
    eventsStore.dispose();
    projectsStore.dispose();
    settingsStore.dispose();
    authStore.dispose();
  });
}
