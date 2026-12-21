import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/clock.dart';
import '../../core/streams.dart';
import '../../data/repo/commitments_repository.dart';
import '../../data/repo/events_repository.dart';
import '../../data/repo/projects_repository.dart';
import '../../data/repo/reflect_repository.dart';
import '../../data/repo/settings_repository.dart';
import '../../domain/commitment.dart';
import '../../domain/event.dart';
import '../../domain/journal.dart';
import '../../domain/profile_fact.dart';
import '../../domain/project.dart';
import '../../domain/review.dart';
import '../../domain/viewer/metrics.dart' show WeekMetrics;
import '../../domain/viewer/period.dart';
import '../../domain/viewer/period_metrics.dart';
import '../../domain/viewer/viewer_events.dart';

class ViewerState extends Equatable {
  const ViewerState({
    this.loaded = false,
    this.events = const [],
    this.commitments = const [],
    this.projects = const [],
    this.journals = const [],
    this.reviews = const [],
    this.profileFacts = const [],
    this.principles = const [],
    this.profileSummary,
    this.today = '',
    this.kind = PeriodKind.week,
    this.chosen = const {},
    this.view,
    this.yearMonths,
    this.yearDetails,
    this.firstDate,
    this.settings = const AppSettings(),
    this.refreshedAt,
    this.focusDay,
  });

  /// False until the Firestore/store stream answers the first time.
  final bool loaded;

  /// [viewerEvents] of everything loaded, oldest first.
  final List<Event> events;

  /// Standing habit/focus commitments from `users/{uid}/commitments`.
  final List<Commitment> commitments;

  /// Live project records from `users/{uid}/projects`, sorted active-first.
  final List<Project> projects;

  /// End-of-day yaps from `users/{uid}/journal`, newest first.
  final List<JournalEntry> journals;

  /// Written reviews from `users/{uid}/reviews`, newest first.
  final List<Review> reviews;

  /// Digital Sumit facts from `users/{uid}/profile_facts`.
  final List<ProfileFact> profileFacts;

  /// User-stated principles from `users/{uid}/principles`.
  final List<Principle> principles;

  /// Generated summary page at `users/{uid}/profile/summary`.
  final ProfileSummary? profileSummary;

  /// IST date.
  final String today;

  final PeriodKind kind;

  /// Explicitly stepped period per kind; null = current period containing [today].
  final Map<PeriodKind, Period?> chosen;

  final PeriodView? view;

  /// Non-null only when [kind] == [PeriodKind.year]; 12 slots Jan–Dec.
  final List<WeekMetrics?>? yearMonths;

  /// Non-null only when [kind] == [PeriodKind.year]; Plan C monthly series.
  final YearPlanCDetails? yearDetails;

  /// Earliest event date, or null when no events exist.
  final String? firstDate;

  final AppSettings settings;

  /// Last update timestamp, UTC.
  final DateTime? refreshedAt;

  /// The day the Day tab shows; null = today.
  final String? focusDay;

  String get dayShown => focusDay ?? today;

  Period get period => chosen[kind] ?? Period.containing(kind, today);

  ViewerState copyWith({
    bool? loaded,
    List<Event>? events,
    List<Commitment>? commitments,
    List<Project>? projects,
    List<JournalEntry>? journals,
    List<Review>? reviews,
    List<ProfileFact>? profileFacts,
    List<Principle>? principles,
    ProfileSummary? profileSummary,
    bool clearProfileSummary = false,
    String? today,
    PeriodKind? kind,
    Map<PeriodKind, Period?>? chosen,
    PeriodView? view,
    List<WeekMetrics?>? yearMonths,
    bool clearYearMonths = false,
    YearPlanCDetails? yearDetails,
    bool clearYearDetails = false,
    String? firstDate,
    bool clearFirstDate = false,
    AppSettings? settings,
    DateTime? refreshedAt,
    String? focusDay,
    bool clearFocus = false,
  }) => ViewerState(
    loaded: loaded ?? this.loaded,
    events: events ?? this.events,
    commitments: commitments ?? this.commitments,
    projects: projects ?? this.projects,
    journals: journals ?? this.journals,
    reviews: reviews ?? this.reviews,
    profileFacts: profileFacts ?? this.profileFacts,
    principles: principles ?? this.principles,
    profileSummary: clearProfileSummary
        ? null
        : (profileSummary ?? this.profileSummary),
    today: today ?? this.today,
    kind: kind ?? this.kind,
    chosen: chosen ?? this.chosen,
    view: view ?? this.view,
    yearMonths: clearYearMonths ? null : (yearMonths ?? this.yearMonths),
    yearDetails: clearYearDetails ? null : (yearDetails ?? this.yearDetails),
    firstDate: clearFirstDate ? null : (firstDate ?? this.firstDate),
    settings: settings ?? this.settings,
    refreshedAt: refreshedAt ?? this.refreshedAt,
    focusDay: clearFocus ? null : (focusDay ?? this.focusDay),
  );

  /// Every date with at least one event, oldest first.
  List<String> get dates => {for (final e in events) e.date}.toList()..sort();

  @override
  List<Object?> get props => [
    loaded,
    events,
    commitments,
    projects,
    journals,
    reviews,
    profileFacts,
    principles,
    profileSummary,
    today,
    kind,
    chosen,
    view,
    yearMonths,
    yearDetails,
    firstDate,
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
    CommitmentsRepository? commitments,
    ProjectsRepository? projects,
    ReflectRepository? reflect,
    required this.clock,
  }) : super(const ViewerState()) {
    _sub =
        combineLatest([
          events.watchAll(),
          settings.watch(),
          events.watchRefreshedAt(),
          projects?.watchAll() ?? Stream.value(const <Project>[]),
          reflect?.watchJournals() ?? Stream.value(const <JournalEntry>[]),
          reflect?.watchReviews() ?? Stream.value(const <Review>[]),
          reflect?.watchProfileFacts() ?? Stream.value(const <ProfileFact>[]),
          reflect?.watchPrinciples() ?? Stream.value(const <Principle>[]),
          reflect?.watchProfileSummary() ?? Stream<ProfileSummary?>.value(null),
          commitments?.watchAll() ?? Stream.value(const <Commitment>[]),
        ]).listen((v) {
          final all = viewerEvents(v[0]! as List<Event>);
          final projectList = List<Project>.from(v[3]! as List<Project>)
            ..sort(compareProjects);
          final journals = List<JournalEntry>.unmodifiable(
            v[4]! as List<JournalEntry>,
          );
          final reviews = List<Review>.unmodifiable(v[5]! as List<Review>);
          final facts = List<ProfileFact>.unmodifiable(
            v[6]! as List<ProfileFact>,
          );
          final principles = List<Principle>.unmodifiable(
            v[7]! as List<Principle>,
          );
          final summary = v[8] as ProfileSummary?;
          final commitmentList = List<Commitment>.unmodifiable(
            v[9]! as List<Commitment>,
          );
          final today = clock.todayIst();
          final dates = {for (final e in all) e.date}.toList()..sort();
          final firstDate = dates.isEmpty ? null : dates.first;
          final next = ViewerState(
            loaded: true,
            events: all,
            commitments: commitmentList,
            projects: projectList,
            journals: journals,
            reviews: reviews,
            profileFacts: facts,
            principles: principles,
            profileSummary: summary,
            today: today,
            kind: state.kind,
            chosen: state.chosen,
            firstDate: firstDate,
            settings: v[1]! as AppSettings,
            refreshedAt: v[2] as DateTime?,
            focusDay: state.focusDay,
          );
          emit(_withView(next));
        });
  }

  final Clock clock;
  late final StreamSubscription<List<Object?>> _sub;

  List<Event>? _historyEvents;
  String _historyToday = '';
  String? _historyFirstDate;
  WeekMetrics? _historyMetrics;
  int _historyCalcCount = 0;

  List<Event>? _yearEvents;
  String _yearToday = '';
  String? _yearFirstDate;
  int? _yearNumber;
  List<WeekMetrics?>? _yearMonthsCache;
  YearPlanCDetails? _yearDetailsCache;

  @visibleForTesting
  int get historyCalcCount => _historyCalcCount;

  WeekMetrics? _ensureHistoryMetrics(ViewerState s) {
    if (s.firstDate == null) {
      _historyEvents = s.events;
      _historyToday = s.today;
      _historyFirstDate = null;
      _historyMetrics = null;
      return null;
    }
    if (_historyEvents == null ||
        _historyToday != s.today ||
        _historyFirstDate != s.firstDate ||
        !listEquals(_historyEvents, s.events)) {
      _historyEvents = s.events;
      _historyToday = s.today;
      _historyFirstDate = s.firstDate;
      _historyMetrics = allHistoryMetrics(
        s.events,
        firstDate: s.firstDate,
        today: s.today,
      );
      if (_historyMetrics != null) _historyCalcCount++;
    }
    return _historyMetrics;
  }

  (List<WeekMetrics?>, YearPlanCDetails)? _ensureYearCaches(
    ViewerState s,
    String effectiveFirst,
  ) {
    if (s.kind != PeriodKind.year) return null;
    final y = parseDate(s.period.start)!.year;
    if (_yearMonthsCache == null ||
        _yearDetailsCache == null ||
        _yearNumber != y ||
        _yearToday != s.today ||
        _yearFirstDate != effectiveFirst ||
        !listEquals(_yearEvents, s.events)) {
      _yearEvents = s.events;
      _yearToday = s.today;
      _yearFirstDate = effectiveFirst;
      _yearNumber = y;
      _yearMonthsCache = monthsOfYear(
        s.events,
        y,
        firstDate: effectiveFirst,
        today: s.today,
      );
      _yearDetailsCache = yearDetailsOfYear(
        s.events,
        y,
        firstDate: effectiveFirst,
        today: s.today,
      );
    }
    return (_yearMonthsCache!, _yearDetailsCache!);
  }

  ViewerState _withView(ViewerState s) {
    final effectiveFirst = s.firstDate ?? addDays(s.today, 1);
    final history = _ensureHistoryMetrics(s);
    final pv = periodView(
      s.events,
      s.period,
      firstDate: effectiveFirst,
      today: s.today,
      allHistory: history,
    );
    final yearCaches = _ensureYearCaches(s, effectiveFirst);
    return s.copyWith(
      view: pv,
      yearMonths: yearCaches?.$1,
      clearYearMonths: yearCaches == null,
      yearDetails: yearCaches?.$2,
      clearYearDetails: yearCaches == null,
    );
  }

  void showDay(String? day) {
    final normalized = day == state.today ? null : day;
    emit(state.copyWith(focusDay: normalized, clearFocus: normalized == null));
  }

  void setKind(PeriodKind k) {
    if (!state.loaded || k == state.kind) return;
    emit(_withView(state.copyWith(kind: k)));
  }

  void step(int by) {
    if (!state.loaded || by == 0) return;
    final cur = state.period;
    final first = state.firstDate ?? addDays(state.today, 1);
    if (by < 0 && !cur.hasPrev(first)) return;
    if (by > 0 && !cur.hasNext(state.today)) return;
    final target = cur.shift(by);
    if (target.end.compareTo(first) < 0 ||
        target.start.compareTo(state.today) > 0) {
      return;
    }
    final nowPeriod = Period.containing(state.kind, state.today);
    final nextChosen = Map<PeriodKind, Period?>.from(state.chosen)
      ..[state.kind] = target == nowPeriod ? null : target;
    emit(_withView(state.copyWith(chosen: nextChosen)));
  }

  @override
  Future<void> close() async {
    await _sub.cancel();
    return super.close();
  }
}
