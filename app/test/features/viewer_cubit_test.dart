import 'package:flutter_test/flutter_test.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/data/firebase/auth_repository.dart';
import 'package:starting_again/data/repo/events_repository.dart';
import 'package:starting_again/data/repo/settings_repository.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';
import 'package:starting_again/domain/viewer/period.dart';
import 'package:starting_again/features/viewer/viewer_cubit.dart';

void main() {
  test(
    'ViewerCubit manages shared periods, bounds, and midnight rollover',
    () async {
      final clock = FixedClock.ist(2026, 12, 7, 23);
      final authStore = InMemoryAuthStore(
        initialUser: const AuthUser(uid: 'u1'),
      );
      final auth = AuthRepository(authStore);
      final eventsStore = InMemoryEventsStore({
        'u1': const [
          Event(
            id: 'e1',
            date: '2026-11-09',
            type: EventType.cigarette,
            qty: 3,
          ),
          Event(
            id: 'e2',
            date: '2026-12-01',
            type: EventType.cigarette,
            qty: 4,
          ),
        ],
      });
      final eventsRepo = EventsRepository(
        store: eventsStore,
        auth: auth,
        clock: clock,
      );
      final settingsRepo = SettingsRepository(
        store: InMemorySettingsStore(),
        auth: auth,
      );
      final cubit = ViewerCubit(
        events: eventsRepo,
        settings: settingsRepo,
        clock: clock,
      );

      await cubit.stream.firstWhere((s) => s.loaded);

      expect(cubit.state.kind, PeriodKind.week);
      expect(cubit.state.period.start, '2026-12-07');

      cubit.setKind(PeriodKind.month);
      expect(cubit.state.period.label, 'December 2026');
      expect(cubit.state.view!.tracked.length, 7);

      cubit.step(-1);
      expect(cubit.state.period.label, 'November 2026');
      cubit.step(1);
      expect(cubit.state.chosen[PeriodKind.month], isNull);
      expect(cubit.state.period.label, 'December 2026');

      final before = cubit.state;
      cubit.step(1);
      expect(cubit.state, before);

      // Midnight rollover moves current selection forward.
      cubit.setKind(PeriodKind.week);
      expect(cubit.state.chosen[PeriodKind.week], isNull);
      clock.advance(const Duration(days: 7));
      await eventsRepo.importEvents(const [
        Event(id: 'e3', date: '2026-12-14', type: EventType.tea),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cubit.state.period.start, '2026-12-14');

      // Explicit past week stays pinned when clock advances.
      while (cubit.state.period.start != '2026-11-09') {
        cubit.step(-1);
      }
      expect(cubit.state.period.start, '2026-11-09');
      clock.advance(const Duration(days: 7));
      await eventsRepo.importEvents(const [
        Event(id: 'e4', date: '2026-12-21', type: EventType.tea),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cubit.state.period.start, '2026-11-09');

      await cubit.close();
      eventsRepo.dispose();
      eventsStore.dispose();
      authStore.dispose();
    },
  );

  test(
    'ViewerCubit stores months list on year view and updates it on step(-1)',
    () async {
      final clock = FixedClock.ist(2026, 12, 7, 23);
      final authStore = InMemoryAuthStore(
        initialUser: const AuthUser(uid: 'u1'),
      );
      final auth = AuthRepository(authStore);
      final eventsStore = InMemoryEventsStore({
        'u1': const [
          Event(
            id: 'y1',
            date: '2025-12-20',
            type: EventType.cigarette,
            qty: 4,
          ),
          Event(
            id: 'y2',
            date: '2026-12-01',
            type: EventType.cigarette,
            qty: 6,
          ),
        ],
      });
      final eventsRepo = EventsRepository(
        store: eventsStore,
        auth: auth,
        clock: clock,
      );
      final settingsRepo = SettingsRepository(
        store: InMemorySettingsStore(),
        auth: auth,
      );
      final cubit = ViewerCubit(
        events: eventsRepo,
        settings: settingsRepo,
        clock: clock,
      );

      await cubit.stream.firstWhere((s) => s.loaded);
      expect(cubit.state.yearMonths, isNull);
      expect(cubit.state.yearDetails, isNull);
      expect(cubit.historyCalcCount, 1);

      cubit.setKind(PeriodKind.year);
      expect(cubit.historyCalcCount, 1);
      expect(cubit.state.period.start, '2026-01-01');
      final m2026 = cubit.state.yearMonths;
      expect(m2026, isNotNull);
      expect(cubit.state.yearDetails, isNotNull);
      expect(m2026!.length, 12);
      expect(m2026[11]!.days.first, '2026-12-01');
      expect(m2026[11]!.cigTotal, 6);

      cubit.step(-1);
      expect(cubit.historyCalcCount, 1);
      expect(cubit.state.period.start, '2025-01-01');
      final m2025 = cubit.state.yearMonths;
      expect(m2025, isNotNull);
      expect(cubit.state.yearDetails, isNotNull);
      expect(m2025!.length, 12);
      expect(m2025[10], isNull);
      expect(m2025[11]!.days.first, '2025-12-20');
      expect(m2025[11]!.cigTotal, 4);

      // Updating settings does not recompute all-history metrics.
      await settingsRepo.save(const AppSettings(cigBudget: 4));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cubit.historyCalcCount, 1);

      // Adding a new event recomputes all-history metrics once.
      await eventsRepo.importEvents(const [
        Event(id: 'y3', date: '2026-12-02', type: EventType.cigarette, qty: 3),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cubit.historyCalcCount, 2);

      cubit.setKind(PeriodKind.week);
      expect(cubit.state.yearMonths, isNull);
      expect(cubit.state.yearDetails, isNull);
      expect(cubit.historyCalcCount, 2);

      await cubit.close();
      eventsRepo.dispose();
      eventsStore.dispose();
      authStore.dispose();
    },
  );
}
