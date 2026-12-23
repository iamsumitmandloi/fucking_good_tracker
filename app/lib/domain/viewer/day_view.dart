import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import '../../core/clock.dart';
import '../../core/formatters.dart';
import '../event.dart';
import '../event_type.dart';
import 'metrics.dart';
import 'nights.dart';
import 'viewer_events.dart';

/// Ribbon lanes, in drawing order.
enum Lane { sleep, bus, smoke, food, money }

/// One tappable mark on the Day ribbon. Minutes are after midnight.
class RibbonMark extends Equatable {
  const RibbonMark({
    required this.lane,
    required this.start,
    this.end,
    this.size = 1,
    this.big = false,
    required this.detail,
    required this.semantics,
  });

  final Lane lane;
  final int start;

  /// Bars (sleep, bus) have an end; points don't.
  final int? end;

  /// Smoke: cigarettes at this minute. Money: rupees.
  final double size;

  /// Food: a meal (bigger dot) rather than a snack or a drink.
  final bool big;

  /// The line shown under the ribbon when this mark is tapped.
  final String detail;
  final String semantics;

  @override
  List<Object?> get props => [lane, start, end, size, big, detail];
}

enum EntryKind { smoke, food, money, bus, sleep, other }

class DayEntry extends Equatable {
  const DayEntry(
    this.minute,
    this.kind,
    this.text, {
    this.amount,
    this.tag,
    this.detail,
    this.isWork = false,
  });

  final int minute;
  final EntryKind kind;
  final String text;
  final double? amount;
  final String? tag;
  final String? detail;
  final bool isWork;

  @override
  List<Object?> get props => [minute, kind, text, amount, tag, detail, isWork];
}

class DayVitals extends Equatable {
  const DayVitals({
    this.steps,
    this.waterMl,
    this.workCount = 0,
    this.studyMinutes,
    this.screenTimeMinutes,
    this.weightKg,
    this.mood,
    this.energy,
    this.napMinutes,
  });

  final double? steps;
  final double? waterMl;
  final int workCount;
  final int? studyMinutes;
  final int? screenTimeMinutes;
  final double? weightKg;
  final double? mood;
  final String? energy;
  final int? napMinutes;

  bool get hasAny =>
      steps != null ||
      waterMl != null ||
      workCount > 0 ||
      studyMinutes != null ||
      screenTimeMinutes != null ||
      weightKg != null ||
      mood != null ||
      (energy != null && energy!.isNotEmpty) ||
      napMinutes != null;

  @override
  List<Object?> get props => [
    steps,
    waterMl,
    workCount,
    studyMinutes,
    screenTimeMinutes,
    weightKg,
    mood,
    energy,
    napMinutes,
  ];
}

/// One KPI tile: value plus a comparison with the 7-day average.
class Kpi extends Equatable {
  const Kpi(this.label, this.value, this.delta);
  final String label;
  final String value;
  final String delta;
  @override
  List<Object?> get props => [label, value, delta];
}

class DayView extends Equatable {
  const DayView({
    required this.date,
    required this.cigs,
    required this.cigsTimed,
    required this.sleep,
    required this.dayToDay,
    required this.oneOff,
    required this.commute,
    required this.kpis,
    required this.marks,
    required this.untimed,
    this.untimedAlerts = const [],
    required this.untimedSpendCount,
    required this.untimedSpend,
    required this.entries,
    this.vitals = const DayVitals(),
    required this.isEmpty,
  });

  final String date;
  final double? cigs;
  final double? cigsTimed;
  final double? sleep;
  final double? dayToDay;
  final double? oneOff;
  final int? commute;

  /// Cigarettes · Slept · Day-to-day spend · Commute.
  final List<Kpi> kpis;
  final List<RibbonMark> marks;

  /// Chips for things logged without a time (cigarettes and payments are
  /// summarised separately).
  final List<String> untimed;

  /// Genuine missing-time non-vital entries (excludes cumulative vitals such as
  /// steps, water, weight, mood, energy, screen time).
  final List<String> untimedAlerts;
  final int untimedSpendCount;
  final double untimedSpend;

  /// Timed entries, oldest first.
  final List<DayEntry> entries;

  /// Cumulative daily signals promoted out of the generic untimed bucket.
  final DayVitals vitals;

  /// Nothing at all was logged this day.
  final bool isEmpty;

  double get untimedCigs => (cigs ?? 0) - (cigsTimed ?? 0);

  @override
  List<Object?> get props => [
    date,
    kpis,
    marks,
    untimed,
    untimedAlerts,
    entries,
    vitals,
    isEmpty,
  ];
}

String _cigWord(num n) => n == 1 ? 'cigarette' : 'cigarettes';

String _arrow(double diff) => diff <= 0 ? '▼' : '▲';

/// [events] must already be [viewerEvents]. Averages are over the 7 days
/// ending on [date], counting only days that have data.
DayView dayView(List<Event> events, String date) {
  final w = weekMetrics(events, daysEnding(date));
  final i = w.days.length - 1;
  final day = byDate(events)[date] ?? const <Event>[];

  final cigs = w.cigs[i];
  final timed = w.cigsTimed[i];
  final sleep = w.sleep[i];
  final spend = w.dayToDay[i];
  final commute = w.officeDays[i] ? w.commute[i] : null;
  final trips = w.trips[i];
  String direction(Trip trip) {
    if (trip.direction == 'office') return 'To office';
    if (trip.direction == 'home') return 'Home';
    final last = trip.legs.last;
    if (last.type == EventType.reach && (last.place?.isNotEmpty ?? false)) {
      return 'To ${last.place}';
    }
    if (!w.officeDays[i]) return 'Trip';
    if (identical(trip, trips.first)) {
      if (trips.length == 1 && trip.start >= 720) return 'Home';
      return 'To office';
    }
    return identical(trip, trips.last) ? 'Home' : 'Trip';
  }

  String missing(Trip trip) => switch (direction(trip)) {
    'Home' => 'home time not logged',
    'To office' => 'office time not logged',
    _ => 'arrival time not logged',
  };
  final oneOff = () {
    final o = w.oneOffs.where((x) => x.date == date);
    return o.isEmpty ? null : o.fold<double>(0, (a, x) => a + x.amount);
  }();

  final kpis = <Kpi>[
    () {
      final avg = w.cigAvg;
      if (cigs == null) return const Kpi('Cigarettes', dash, 'not logged');
      return Kpi(
        'Cigarettes',
        trimNum(cigs),
        avg == null
            ? ''
            : '${_arrow(cigs - avg)} ${(cigs - avg).abs().toStringAsFixed(1)} vs 7-day avg ${trimNum(avg)}',
      );
    }(),
    () {
      final avg = w.sleepAvg;
      if (sleep == null) {
        return const Kpi('Slept (night before)', dash, 'not logged');
      }
      final approx = w.sleepApprox[i] ? '~' : '';
      return Kpi(
        'Slept (night before)',
        '$approx${trimNum(sleep)} h',
        avg == null
            ? ''
            : '${_arrow(sleep - avg)} ${(sleep - avg).abs().toStringAsFixed(1)} h vs avg ${trimNum(avg)}',
      );
    }(),
    () {
      final avg = w.burnAvg;
      final extra = oneOff == null ? '' : ' · +${rupees(oneOff)} one-off';
      if (spend == null) {
        return Kpi('Day-to-day spend', dash, 'not logged$extra');
      }
      final cmp = avg == null
          ? ''
          : (spend <= avg
                ? '${rupees(avg - spend)} under avg ${rupees(avg)}'
                : '${rupees(spend - avg)} over avg ${rupees(avg)}');
      return Kpi('Day-to-day spend', rupees(spend), '$cmp$extra');
    }(),
    () {
      final avg = w.commuteAvg;
      if (!w.officeDays[i]) {
        return const Kpi('Commute', 'Off day', 'no commute logged');
      }
      if (commute == null) {
        return const Kpi('Commute', dash, 'office day, times not logged');
      }
      if (w.commutePartial[i]) {
        final open = trips.lastWhere((trip) => trip.open);
        return Kpi(
          'Commute',
          '${duration(commute)}+',
          'door to door · ${missing(open)}',
        );
      }
      final diff = avg == null ? 0.0 : commute - avg;
      return Kpi(
        'Commute',
        duration(commute),
        avg == null
            ? ''
            : '${_arrow(diff)} ${diff.abs().round()} min vs office avg',
      );
    }(),
  ];

  final marks = <RibbonMark>[];
  final entries = <DayEntry>[];

  // Sleep: every night touching this calendar day, clipped to it.
  for (final n in nights(events)) {
    final seg = n.segmentOn(date);
    if (seg == null) continue;
    final text =
        'Asleep ${hhmmOf(n.bedMin!)} → ${n.wakeMin == null ? '?' : hhmmOf(n.wakeMin!)}'
        '${n.hours == null ? '' : ' · ${n.approx ? '~' : ''}${trimNum(n.hours)} h'}';
    marks.add(
      RibbonMark(
        lane: Lane.sleep,
        start: seg.$1,
        end: seg.$2,
        detail: text,
        semantics: text,
      ),
    );
  }

  for (final trip in trips) {
    final parts = <String>[];
    for (final leg in trip.legs) {
      final end = leg.open || leg.isPoint ? '' : hhmmOf(leg.knownEnd);
      parts.add(
        '${leg.name} ${hhmmOf(leg.board)}${end.isEmpty ? '' : '→$end'}',
      );
      entries.add(
        DayEntry(
          leg.board,
          EntryKind.bus,
          end.isEmpty ? leg.name : '${leg.name} → $end (${leg.minutes} min)',
        ),
      );
    }
    if (trip.waitMinutes > 0) parts.add('wait ${trip.waitMinutes} min');
    final plus = trip.open ? '+' : '';
    final span = trip.minutes == 0 ? dash : '${duration(trip.minutes)}$plus';
    final text =
        '${direction(trip)} ${hhmmOf(trip.start)} → ${hhmmOf(trip.end)}$plus · $span door to door'
        '${trip.open ? ' (${missing(trip)})' : ''} (${parts.join(' · ')})';
    marks.add(
      RibbonMark(
        lane: Lane.bus,
        start: trip.start,
        end: math.min(1440, trip.end),
        detail: text,
        semantics: text,
      ),
    );
  }

  // Smoke: grouped by minute.
  final smoke = <int, double>{};
  final smokeTags = <int, Set<String>>{};
  final smokeNotes = <int, List<String>>{};
  for (final e in day) {
    if (e.type == EventType.cigarette && e.timed) {
      final min = e.minute!;
      smoke[min] = (smoke[min] ?? 0) + e.count;
      final trig = e.trigger?.trim();
      if (trig != null && trig.isNotEmpty) {
        smokeTags.putIfAbsent(min, () => <String>{}).add(trig);
      }
      final note = e.note?.trim();
      if (note != null && note.isNotEmpty) {
        smokeNotes.putIfAbsent(min, () => <String>[]).add(note);
      }
    }
  }
  for (final MapEntry(key: m, value: n) in smoke.entries) {
    final text = '${hhmmOf(m)} · ${trimNum(n)} ${_cigWord(n)}';
    final tags = smokeTags[m];
    final notes = smokeNotes[m];
    marks.add(
      RibbonMark(
        lane: Lane.smoke,
        start: m,
        size: n,
        detail: text,
        semantics: '${trimNum(n)} ${_cigWord(n)} at ${hhmmOf(m)}',
      ),
    );
    entries.add(
      DayEntry(
        m,
        EntryKind.smoke,
        '${trimNum(n)} ${_cigWord(n)}',
        tag: tags == null || tags.isEmpty ? null : tags.join(', '),
        detail: notes == null || notes.isEmpty ? null : notes.join(' · '),
      ),
    );
  }

  final untimed = <String>[];
  final untimedAlerts = <String>[];
  var untimedSpendCount = 0;
  var untimedSpend = 0.0;
  final cdTimes = cdTimeKeys(day);

  double? maxSteps;
  double? waterSum;
  var workCount = 0;
  int? studyMin;
  double? weightKg;
  double? moodScore;
  String? energyText;
  var napTotalMin = 0;
  var totalScreenMin = 0;
  var hasTotalScreenRow = false;
  var appScreenMin = 0;
  var hasScreenRow = false;

  for (final e in day) {
    if (e.type == EventType.cd || isPrivateCdNote(e, cdTimes)) {
      continue;
    }

    switch (e.type) {
      case EventType.steps:
        if (e.qty != null && (maxSteps == null || e.qty! > maxSteps)) {
          maxSteps = e.qty;
        }
      case EventType.waterMl:
        if (e.qty != null) waterSum = (waterSum ?? 0) + e.qty!;
      case EventType.work:
        workCount++;
      case EventType.study:
        if (e.qty != null) studyMin = (studyMin ?? 0) + e.qty!.round();
      case EventType.weight:
        if (e.qty != null) weightKg = e.qty;
      case EventType.mood:
        if (e.qty != null) moodScore = e.qty;
      case EventType.energy:
        energyText = e.qty != null
            ? '${trimNum(e.qty)}${e.unit == '/10' ? '/10' : ''}'
            : (e.label?.trim().isNotEmpty == true
                  ? e.label!.trim()
                  : (e.note?.trim().isNotEmpty == true
                        ? e.note!.trim()
                        : null));
      case EventType.screenTime:
        if (e.qty != null) {
          hasScreenRow = true;
          final mins = e.qty!.round();
          if (e.label?.trim().toLowerCase() == 'total') {
            hasTotalScreenRow = true;
            totalScreenMin += mins;
          } else {
            appScreenMin += mins;
          }
        }
      default:
        break;
    }

    final m = e.minute;
    final name = _name(e);
    if (e.isFood) {
      if (m == null) {
        untimed.add(name);
        untimedAlerts.add(name);
        continue;
      }
      marks.add(
        RibbonMark(
          lane: Lane.food,
          start: m,
          big: e.type == EventType.meal,
          detail: '${hhmmOf(m)} · $name',
          semantics: '$name at ${hhmmOf(m)}',
        ),
      );
      entries.add(
        DayEntry(
          m,
          EntryKind.food,
          name,
          tag: _foodTag(e.type),
          detail: e.note?.trim().isNotEmpty == true ? e.note!.trim() : null,
        ),
      );
    } else if (e.isSpend) {
      if (m == null) {
        untimedSpendCount++;
        untimedSpend += e.amountInr!;
        continue;
      }
      final text = e.label ?? SpendCat.name(e.category);
      marks.add(
        RibbonMark(
          lane: Lane.money,
          start: m,
          size: e.amountInr!,
          detail: '${hhmmOf(m)} · ${rupees(e.amountInr)} · $text',
          semantics: '${rupees(e.amountInr)} at ${hhmmOf(m)}',
        ),
      );
      entries.add(
        DayEntry(
          m,
          EntryKind.money,
          text,
          amount: e.amountInr,
          tag: _spendTag(e),
          detail: _spendDetail(e),
        ),
      );
    } else if (e.type == EventType.nap) {
      final durMin = m != null && minutesOf(e.endTime) != null
          ? (minutesOf(e.endTime)! - m) % 1440
          : _napMinutes(e);
      if (durMin != null && durMin > 0) {
        napTotalMin += durMin;
      }
      if (m == null) {
        untimed.add(name);
        untimedAlerts.add(name);
        continue;
      }
      if (durMin != null && durMin > 0) {
        final end = minutesOf(e.endTime) ?? (m + durMin) % 1440;
        final durLabel = e.qty != null
            ? ' · ${e.approx ? '~' : ''}${trimNum(e.qty)} ${e.unit?.trim().toLowerCase().startsWith('m') == true ? 'min' : 'h'}'
            : ' · $durMin min';
        final detail = 'Nap ${hhmmOf(m)} → ${hhmmOf(end)}$durLabel';
        marks.add(
          RibbonMark(
            lane: Lane.sleep,
            start: m,
            end: math.min(1440, m + durMin),
            detail: detail,
            semantics: detail,
          ),
        );
      }
      entries.add(
        DayEntry(
          m,
          EntryKind.sleep,
          name,
          detail: e.note?.trim().isNotEmpty == true ? e.note!.trim() : null,
        ),
      );
    } else if (e.type == EventType.cigarette ||
        e.type == EventType.sleep ||
        e.isBus ||
        (e.timed &&
            (e.type == EventType.commute ||
                e.type == EventType.depart ||
                e.type == EventType.reach)) ||
        e.type == EventType.spend) {
      continue; // handled above (or a spend row without an amount)
    } else if (m == null) {
      if (e.type != EventType.note) {
        untimed.add(name);
        if (!_isPromotedVital(e)) untimedAlerts.add(name);
      }
    } else {
      final isWork = _isWorkType(e.type);
      entries.add(
        DayEntry(
          m,
          EntryKind.other,
          name,
          tag: _otherTag(e),
          detail: _otherDetail(e, name),
          isWork: isWork,
        ),
      );
    }
  }

  entries.sort((a, b) {
    final c = a.minute.compareTo(b.minute);
    return c != 0 ? c : a.kind.index.compareTo(b.kind.index);
  });

  final vitals = DayVitals(
    steps: maxSteps,
    waterMl: waterSum,
    workCount: workCount,
    studyMinutes: studyMin,
    screenTimeMinutes: !hasScreenRow
        ? null
        : (hasTotalScreenRow ? totalScreenMin : appScreenMin),
    weightKg: weightKg,
    mood: moodScore,
    energy: energyText,
    napMinutes: napTotalMin > 0 ? napTotalMin : null,
  );

  return DayView(
    date: date,
    cigs: cigs,
    cigsTimed: timed,
    sleep: sleep,
    dayToDay: spend,
    oneOff: oneOff,
    commute: commute,
    kpis: kpis,
    marks: marks,
    untimed: untimed,
    untimedAlerts: untimedAlerts,
    untimedSpendCount: untimedSpendCount,
    untimedSpend: untimedSpend,
    entries: entries,
    vitals: vitals,
    isEmpty: day.isEmpty && sleep == null,
  );
}

bool _isPromotedVital(Event e) => switch (e.type) {
  EventType.steps ||
  EventType.waterMl ||
  EventType.weight ||
  EventType.mood ||
  EventType.energy ||
  EventType.screenTime ||
  EventType.work => true,
  EventType.study => e.qty != null,
  _ => false,
};

bool _isWorkType(EventType t) => switch (t) {
  EventType.work ||
  EventType.study ||
  EventType.jobAction ||
  EventType.screenTime => true,
  _ => false,
};

String _foodTag(EventType t) => switch (t) {
  EventType.meal => 'Meal',
  EventType.snack => 'Snack',
  EventType.tea => 'Tea',
  EventType.coffee => 'Coffee',
  EventType.drink => 'Drink',
  _ => 'Food',
};

String? _spendTag(Event e) {
  final merchant = e.merchant?.trim();
  if (merchant != null && merchant.isNotEmpty) return merchant;
  final ch = _prettyChannel(e.channel);
  if (ch != null) return ch;
  if (e.purpose == 'office') return 'Office';
  return null;
}

String? _spendDetail(Event e) {
  final parts = <String>[
    if (e.category != null && e.category!.trim().isNotEmpty)
      SpendCat.name(e.category),
    if (e.bucket == 'non_monthly')
      'non-monthly'
    else if (e.bucket == 'fixed')
      'fixed',
    if (e.purpose != null && e.purpose!.trim().isNotEmpty)
      'purpose: ${e.purpose!.trim()}',
    if (e.place != null && e.place!.trim().isNotEmpty) e.place!.trim(),
    if (e.orderRef != null && e.orderRef!.trim().isNotEmpty)
      'order ${e.orderRef!.trim()}',
    if (e.note != null && e.note!.trim().isNotEmpty) e.note!.trim(),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String? _prettyChannel(String? raw) => switch (raw?.trim().toLowerCase()) {
  'quick_commerce' => 'Quick commerce',
  'food_delivery' => 'Delivery',
  'ride_app' => 'Ride app',
  'online' => 'Online',
  'bill_pay' => 'Bill pay',
  _ => null,
};

String? _otherTag(Event e) {
  if (e.type == EventType.work) {
    final cat = e.category?.trim();
    if (cat != null && cat.isNotEmpty) return _cap(cat);
    return 'Work';
  }
  if (e.type == EventType.study &&
      e.label != null &&
      e.label!.trim().isNotEmpty) {
    return e.label!.trim();
  }
  if (e.type == EventType.commute) return 'Commute';
  return null;
}

String? _otherDetail(Event e, String renderedName) {
  final n = e.note?.trim();
  if (n == null || n.isEmpty) return null;
  if (renderedName.contains(n)) return null;
  return n;
}

/// Short human text for a row.
String _name(Event e) {
  final l = e.label?.trim();
  switch (e.type) {
    case EventType.nap:
      final dur = e.qty != null
          ? '${e.approx ? '~' : ''}${trimNum(e.qty)} ${e.unit?.trim().toLowerCase().startsWith('m') == true ? 'min' : 'h'}'
          : (e.endTime != null ? '→ ${e.endTime}' : null);
      final base = (l == null || l.isEmpty) ? 'Nap' : l;
      return dur == null ? base : '$base · $dur';
    case EventType.weight:
      return '${trimNum(e.qty, digits: 2)} kg';
    case EventType.steps:
      return e.qty == null ? 'Steps' : '${rupees(e.qty).substring(1)} steps';
    case EventType.waterMl:
      return e.qty == null ? 'Water' : '${trimNum(e.qty)} ml water';
    case EventType.energy:
      return e.qty == null
          ? (l ?? e.note ?? 'Energy')
          : 'Energy ${trimNum(e.qty)}${e.unit == '/10' ? '/10' : ''}';
    case EventType.study:
      return e.qty == null ? 'Study' : 'Study ${trimNum(e.qty)} min';
    case EventType.tea:
      return (l == null || l.isEmpty) ? 'Tea' : l;
    case EventType.coffee:
      return (l == null || l.isEmpty) ? 'Coffee' : l;
    case EventType.note:
      return (l == null || l.isEmpty) ? (e.note ?? 'Note') : l;
    case EventType.screenTime:
      final mins = e.qty == null
          ? 'Screen time'
          : '${trimNum(e.qty)} min screen';
      return (l == null || l.isEmpty) ? mins : '$mins · $l';
    case EventType.jobAction:
      final kind = (l == null || l.isEmpty) ? 'Job action' : _cap(l);
      final who = e.note?.trim();
      return (who == null || who.isEmpty) ? kind : '$kind · $who';
    case EventType.work:
      final proj = l?.trim();
      final what = e.note?.trim();
      if (proj != null && proj.isNotEmpty) {
        return (what != null && what.isNotEmpty) ? '$proj · $what' : proj;
      }
      return (what != null && what.isNotEmpty) ? what : 'Work';
    case EventType.depart:
      return 'Left ${l ?? ''}'.trim();
    case EventType.reach:
      return 'Reached ${l ?? ''}'.trim();
    case EventType.commute:
      final mode = (l == null || l.isEmpty)
          ? 'Commute'
          : _cap(l.replaceAll('_', ' '));
      return e.endTime == null ? mode : '$mode → ${e.endTime}';
    case EventType.cigarette:
      final n = e.qty == null
          ? 'Cigarette'
          : '${trimNum(e.qty)} ${_cigWord(e.qty!)}';
      final t = e.trigger?.trim();
      return (t == null || t.isEmpty) ? n : '$n · $t';
    default:
      if (l != null && l.isNotEmpty) return l;
      final t = e.type.wire.replaceAll('_', ' ');
      return '${t[0].toUpperCase()}${t.substring(1)}';
  }
}

int? _napMinutes(Event e) {
  if (e.qty == null) return null;
  final u = e.unit?.trim().toLowerCase() ?? '';
  return u.startsWith('m') ? e.qty!.round() : (e.qty! * 60).round();
}

String _cap(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// "Tue 17 Nov".
String dayLabel(String date) => dayHeader(parseDate(date)!);
