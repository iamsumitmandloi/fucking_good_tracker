import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/clock.dart';
import '../../core/streams.dart';
import '../../data/repo/events_repository.dart';
import '../../data/repo/settings_repository.dart';
import '../../domain/event.dart';
import '../../domain/viewer/metrics.dart';
import '../../domain/viewer/viewer_events.dart';

class ViewerState extends Equatable {
  const ViewerState({
    this.loaded = false,
    this.events = const [],
    this.today = '',
    this.week,
    this.settings = const AppSettings(),
    this.refreshedAt,
    this.focusDay,
  });

  /// False until the Firestore/store stream answers the first time.
  final bool loaded;

  /// [viewerEvents] of everything loaded, oldest first.
  final List<Event> events;

  /// IST date.
  final String today;

  /// The 7 days ending [today].
  final WeekMetrics? week;
  final AppSettings settings;

  /// Last update timestamp, UTC.
  final DateTime? refreshedAt;

  /// The day the Day tab shows; null = today.
  final String? focusDay;

  String get dayShown => focusDay ?? today;

  ViewerState withFocus(String? day) => ViewerState(
    loaded: loaded,
    events: events,
    today: today,
    week: week,
    settings: settings,
    refreshedAt: refreshedAt,
    focusDay: day == today ? null : day,
  );

  /// Every date with at least one event, oldest first.
  List<String> get dates => {for (final e in events) e.date}.toList()..sort();

  @override
  List<Object?> get props => [
    loaded,
    events,
    today,
    week,
    settings,
    refreshedAt,
    focusDay,
  ];
}

/// Read-only viewer cubit fed by real-time Firestore streams.
class ViewerCubit extends Cubit<ViewerState> {
  ViewerCubit({
    required EventsRepository events,
    required SettingsRepository settings,
    required Clock clock,
  }) : super(const ViewerState()) {
    _sub =
        combineLatest([
          events.watchAll(),
          settings.watch(),
          events.watchRefreshedAt(),
        ]).listen((v) {
          final all = viewerEvents(v[0]! as List<Event>);
          final today = clock.todayIst();
          emit(
            ViewerState(
              loaded: true,
              events: all,
              today: today,
              week: weekMetrics(all, daysEnding(today)),
              settings: v[1]! as AppSettings,
              refreshedAt: v[2] as DateTime?,
              focusDay: state.focusDay,
            ),
          );
        });
  }

  late final StreamSubscription<List<Object?>> _sub;

  void showDay(String? day) => emit(state.withFocus(day));

  @override
  Future<void> close() async {
    await _sub.cancel();
    return super.close();
  }
}
