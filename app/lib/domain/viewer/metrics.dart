import 'package:equatable/equatable.dart';

import '../../core/clock.dart';
import '../derivations/daily_stats.dart' show isProtein;
import '../derivations/weight.dart';
import '../event.dart';
import '../event_type.dart';
import 'nights.dart';
import 'viewer_events.dart';

/// `n` days ending on [last], oldest first.
List<String> daysEnding(String last, {int n = 7}) => [
  for (var i = n - 1; i >= 0; i--) addDays(last, -i),
];

const tripGapMinutes = 120;
const _commuteTypes = [
  EventType.depart,
  EventType.busBoard,
  EventType.busArrive,
  EventType.commute,
  EventType.reach,
];

/// Minutes relative to the departure date, including any midnight rollover.
class Leg extends Equatable {
  const Leg(
    this.board,
    this.arrive, {
    this.mode,
    this.type = EventType.busBoard,
    this.place,
  });
  final int board;
  final int? arrive;
  final String? mode;
  final EventType type;
  final String? place;

  bool get isPoint =>
      type == EventType.depart ||
      type == EventType.reach ||
      type == EventType.busArrive;
  bool get open => arrive == null;
  bool get leavesTripOpen => open || type == EventType.depart;
  int get knownEnd => arrive ?? board;
  int? get minutes => open ? null : knownEnd - board;

  String get name {
    if (type == EventType.depart) return 'Left ${place ?? ''}'.trim();
    if (type == EventType.reach) return 'Reached ${place ?? ''}'.trim();
    if (type == EventType.busArrive) return 'Bus arrived';
    final m = mode?.trim();
    if (m == null || m.isEmpty) return 'Bus';
    final t = m.replaceAll('_', ' ');
    return '${t[0].toUpperCase()}${t.substring(1)}';
  }

  @override
  List<Object?> get props => [board, arrive, mode, type, place];
}

class Trip extends Equatable {
  const Trip({
    required this.start,
    required this.end,
    required this.open,
    required this.legs,
    this.direction,
  });
  final int start;
  final int end;
  final bool open;
  final List<Leg> legs;
  final String? direction;

  int get minutes => end - start;
  int get waitMinutes =>
      minutes -
      legs
          .where((l) => !l.open && !l.isPoint)
          .fold<int>(0, (sum, l) => sum + l.minutes!);

  @override
  List<Object?> get props => [start, end, open, legs, direction];
}

// At a transfer, process a bus arrival before a ride starting that minute.
List<Event> _timedRows(Iterable<Event> events) =>
    [
      for (final e in events)
        if (_commuteTypes.contains(e.type) && e.timed) e,
    ]..sort((a, b) {
      final byTime = a.minute!.compareTo(b.minute!);
      return byTime != 0
          ? byTime
          : _commuteTypes
                .indexOf(a.type)
                .compareTo(_commuteTypes.indexOf(b.type));
    });

List<Leg> legsOn(Iterable<Event> dayEvents) =>
    _legs(_timedRows(dayEvents), const []);

List<Leg> _legs(List<Event> today, List<Event> overnight) {
  final legs = <Leg>[];
  int? pendingBus;
  void add(Event e, int offset) {
    final start = e.minute! + offset;
    switch (e.type) {
      case EventType.busBoard:
        pendingBus = legs.length;
        legs.add(Leg(start, null));
      case EventType.busArrive:
        final index = pendingBus;
        if (index == null) {
          legs.add(Leg(start, start, type: e.type));
        } else {
          legs[index] = Leg(legs[index].board, start);
          pendingBus = null;
        }
      case EventType.commute:
        final end = minutesOf(e.endTime);
        legs.add(
          Leg(
            start,
            end == null ? null : start + (end - e.minute!) % 1440,
            mode: e.label ?? 'commute',
            type: e.type,
          ),
        );
      case EventType.depart:
      case EventType.reach:
        pendingBus = null;
        legs.add(Leg(start, start, type: e.type, place: e.label?.trim()));
      default:
        break;
    }
  }

  for (final e in today) {
    add(e, 0);
  }
  for (final e in overnight) {
    add(e, 1440);
  }
  return legs;
}

List<Trip> _groupTrips(List<Leg> legs) {
  final groups = <List<Leg>>[];
  for (final leg in legs) {
    final prev = groups.lastOrNull?.last;
    if (prev == null ||
        leg.type == EventType.depart ||
        prev.type == EventType.reach ||
        (leg.board < 1440 && leg.board - prev.knownEnd > tripGapMinutes)) {
      groups.add([]);
    }
    groups.last.add(leg);
  }
  return groups.map((group) {
    final last = group.last;
    final destination = last.type == EventType.reach
        ? last.place?.toLowerCase()
        : null;
    return Trip(
      start: group.first.board,
      end: last.knownEnd,
      open: last.leavesTripOpen,
      legs: group,
      direction: switch (destination) {
        'office' => 'office',
        'home' || 'flat' => 'home',
        _ => null,
      },
    );
  }).toList();
}

// Only the first pre-04:00 continuation can belong to the previous date.
(List<Trip>, int) _tripDay(List<Event> today, List<Event> next) {
  final legs = _legs(today, const []);
  if (legs.isEmpty || !legs.last.leavesTripOpen) {
    return (_groupTrips(legs), 0);
  }
  final carry = <Event>[];
  for (final e in next) {
    if (e.minute! >= 240 || e.type == EventType.depart) break;
    carry.add(e);
    if (e.type == EventType.reach) break;
  }
  return (
    _groupTrips(carry.isEmpty ? legs : _legs(today, carry)),
    carry.length,
  );
}

List<Trip> tripsOn(
  Iterable<Event> dayEvents, {
  Iterable<Event> nextDayEvents = const [],
}) => _tripDay(_timedRows(dayEvents), _timedRows(nextDayEvents)).$1;

/// Resolve ownership before slicing the window, including its first morning.
Map<String, List<Trip>> _tripsByDate(Map<String, List<Event>> idx) {
  final timed = {for (final d in idx.keys) d: _timedRows(idx[d]!)};
  final result = <String, List<Trip>>{};
  for (final d in timed.keys.toList()..sort()) {
    if (timed[d]!.isEmpty) continue;
    final next = timed[addDays(d, 1)] ?? const <Event>[];
    final (trips, used) = _tripDay(timed[d]!, next);
    result[d] = trips;
    if (used > 0) next.removeRange(0, used);
  }
  return result;
}

bool isOfficeDay(Iterable<Event> dayEvents) =>
    _officeSignal(dayEvents, legsOn(dayEvents));

bool _officeSignal(Iterable<Event> events, Iterable<Leg> legs) {
  if (legs.any(
    (l) =>
        l.type == EventType.busBoard ||
        l.type == EventType.commute ||
        l.place?.toLowerCase() == 'office',
  )) {
    return true;
  }
  return events.any(
    (e) =>
        (!e.timed &&
            (e.type == EventType.commute ||
                ((e.type == EventType.depart || e.type == EventType.reach) &&
                    e.label?.trim().toLowerCase() == 'office'))) ||
        (e.isSpend &&
            (e.category?.startsWith('transport.') ?? false) &&
            e.purpose == 'office'),
  );
}

class OneOff extends Equatable {
  const OneOff(this.date, this.amount, this.text, this.category);
  final String date;
  final double amount;
  final String text;
  final String? category;
  @override
  List<Object?> get props => [date, amount, text, category];
}

class CategoryTotal extends Equatable {
  const CategoryTotal(this.category, this.amount, this.orders, this.weekend);
  final String category;
  final double amount;

  /// Distinct (date, time) groups; untimed rows of one day count as one.
  final int orders;

  /// Part of [amount] spent on Saturday or Sunday.
  final double weekend;
  String get name => SpendCat.name(category);
  @override
  List<Object?> get props => [category, amount, orders, weekend];
}

class GroupAvg extends Equatable {
  const GroupAvg(this.avg, this.days);
  final double? avg;
  final int days;
  @override
  List<Object?> get props => [avg, days];
}

enum Coverage { logged, partial, missing }

class CoverageRow extends Equatable {
  const CoverageRow(this.name, this.cells, this.note);
  final String name;
  final List<Coverage> cells;
  final String note;
  @override
  List<Object?> get props => [name, cells, note];
}

/// Everything the Week, Trends, Money and Insights tabs show for a run of
/// days. Every per-day list is aligned with [days]; null = not logged.
class WeekMetrics extends Equatable {
  const WeekMetrics({
    required this.days,
    required this.cigs,
    required this.cigsTimed,
    required this.sleep,
    required this.sleepApprox,
    required this.nights,
    required this.bedtime,
    required this.commute,
    required this.trips,
    required this.commutePartial,
    required this.legs,
    required this.officeDays,
    required this.dayToDay,
    required this.oneOffs,
    required this.categories,
    required this.payLater,
    required this.payLaterCount,
    required this.payLaterMerchants,
    required this.tobaccoSpend,
    required this.steps,
    required this.weight,
    required this.hours,
    required this.smokeMinutes,
    required this.paired,
    required this.office,
    required this.off,
    required this.coverage,
  });

  final List<String> days;
  final List<double?> cigs;
  final List<double?> cigsTimed;
  final List<double?> sleep;
  final List<bool> sleepApprox;

  /// Nights whose wake date is in [days], oldest first.
  final List<Night> nights;
  final BedtimeStats? bedtime;

  final List<List<Trip>> trips;
  final List<bool> commutePartial;

  /// Known door-to-door minutes, null without a measurable interval.
  final List<int?> commute;
  final List<List<Leg>> legs;

  /// Office signals include boarding a bus, rides, office markers and office fares.
  final List<bool> officeDays;

  /// Day-to-day spend per day; null = no spend rows that day.
  final List<double?> dayToDay;
  final List<OneOff> oneOffs;

  /// Day-to-day only, largest first.
  final List<CategoryTotal> categories;
  final double? payLater;
  final int payLaterCount;
  final List<String> payLaterMerchants;
  final double? tobaccoSpend;
  final List<double?> steps;
  final WeightWeek weight;

  /// Timed cigarettes per hour of day (0–23).
  final Map<int, double> hours;

  /// Minute of day of every timed cigarette row.
  final List<int> smokeMinutes;

  /// Timed cigarettes logged at the same date + time as a tea.
  final double paired;
  final GroupAvg office;
  final GroupAvg off;
  final List<CoverageRow> coverage;

  double? get cigTotal => _sum(cigs);
  double get timedTotal => _sum(cigsTimed) ?? 0;
  double? get cigAvg => meanOf(cigs);
  double? get sleepAvg => meanOf(sleep);
  int get longNights => sleep.whereType<double>().where((h) => h >= 7).length;
  int get sleepDays => sleep.whereType<double>().length;
  double? get commuteAvg => meanOf([
    for (var i = 0; i < days.length; i++)
      if (officeDays[i]) commute[i],
  ]);
  double? get dayToDayTotal => _sum(dayToDay);
  double? get burnAvg => meanOf(dayToDay);
  double? get oneOffTotal =>
      oneOffs.isEmpty ? null : oneOffs.fold<double>(0, (a, o) => a + o.amount);
  double? get stepsAvg => meanOf(steps);
  int get daysLogged => [
    for (var i = 0; i < days.length; i++)
      if (cigs[i] != null ||
          sleep[i] != null ||
          dayToDay[i] != null ||
          weight.values[i] != null ||
          steps[i] != null ||
          commute[i] != null ||
          officeDays[i])
        i,
  ].length;

  static double? _sum(List<double?> xs) {
    final have = xs.whereType<double>();
    return have.isEmpty ? null : have.reduce((a, b) => a + b);
  }

  @override
  List<Object?> get props => [
    days,
    cigs,
    cigsTimed,
    sleep,
    nights,
    commute,
    trips,
    commutePartial,
    legs,
    officeDays,
    dayToDay,
    oneOffs,
    categories,
    payLater,
    steps,
    weight,
    hours,
    paired,
    office,
    off,
    coverage,
  ];
}

bool _isWeekend(String date) {
  final wd = parseDate(date)!.weekday;
  return wd == DateTime.saturday || wd == DateTime.sunday;
}

/// [events] must already be [viewerEvents].
WeekMetrics weekMetrics(List<Event> events, List<String> days) {
  final idx = byDate(events);
  List<Event> on(String d) => idx[d] ?? const [];
  Iterable<Event> ofType(String d, EventType t) =>
      on(d).where((e) => e.type == t);

  final cigs = <double?>[];
  final timed = <double?>[];
  final commute = <int?>[];
  final tripsByDay = _tripsByDate(idx);
  final trips = <List<Trip>>[];
  final commutePartial = <bool>[];
  final legs = <List<Leg>>[];
  final officeDays = <bool>[];
  final dayToDay = <double?>[];
  final steps = <double?>[];
  final oneOffs = <OneOff>[];
  final hours = <int, double>{};
  final smokeMinutes = <int>[];
  var paired = 0.0;
  final cats = <String, double>{};
  final catOrders = <String, Set<String>>{};
  final catWeekend = <String, double>{};
  double? payLater;
  var payLaterCount = 0;
  final merchants = <String>[];
  double? tobacco;

  for (final d in days) {
    final c = ofType(d, EventType.cigarette).toList();
    cigs.add(sumOrNull(c, (e) => e.count));
    final ct = c.where((e) => e.timed).toList();
    timed.add(c.isEmpty ? null : ct.fold<double>(0, (a, e) => a + e.count));
    final teaTimes = {
      for (final e in ofType(d, EventType.tea))
        if (e.timed) e.minute,
    };
    for (final e in ct) {
      final h = e.minute! ~/ 60;
      hours[h] = (hours[h] ?? 0) + e.count;
      smokeMinutes.add(e.minute!);
      if (teaTimes.contains(e.minute)) paired += e.count;
    }

    final dayEvents = on(d);
    final t = tripsByDay[d] ?? const <Trip>[];
    trips.add(t);
    final l = t.expand((trip) => trip.legs).toList();
    legs.add(l);
    // A separate outing on an office day also contributes to the total.
    final total = t.fold<int>(0, (sum, trip) => sum + trip.minutes);
    commute.add(total == 0 ? null : total);
    commutePartial.add(t.any((trip) => trip.open));
    officeDays.add(_officeSignal(dayEvents, l));

    final spend = on(d).where((e) => e.isSpend).toList();
    dayToDay.add(
      spend.isEmpty
          ? null
          : spend
                .where((e) => e.isDayToDay)
                .fold<double>(0, (a, e) => a + e.amountInr!),
    );
    for (final e in spend) {
      if (!e.isDayToDay) {
        oneOffs.add(OneOff(d, e.amountInr!, e.itemText, e.category));
      } else {
        final k = e.category ?? SpendCat.other;
        cats[k] = (cats[k] ?? 0) + e.amountInr!;
        (catOrders[k] ??= {}).add('$d|${e.time ?? ''}');
        if (_isWeekend(d)) catWeekend[k] = (catWeekend[k] ?? 0) + e.amountInr!;
        if (k == SpendCat.tobacco) tobacco = (tobacco ?? 0) + e.amountInr!;
      }
      if (e.source == 'lazypay') {
        payLater = (payLater ?? 0) + e.amountInr!;
        payLaterCount++;
        final m = e.merchantName;
        if (m != null && !merchants.contains(m)) merchants.add(m);
      }
    }

    // One total a day; a later, higher count supersedes an earlier one.
    final stepRows = ofType(d, EventType.steps).where((e) => e.qty != null);
    steps.add(
      stepRows.isEmpty
          ? null
          : stepRows.map((e) => e.qty!).reduce((a, b) => a > b ? a : b),
    );
  }

  final allNights = nights(events);
  final weekNights = nightsIn(allNights, days);
  final sleep = sleepByWakeDate(allNights, days);
  final sleepApprox = [
    for (final d in days) weekNights.any((n) => n.wakeDate == d && n.approx),
  ];

  final officeCigs = <double>[];
  final offCigs = <double>[];
  for (var i = 0; i < days.length; i++) {
    final c = cigs[i];
    if (c == null) continue;
    (officeDays[i] ? officeCigs : offCigs).add(c);
  }

  final categories = [
    for (final k in cats.keys)
      CategoryTotal(k, cats[k]!, catOrders[k]!.length, catWeekend[k] ?? 0),
  ]..sort((a, b) => b.amount.compareTo(a.amount));

  final weight = weightWeek(events, days);

  return WeekMetrics(
    days: days,
    cigs: cigs,
    cigsTimed: timed,
    sleep: sleep,
    sleepApprox: sleepApprox,
    nights: weekNights,
    bedtime: bedtimeStats(weekNights),
    commute: commute,
    trips: trips,
    commutePartial: commutePartial,
    legs: legs,
    officeDays: officeDays,
    dayToDay: dayToDay,
    oneOffs: oneOffs,
    categories: categories,
    payLater: payLater,
    payLaterCount: payLaterCount,
    payLaterMerchants: merchants,
    tobaccoSpend: tobacco,
    steps: steps,
    weight: weight,
    hours: hours,
    smokeMinutes: smokeMinutes,
    paired: paired,
    office: GroupAvg(meanOf(officeCigs), officeCigs.length),
    off: GroupAvg(meanOf(offCigs), offCigs.length),
    coverage: _coverage(
      days,
      on,
      cigs: cigs,
      timed: timed,
      sleep: sleep,
      weight: weight.values,
      dayToDay: dayToDay,
      steps: steps,
    ),
  );
}

List<CoverageRow> _coverage(
  List<String> days,
  List<Event> Function(String) on, {
  required List<double?> cigs,
  required List<double?> timed,
  required List<double?> sleep,
  required List<double?> weight,
  required List<double?> dayToDay,
  required List<double?> steps,
}) {
  CoverageRow simple(String name, List<bool> have) {
    final n = have.where((h) => h).length;
    return CoverageRow(name, [
      for (final h in have) h ? Coverage.logged : Coverage.missing,
    ], '$n/${days.length}');
  }

  List<bool> present(List<Object?> xs) => [for (final x in xs) x != null];
  List<bool> anyOf(bool Function(Event) f) => [
    for (final d in days) on(d).any(f),
  ];

  final cigCells = [
    for (var i = 0; i < days.length; i++)
      cigs[i] == null
          ? Coverage.missing
          : (timed[i] == cigs[i] ? Coverage.logged : Coverage.partial),
  ];
  final cigTotal = cigs.whereType<double>().fold<double>(0, (a, b) => a + b);
  final timedTotal = timed.whereType<double>().fold<double>(0, (a, b) => a + b);
  String n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  return [
    simple('Sleep', present(sleep)),
    simple('Weight', present(weight)),
    simple('Spending', present(dayToDay)),
    CoverageRow(
      'Cigarettes',
      cigCells,
      cigTotal == 0
          ? '0/${days.length}'
          : '${n(timedTotal)}/${n(cigTotal)} timed',
    ),
    simple('Steps', present(steps)),
    simple('Water', anyOf((e) => e.type == EventType.waterMl)),
    simple('Bkfst protein', anyOf(isProtein)),
    simple('Study', anyOf((e) => e.type == EventType.study)),
  ];
}
