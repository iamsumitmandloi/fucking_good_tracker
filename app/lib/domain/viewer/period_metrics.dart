import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import '../../core/clock.dart';
import '../../core/formatters.dart';
import '../derivations/daily_stats.dart' show isProtein;
import '../event.dart';
import '../event_type.dart';
import 'insights.dart';
import 'metrics.dart';
import 'nights.dart';
import 'period.dart';
import 'period_details.dart';
import 'viewer_events.dart';

export 'period_details.dart';

class UsualRange extends Equatable {
  const UsualRange(this.low, this.high);
  final double low;
  final double high;

  @override
  List<Object?> get props => [low, high];
}

/// Linear-interpolated 25th–75th percentile of logged values; null when < 4.
UsualRange? usualRange(Iterable<double?> daily) {
  final xs = [for (final v in daily) ?v]..sort();
  if (xs.length < 4) return null;
  double quantile(double p) {
    final pos = p * (xs.length - 1);
    final lo = pos.floor();
    final hi = pos.ceil();
    return lo == hi ? xs[lo] : xs[lo] + (pos - lo) * (xs[hi] - xs[lo]);
  }

  return UsualRange(quantile(0.25), quantile(0.75));
}

double? perDayDelta(double? now, double? before) =>
    (now == null || before == null) ? null : now - before;

class MoneyPeriodBreakdown extends Equatable {
  const MoneyPeriodBreakdown({
    this.tobacco,
    this.alcohol,
    this.convenienceTotal,
    this.byChannel = const {},
    this.fixedItems = const [],
    this.nonMonthlyItems = const [],
    this.fixedTotal,
    this.nonMonthlyTotal,
    this.byPlace = const {},
  });

  final double? tobacco;
  final double? alcohol;
  final double? convenienceTotal;
  final Map<String, double> byChannel;
  final List<OneOff> fixedItems;
  final List<OneOff> nonMonthlyItems;
  final double? fixedTotal;
  final double? nonMonthlyTotal;
  final Map<String, double> byPlace;

  double? get viceTotal => (tobacco == null && alcohol == null)
      ? null
      : (tobacco ?? 0) + (alcohol ?? 0);

  @override
  List<Object?> get props => [
    tobacco,
    alcohol,
    convenienceTotal,
    byChannel,
    fixedItems,
    nonMonthlyItems,
    fixedTotal,
    nonMonthlyTotal,
    byPlace,
  ];
}

MoneyPeriodBreakdown computeMoneyBreakdown(
  List<Event> events,
  List<String> days,
) {
  final daySet = days.toSet();
  double? tobacco;
  double? alcohol;
  double? convenience;
  final byChannel = <String, double>{};
  final fixedItems = <OneOff>[];
  final nonMonthlyItems = <OneOff>[];
  double? fixedTotal;
  double? nonMonthlyTotal;
  final byPlace = <String, double>{};

  for (final e in events) {
    if (!daySet.contains(e.date) || !e.isSpend) continue;
    final amt = e.amountInr!;
    final cat = e.category ?? SpendCat.other;
    if (cat == SpendCat.tobacco) tobacco = (tobacco ?? 0) + amt;
    if (cat == 'alcohol') alcohol = (alcohol ?? 0) + amt;
    if (cat == 'fees_tips' ||
        cat.startsWith('fees_tips.') ||
        cat == 'food.delivery_meal' ||
        cat == 'transport.ride') {
      convenience = (convenience ?? 0) + amt;
    }

    if (e.isDayToDay) {
      final ch = (e.channel == null || e.channel!.isEmpty)
          ? 'shop'
          : e.channel!;
      byChannel[ch] = (byChannel[ch] ?? 0) + amt;
    }

    if (!e.isDayToDay) {
      final item = OneOff(e.date, amt, e.itemText, e.category);
      if (e.bucket == 'fixed' || (e.bucket == null && cat == SpendCat.bills)) {
        fixedItems.add(item);
        fixedTotal = (fixedTotal ?? 0) + amt;
      } else {
        nonMonthlyItems.add(item);
        nonMonthlyTotal = (nonMonthlyTotal ?? 0) + amt;
      }
    }
    if (e.place case final pl?) {
      byPlace[pl] = (byPlace[pl] ?? 0) + amt;
    }
  }

  final sortedChannels = Map.fromEntries(
    byChannel.entries.toList()..sort((a, b) => b.value.compareTo(a.value)),
  );
  return MoneyPeriodBreakdown(
    tobacco: tobacco,
    alcohol: alcohol,
    convenienceTotal: convenience,
    byChannel: sortedChannels,
    fixedItems: fixedItems.reversed.toList(),
    nonMonthlyItems: nonMonthlyItems.reversed.toList(),
    fixedTotal: fixedTotal,
    nonMonthlyTotal: nonMonthlyTotal,
    byPlace: byPlace,
  );
}

class ExerciseEntry extends Equatable {
  const ExerciseEntry(this.date, this.time, this.label);
  final String date;
  final String? time;
  final String label;

  @override
  List<Object?> get props => [date, time, label];
}

class BodyPeriodBreakdown extends Equatable {
  const BodyPeriodBreakdown({
    this.waterAvgMl,
    this.waterDays = 0,
    this.proteinAvgG,
    this.proteinDays = 0,
    this.exercises = const [],
  });

  final double? waterAvgMl;
  final int waterDays;
  final double? proteinAvgG;
  final int proteinDays;
  final List<ExerciseEntry> exercises;

  @override
  List<Object?> get props => [
    waterAvgMl,
    waterDays,
    proteinAvgG,
    proteinDays,
    exercises,
  ];
}

BodyPeriodBreakdown computeBodyBreakdown(
  List<Event> events,
  List<String> days,
) {
  final daySet = days.toSet();
  final waterByDay = <String, double>{};
  final proteinByDay = <String, double>{};
  final exercises = <ExerciseEntry>[];

  for (final e in events) {
    if (!daySet.contains(e.date)) continue;
    if (e.type == EventType.waterMl && e.qty != null) {
      waterByDay[e.date] = (waterByDay[e.date] ?? 0) + e.qty!;
    }
    if (isProtein(e) && e.qty != null) {
      proteinByDay[e.date] = (proteinByDay[e.date] ?? 0) + e.qty!;
    }
    if (e.type == EventType.exercise) {
      exercises.add(
        ExerciseEntry(e.date, e.time, e.label?.trim() ?? 'Exercise'),
      );
    }
  }

  final waterAvg = waterByDay.isEmpty
      ? null
      : waterByDay.values.reduce((a, b) => a + b) / waterByDay.length;
  final proteinAvg = proteinByDay.isEmpty
      ? null
      : proteinByDay.values.reduce((a, b) => a + b) / proteinByDay.length;

  return BodyPeriodBreakdown(
    waterAvgMl: waterAvg,
    waterDays: waterByDay.length,
    proteinAvgG: proteinAvg,
    proteinDays: proteinByDay.length,
    exercises: exercises.reversed.toList(),
  );
}

class SmokingBlocks extends Equatable {
  const SmokingBlocks({
    this.morning = 0,
    this.afternoon = 0,
    this.evening = 0,
    this.night = 0,
  });

  final double morning;
  final double afternoon;
  final double evening;
  final double night;

  double get timedTotal => morning + afternoon + evening + night;

  @override
  List<Object?> get props => [morning, afternoon, evening, night];
}

SmokingBlocks smokingTimeBlocks(List<Event> events, List<String> days) {
  final daySet = days.toSet();
  var morning = 0.0;
  var afternoon = 0.0;
  var evening = 0.0;
  var night = 0.0;

  for (final e in events) {
    if (!daySet.contains(e.date) || e.type != EventType.cigarette) continue;
    final m = e.minute;
    if (m == null) continue;
    final count = e.count;
    if (m >= 360 && m < 720) {
      morning += count;
    } else if (m >= 720 && m < 960) {
      afternoon += count;
    } else if (m >= 960 && m < 1200) {
      evening += count;
    } else {
      night += count;
    }
  }
  return SmokingBlocks(
    morning: morning,
    afternoon: afternoon,
    evening: evening,
    night: night,
  );
}

class PatternComparison extends Equatable {
  const PatternComparison({
    required this.title,
    required this.groupALabel,
    required this.groupBLabel,
    required this.avgA,
    required this.avgB,
    required this.countA,
    required this.countB,
  });

  final String title;
  final String groupALabel;
  final String groupBLabel;
  final double? avgA;
  final double? avgB;
  final int countA;
  final int countB;

  bool get isSmall => countA < 3 || countB < 3;
  double? get diff => (avgA == null || avgB == null) ? null : avgA! - avgB!;
  int get conf => confidence(math.min(countA, countB));

  @override
  List<Object?> get props => [
    title,
    groupALabel,
    groupBLabel,
    avgA,
    avgB,
    countA,
    countB,
  ];
}

List<PatternComparison> smokingPatterns(List<Event> events, List<String> days) {
  final m = weekMetrics(events, days);
  final idx = byDate(events);

  bool hasLateOrder(String date) {
    for (final e in idx[date] ?? const <Event>[]) {
      final min = e.minute;
      if (min == null) continue;
      final late = min >= 22 * 60 || min < 4 * 60;
      if (!late) continue;
      final isOrder =
          (e.isSpend &&
              (e.channel == 'quick_commerce' ||
                  e.channel == 'food_delivery' ||
                  e.category == 'food.delivery_meal')) ||
          e.type == EventType.meal ||
          e.type == EventType.snack;
      if (isOrder) return true;
    }
    return false;
  }

  PatternComparison pair({
    required String title,
    required String aLabel,
    required String bLabel,
    required bool? Function(int i) pickA,
  }) {
    final a = <double>[];
    final b = <double>[];
    for (var i = 0; i < days.length; i++) {
      final c = m.cigs[i];
      final flag = pickA(i);
      if (c == null || flag == null) continue;
      (flag ? a : b).add(c);
    }
    double? avg(List<double> xs) =>
        xs.isEmpty ? null : xs.reduce((x, y) => x + y) / xs.length;
    return PatternComparison(
      title: title,
      groupALabel: aLabel,
      groupBLabel: bLabel,
      avgA: avg(a),
      avgB: avg(b),
      countA: a.length,
      countB: b.length,
    );
  }

  return [
    pair(
      title: 'Night before',
      aLabel: 'Under 6 h',
      bLabel: '6 h or more',
      pickA: (i) => m.sleep[i] == null ? null : m.sleep[i]! < 6,
    ),
    pair(
      title: 'Late order',
      aLabel: 'After 22:00',
      bLabel: 'None',
      pickA: (i) => hasLateOrder(days[i]),
    ),
    pair(
      title: 'Office vs off day',
      aLabel: 'Office',
      bLabel: 'Off',
      pickA: (i) => m.legs[i].isNotEmpty,
    ),
    pair(
      title: 'Day of week',
      aLabel: 'Sat–Sun',
      bLabel: 'Mon–Fri',
      pickA: (i) {
        final wd = parseDate(days[i])!.weekday;
        return wd == DateTime.saturday || wd == DateTime.sunday;
      },
    ),
  ];
}

class NapEntry extends Equatable {
  const NapEntry({
    required this.date,
    this.time,
    this.endTime,
    required this.summary,
    this.minutes,
  });

  final String date;
  final String? time;
  final String? endTime;
  final String summary;
  final int? minutes;

  @override
  List<Object?> get props => [date, time, endTime, summary, minutes];
}

List<NapEntry> napsIn(List<Event> events, List<String> days) {
  final daySet = days.toSet();
  final out = <NapEntry>[];
  for (final e in events) {
    if (!daySet.contains(e.date) || e.type != EventType.nap) continue;
    final startMin = e.minute;
    final endMin = minutesOf(e.endTime);
    final mins = (startMin != null && endMin != null)
        ? (endMin - startMin) % 1440
        : (e.qty != null
              ? (e.unit?.toLowerCase().startsWith('m') == true
                    ? e.qty!.round()
                    : (e.qty! * 60).round())
              : null);
    final window = (e.time != null && e.endTime != null)
        ? '${e.time} → ${e.endTime}'
        : (e.time ?? 'time not logged');
    final lbl = e.label?.trim();
    final desc = (lbl == null || lbl.isEmpty) ? window : '$window, $lbl';
    out.add(
      NapEntry(
        date: e.date,
        time: e.time,
        endTime: e.endTime,
        summary: desc,
        minutes: mins,
      ),
    );
  }
  return out.reversed.toList();
}

class SleepAuditIssue extends Equatable {
  const SleepAuditIssue(this.wakeDate, this.title, this.detail);
  final String wakeDate;
  final String title;
  final String detail;

  @override
  List<Object?> get props => [wakeDate, title, detail];
}

List<SleepAuditIssue> detectSleepIssues(List<Event> events, List<String> days) {
  final daySet = days.toSet();
  final byWake = <String, List<Night>>{};
  for (final n in nights(events)) {
    if (!daySet.contains(n.wakeDate)) continue;
    (byWake[n.wakeDate] ??= []).add(n);
  }
  final issues = <SleepAuditIssue>[];
  for (final MapEntry(:key, :value) in byWake.entries) {
    final totalH = value.fold<double>(0, (a, n) => a + (n.hours ?? 0));
    final overlaps =
        value.length > 1 &&
        value.any((a) {
          final sa = a.segmentOn(key);
          if (sa == null) return false;
          return value.any((b) {
            if (identical(a, b)) return false;
            final sb = b.segmentOn(key);
            return sb != null && sa.$1 < sb.$2 && sb.$1 < sa.$2;
          });
        });
    if (overlaps || value.length > 1 && totalH > 12) {
      final spans = [
        for (final n in value)
          if (n.bedMin != null)
            '${hhmmOf(n.bedMin!)} → ${n.wakeMin == null ? '?' : hhmmOf(n.wakeMin!)}',
      ].join(' and ');
      issues.add(
        SleepAuditIssue(
          key,
          overlaps
              ? 'Two sleep rows overlap${spans.isEmpty ? '' : ': $spans'}'
              : 'Multiple sleep rows sum to ${trimNum(totalH)} h',
          'Adds up to ${trimNum(totalH)} h. Void one with fix_event.',
        ),
      );
    } else if (totalH > 12) {
      issues.add(
        SleepAuditIssue(
          key,
          'Night over 12 h logged (${trimNum(totalH)} h)',
          'Check whether a nap was included or fix_event is needed.',
        ),
      );
    }
  }
  return issues;
}

class PeriodView extends Equatable {
  const PeriodView({
    required this.period,
    required this.tracked,
    required this.metrics,
    required this.previous,
    required this.patternDays,
    required this.patternFallback,
    required this.money,
    required this.body,
    required this.smokingBlocks,
    required this.patterns,
    required this.naps,
    required this.sleepIssues,
    this.food = const FoodPeriodBreakdown(),
    this.travel = const TravelPeriodBreakdown(),
    this.orders = const [],
    this.work = const WorkPeriodBreakdown(),
    this.notes = const NotesPeriodBreakdown(),
    this.usualCigs,
    this.usualSleep,
    this.usualBurn,
    this.usualSteps,
  });

  final Period period;
  final List<String> tracked;
  final WeekMetrics metrics;
  final WeekMetrics? previous;
  final List<String> patternDays;
  final bool patternFallback;
  final MoneyPeriodBreakdown money;
  final BodyPeriodBreakdown body;
  final SmokingBlocks smokingBlocks;
  final List<PatternComparison> patterns;
  final List<NapEntry> naps;
  final List<SleepAuditIssue> sleepIssues;
  final FoodPeriodBreakdown food;
  final TravelPeriodBreakdown travel;
  final List<SpendOrder> orders;
  final WorkPeriodBreakdown work;
  final NotesPeriodBreakdown notes;
  final UsualRange? usualCigs;
  final UsualRange? usualSleep;
  final UsualRange? usualBurn;
  final UsualRange? usualSteps;

  @override
  List<Object?> get props => [
    period,
    tracked,
    metrics,
    previous,
    patternDays,
    patternFallback,
    money,
    body,
    smokingBlocks,
    patterns,
    naps,
    sleepIssues,
    food,
    travel,
    orders,
    work,
    notes,
    usualCigs,
    usualSleep,
    usualBurn,
    usualSteps,
  ];
}

WeekMetrics? allHistoryMetrics(
  List<Event> events, {
  required String? firstDate,
  required String today,
}) {
  if (firstDate == null) return null;
  final count = daysBetween(firstDate, today);
  if (count < 0) return null;
  final days = [for (var i = 0; i <= count; i++) addDays(firstDate, i)];
  return weekMetrics(events, days);
}

PeriodView periodView(
  List<Event> events,
  Period p, {
  required String firstDate,
  required String today,
  WeekMetrics? allHistory,
}) {
  final tracked = p.tracked(firstDate, today);
  final metrics = weekMetrics(events, tracked);

  final prevTracked = p.shift(-1).tracked(firstDate, today);
  final previous = prevTracked.isEmpty
      ? null
      : weekMetrics(events, prevTracked);

  final patternFallback = tracked.length < 14;
  final List<String> patternDays;
  if (!patternFallback) {
    patternDays = tracked;
  } else {
    final ref = p.end.compareTo(today) < 0 ? p.end : today;
    final raw30 = daysEnding(ref, n: 30);
    patternDays = [
      for (final d in raw30)
        if (d.compareTo(firstDate) >= 0 && d.compareTo(today) <= 0) d,
    ];
  }

  final allMetrics =
      allHistory ??
      allHistoryMetrics(events, firstDate: firstDate, today: today);
  final indexed = byDate(events);

  return PeriodView(
    period: p,
    tracked: tracked,
    metrics: metrics,
    previous: previous,
    patternDays: patternDays,
    patternFallback: patternFallback,
    money: computeMoneyBreakdown(events, tracked),
    body: computeBodyBreakdown(events, tracked),
    smokingBlocks: smokingTimeBlocks(events, tracked),
    patterns: smokingPatterns(events, patternDays),
    naps: napsIn(events, tracked),
    sleepIssues: detectSleepIssues(events, tracked),
    food: computeFoodBreakdown(events, tracked, indexed: indexed),
    travel: computeTravelBreakdown(events, tracked, indexed: indexed),
    orders: computeOrders(events, tracked),
    work: computeWorkBreakdown(events, tracked, indexed: indexed),
    notes: computeNotesBreakdown(events, tracked, indexed: indexed),
    usualCigs: allMetrics == null ? null : usualRange(allMetrics.cigs),
    usualSleep: allMetrics == null ? null : usualRange(allMetrics.sleep),
    usualBurn: allMetrics == null ? null : usualRange(allMetrics.dayToDay),
    usualSteps: allMetrics == null ? null : usualRange(allMetrics.steps),
  );
}

/// 12 entries for [year]; null when the month has zero tracked days.
List<WeekMetrics?> monthsOfYear(
  List<Event> events,
  int year, {
  required String firstDate,
  required String today,
}) {
  return [
    for (var m = 1; m <= 12; m++)
      () {
        final period = Period.containing(
          PeriodKind.month,
          '$year-${m.toString().padLeft(2, '0')}-01',
        );
        final tracked = period.tracked(firstDate, today);
        return tracked.isEmpty ? null : weekMetrics(events, tracked);
      }(),
  ];
}

/// Overview insight cards over [view.patternDays], hiding comparison patterns
/// when either side has fewer than [minSideDays] days (spec §2, §6).
List<InsightCard> periodInsightCards(
  List<Event> events,
  PeriodView view, {
  int minSideDays = 3,
}) {
  if (view.patternDays.isEmpty) return const [];
  final pm = weekMetrics(events, view.patternDays);
  final cards = <InsightCard>[];
  final timed = pm.timedTotal;

  if (timed > 0) {
    final together = pm.paired * 3 >= timed;
    cards.add(
      InsightCard(
        together
            ? 'Tea and cigarettes go together'
            : 'Most cigarettes come without a tea',
        '${trimNum(pm.paired)} of ${trimNum(timed)} timed cigarettes were logged at the same minute as a tea. A direct count.',
        confidence(0, direct: true),
      ),
    );
  }

  for (final p in view.patterns) {
    if (p.isSmall || p.avgA == null || p.avgB == null) continue;
    if (p.countA < minSideDays || p.countB < minSideDays) continue;
    final diff = p.avgA! - p.avgB!;
    if (diff.abs() < 0.05) continue;
    cards.add(
      InsightCard(
        diff > 0
            ? 'More cigarettes with ${p.groupALabel.toLowerCase()}'
            : 'Fewer cigarettes with ${p.groupALabel.toLowerCase()}',
        '${trimNum(p.avgA)} a day (${p.groupALabel}, ${p.countA} days) vs ${trimNum(p.avgB)} (${p.groupBLabel}, ${p.countB} days).',
        p.conf,
      ),
    );
  }

  final odd = outlierNight(pm);
  if (odd != null) {
    final i = pm.days.indexOf(odd.wakeDate);
    final parts = <String>[
      'Asleep ${hhmmOf(odd.bedMin!)}${odd.wakeMin == null ? '' : ' to ${hhmmOf(odd.wakeMin!)}'}',
      if (i >= 0 && pm.steps[i] != null)
        '${rupees(pm.steps[i]).substring(1)} steps',
      if (i >= 0 && pm.dayToDay[i] != null) '${rupees(pm.dayToDay[i])} spent',
    ];
    final day = parseDate(odd.wakeDate)!.day;
    cards.add(
      InsightCard(
        '${dow3(parseDate(odd.wakeDate)!)} $day stands out',
        '${parts.join(', ')}. One day, so it is a note, not a pattern.',
        1,
      ),
    );
  }
  return cards;
}
