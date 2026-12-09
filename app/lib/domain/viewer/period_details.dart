import 'package:equatable/equatable.dart';

import '../derivations/daily_stats.dart' show isProtein;
import '../event.dart';
import '../event_type.dart';
import 'period.dart';
import 'viewer_events.dart';

const _orderChannels = {'quick_commerce', 'food_delivery', 'online'};
const _orderExcludedTopCats = {
  'transport',
  'subscriptions',
  'bills',
  'learning_career',
  'learning',
};

const foodCategoryOrder = [
  'food.delivery_meal',
  'food.eating_out',
  'food.groceries',
  'food.snacks_drinks',
  'food.tea_coffee',
];

const foodCategoryLabels = {
  'food.delivery_meal': 'Delivered meals',
  'food.eating_out': 'Eaten out',
  'food.groceries': 'Groceries',
  'food.snacks_drinks': 'Snacks & drinks',
  'food.tea_coffee': 'Tea & coffee',
};

class LateEatingDay extends Equatable {
  const LateEatingDay({required this.date, required this.lateCount, this.cigs});

  final String date;
  final int lateCount;
  final double? cigs;

  @override
  List<Object?> get props => [date, lateCount, cigs];
}

class FoodPeriodBreakdown extends Equatable {
  const FoodPeriodBreakdown({
    this.days = const [],
    this.dailyMealsSnacks = const [],
    this.lateIndices = const {},
    this.mealsTotal = 0,
    this.snacksTotal = 0,
    this.teaTotal = 0,
    this.coffeeTotal = 0,
    this.mealsPerDay,
    this.cupsPerDay,
    this.lateDays = const [],
    this.spendByCategory = const {},
    this.spendTotal,
    this.spendPerDay,
    this.cookedByOthersPct,
    this.supplementDays = 0,
  });

  final List<String> days;
  final List<double?> dailyMealsSnacks;
  final Set<int> lateIndices;
  final double mealsTotal;
  final double snacksTotal;
  final double teaTotal;
  final double coffeeTotal;
  final double? mealsPerDay;
  final double? cupsPerDay;
  final List<LateEatingDay> lateDays;
  final Map<String, double> spendByCategory;
  final double? spendTotal;
  final double? spendPerDay;
  final int? cookedByOthersPct;
  final int supplementDays;

  @override
  List<Object?> get props => [
    days,
    dailyMealsSnacks,
    lateIndices,
    mealsTotal,
    snacksTotal,
    teaTotal,
    coffeeTotal,
    mealsPerDay,
    cupsPerDay,
    lateDays,
    spendByCategory,
    spendTotal,
    spendPerDay,
    cookedByOthersPct,
    supplementDays,
  ];
}

String? _canonicalFoodSpendCat(String? raw) {
  return switch (raw) {
    'food.delivery_meal' ||
    'delivery' ||
    'food_delivery' => 'food.delivery_meal',
    'food.eating_out' ||
    'food_out' ||
    'canteen' ||
    'street_food' ||
    'food' => 'food.eating_out',
    'food.groceries' || 'groceries' => 'food.groceries',
    'food.snacks_drinks' || 'drinks' => 'food.snacks_drinks',
    'food.tea_coffee' || 'tea' => 'food.tea_coffee',
    _ => null,
  };
}

double _foodItemCount(Event e) {
  if (e.unit != null && e.unit!.trim().isNotEmpty) return 1;
  return e.count;
}

FoodPeriodBreakdown computeFoodBreakdown(
  List<Event> events,
  List<String> days, {
  Map<String, List<Event>>? indexed,
}) {
  final idx = indexed ?? byDate(events);
  final dailyMealsSnacks = <double?>[];
  final dailyCups = <double?>[];
  final lateIndices = <int>{};
  final lateDays = <LateEatingDay>[];
  final spendByCat = <String, double>{for (final k in foodCategoryOrder) k: 0};

  var mealsTotal = 0.0;
  var snacksTotal = 0.0;
  var teaTotal = 0.0;
  var coffeeTotal = 0.0;
  var spendTotal = 0.0;
  var hasSpend = false;
  var supplementDays = 0;

  for (var i = 0; i < days.length; i++) {
    final d = days[i];
    final dayEvents = idx[d] ?? const <Event>[];
    var dayMealSnack = 0.0;
    var hasMealOrSnack = false;
    var dayCups = 0.0;
    var hasCup = false;
    var dayLate = 0;
    var dayCigs = 0.0;
    var hasCigs = false;
    var hasSupp = false;

    for (final e in dayEvents) {
      if (e.type == EventType.cigarette) {
        hasCigs = true;
        dayCigs += e.count;
      } else if ((e.type == EventType.meal || e.type == EventType.snack) &&
          !isProtein(e)) {
        hasMealOrSnack = true;
        final c = _foodItemCount(e);
        dayMealSnack += c;
        if (e.type == EventType.meal) {
          mealsTotal += c;
        } else {
          snacksTotal += c;
        }
        final m = e.minute;
        if (m != null && (m >= 22 * 60 || m < 4 * 60)) {
          dayLate++;
        }
      } else if (e.type == EventType.tea) {
        hasCup = true;
        dayCups += e.count;
        teaTotal += e.count;
      } else if (e.type == EventType.coffee) {
        hasCup = true;
        dayCups += e.count;
        coffeeTotal += e.count;
      } else if (e.type == EventType.supplement) {
        hasSupp = true;
      } else if (e.isSpend) {
        final canon = _canonicalFoodSpendCat(e.category);
        if (canon != null) {
          hasSpend = true;
          spendTotal += e.amountInr!;
          spendByCat[canon] = (spendByCat[canon] ?? 0) + e.amountInr!;
        }
      }
    }

    dailyMealsSnacks.add(hasMealOrSnack ? dayMealSnack : null);
    dailyCups.add(hasCup ? dayCups : null);
    if (dayLate > 0) {
      lateIndices.add(i);
      lateDays.add(
        LateEatingDay(
          date: d,
          lateCount: dayLate,
          cigs: hasCigs ? dayCigs : null,
        ),
      );
    }
    if (hasSupp) supplementDays++;
  }

  final cooked =
      (spendByCat['food.delivery_meal'] ?? 0) +
      (spendByCat['food.eating_out'] ?? 0);
  final cookedPct = hasSpend && spendTotal > 0
      ? (cooked / spendTotal * 100).round()
      : null;

  return FoodPeriodBreakdown(
    days: days,
    dailyMealsSnacks: dailyMealsSnacks,
    lateIndices: lateIndices,
    mealsTotal: mealsTotal,
    snacksTotal: snacksTotal,
    teaTotal: teaTotal,
    coffeeTotal: coffeeTotal,
    mealsPerDay: meanOf(dailyMealsSnacks),
    cupsPerDay: meanOf(dailyCups),
    lateDays: lateDays.reversed.toList(),
    spendByCategory: spendByCat,
    spendTotal: hasSpend ? spendTotal : null,
    spendPerDay: hasSpend && days.isNotEmpty ? spendTotal / days.length : null,
    cookedByOthersPct: cookedPct,
    supplementDays: supplementDays,
  );
}

class TravelPeriodBreakdown extends Equatable {
  const TravelPeriodBreakdown({
    this.days = const [],
    this.dailyTotals = const [],
    this.total,
    this.perDayAvg,
    this.tripCount = 0,
    this.rideCount = 0,
    this.publicCount = 0,
    this.rideTotal,
    this.publicTotal,
    this.rideAvg,
    this.publicAvg,
    this.officeTotal,
    this.otherTotal,
    this.guessedCount = 0,
  });

  final List<String> days;
  final List<double?> dailyTotals;
  final double? total;
  final double? perDayAvg;
  final int tripCount;
  final int rideCount;
  final int publicCount;
  final double? rideTotal;
  final double? publicTotal;
  final double? rideAvg;
  final double? publicAvg;
  final double? officeTotal;
  final double? otherTotal;
  final int guessedCount;

  @override
  List<Object?> get props => [
    days,
    dailyTotals,
    total,
    perDayAvg,
    tripCount,
    rideCount,
    publicCount,
    rideTotal,
    publicTotal,
    rideAvg,
    publicAvg,
    officeTotal,
    otherTotal,
    guessedCount,
  ];
}

final _publicRe = RegExp(
  r'\b(bus|metro|train|cityflo|chalo|local)\b',
  caseSensitive: false,
);
final _officeRe = RegExp(
  r'\b(office|bkc|cityflo|chalo|work)\b',
  caseSensitive: false,
);

TravelPeriodBreakdown computeTravelBreakdown(
  List<Event> events,
  List<String> days, {
  Map<String, List<Event>>? indexed,
}) {
  final idx = indexed ?? byDate(events);
  final dailyTotals = <double?>[];
  var total = 0.0;
  var tripCount = 0;
  var rideCount = 0;
  var publicCount = 0;
  var rideTotal = 0.0;
  var publicTotal = 0.0;
  var officeTotal = 0.0;
  var otherTotal = 0.0;
  var hasOffice = false;
  var hasOther = false;
  var guessedCount = 0;

  for (final d in days) {
    var daySum = 0.0;
    var hasDay = false;
    for (final e in idx[d] ?? const <Event>[]) {
      if (!e.isSpend) continue;
      final cat = e.category ?? '';
      if (cat != 'transport.ride' &&
          cat != 'transport.public' &&
          cat != 'transport') {
        continue;
      }
      final amt = e.amountInr!;
      hasDay = true;
      daySum += amt;
      total += amt;
      tripCount++;

      final text = '${e.label ?? ''} ${e.note ?? ''}';
      final isPublic =
          cat == 'transport.public' ||
          (cat == 'transport' && _publicRe.hasMatch(text));
      if (isPublic) {
        publicCount++;
        publicTotal += amt;
      } else {
        rideCount++;
        rideTotal += amt;
      }

      final bool isOffice;
      if (e.purpose == 'office') {
        isOffice = true;
      } else if (e.purpose == 'other') {
        isOffice = false;
      } else {
        guessedCount++;
        isOffice = _officeRe.hasMatch(text);
      }
      if (isOffice) {
        hasOffice = true;
        officeTotal += amt;
      } else {
        hasOther = true;
        otherTotal += amt;
      }
    }
    dailyTotals.add(hasDay ? daySum : null);
  }

  return TravelPeriodBreakdown(
    days: days,
    dailyTotals: dailyTotals,
    total: tripCount == 0 ? null : total,
    perDayAvg: tripCount == 0 || days.isEmpty ? null : total / days.length,
    tripCount: tripCount,
    rideCount: rideCount,
    publicCount: publicCount,
    rideTotal: rideCount == 0 ? null : rideTotal,
    publicTotal: publicCount == 0 ? null : publicTotal,
    rideAvg: rideCount == 0 ? null : rideTotal / rideCount,
    publicAvg: publicCount == 0 ? null : publicTotal / publicCount,
    officeTotal: hasOffice ? officeTotal : null,
    otherTotal: hasOther ? otherTotal : null,
    guessedCount: guessedCount,
  );
}

class OrderItem extends Equatable {
  const OrderItem({
    required this.category,
    required this.amount,
    required this.label,
  });

  final String category;
  final double amount;
  final String label;

  @override
  List<Object?> get props => [category, amount, label];
}

class SpendOrder extends Equatable {
  const SpendOrder({
    required this.date,
    this.time,
    required this.merchant,
    required this.channel,
    required this.total,
    required this.items,
  });

  final String date;
  final String? time;
  final String merchant;
  final String channel;
  final double total;
  final List<OrderItem> items;

  @override
  List<Object?> get props => [date, time, merchant, channel, total, items];
}

List<SpendOrder> computeOrders(List<Event> events, List<String> days) {
  final daySet = days.toSet();
  final groups = <String, List<Event>>{};

  for (final e in events) {
    if (!daySet.contains(e.date) || !e.isSpend) continue;
    final ch = e.channel;
    if (ch == null || !_orderChannels.contains(ch)) continue;
    final cat = e.category ?? 'other';
    final top = cat.split('.').first;
    if (_orderExcludedTopCats.contains(top)) continue;

    final ref = e.orderRef?.trim();
    final key = (ref != null && ref.isNotEmpty)
        ? 'ref:$ref'
        : 'dt:${e.date}|${e.time ?? ''}|${(e.merchantName ?? '').toLowerCase()}';
    (groups[key] ??= []).add(e);
  }

  final orders = <SpendOrder>[];
  for (final rows in groups.values) {
    rows.sort(compareEvents);
    final first = rows.first;
    final total = rows.fold<double>(0, (a, e) => a + e.amountInr!);
    final merchant =
        rows.map((e) => e.merchantName).whereType<String>().firstOrNull ??
        'Order';
    final items = [
      for (final e in rows)
        OrderItem(
          category: e.category ?? 'other',
          amount: e.amountInr!,
          label: e.itemText,
        ),
    ];
    orders.add(
      SpendOrder(
        date: first.date,
        time: first.time,
        merchant: merchant,
        channel: first.channel ?? '',
        total: total,
        items: items,
      ),
    );
  }

  orders.sort((a, b) {
    final c = b.date.compareTo(a.date);
    if (c != 0) return c;
    return (b.time ?? '').compareTo(a.time ?? '');
  });
  return orders;
}

class StudyEntry extends Equatable {
  const StudyEntry({
    required this.date,
    this.time,
    required this.topic,
    this.minutes,
    this.note,
  });

  final String date;
  final String? time;
  final String topic;
  final int? minutes;
  final String? note;

  @override
  List<Object?> get props => [date, time, topic, minutes, note];
}

class JobActionEntry extends Equatable {
  const JobActionEntry({
    required this.date,
    this.time,
    required this.kind,
    this.company,
  });

  final String date;
  final String? time;
  final String kind;
  final String? company;

  @override
  List<Object?> get props => [date, time, kind, company];
}

class WorkLogEntry extends Equatable {
  const WorkLogEntry({
    required this.date,
    this.time,
    required this.summary,
    this.detail,
    this.project,
    this.category,
    this.source,
    this.approx = false,
  });

  final String date;
  final String? time;
  final String summary;
  final String? detail;
  final String? project;
  final String? category;
  final String? source;
  final bool approx;

  @override
  List<Object?> get props => [
    date,
    time,
    summary,
    detail,
    project,
    category,
    source,
    approx,
  ];
}

class ScreenTimeEntry extends Equatable {
  const ScreenTimeEntry({
    required this.date,
    this.time,
    required this.app,
    this.minutes,
  });

  final String date;
  final String? time;
  final String app;
  final int? minutes;

  @override
  List<Object?> get props => [date, time, app, minutes];
}

class WorkPeriodBreakdown extends Equatable {
  const WorkPeriodBreakdown({
    this.days = const [],
    this.studySessions = const [],
    this.studyMinutesTotal,
    this.jobActions = const [],
    this.workNotes = const [],
    this.workByProject = const {},
    this.screenTimeEntries = const [],
    this.dailyScreenTime = const [],
    this.screenTimeAvgMin,
    this.screenTimeDays = 0,
  });

  final List<String> days;
  final List<StudyEntry> studySessions;
  final int? studyMinutesTotal;
  final List<JobActionEntry> jobActions;
  final List<WorkLogEntry> workNotes;
  final Map<String, int> workByProject;
  final List<ScreenTimeEntry> screenTimeEntries;
  final List<double?> dailyScreenTime;
  final double? screenTimeAvgMin;
  final int screenTimeDays;

  @override
  List<Object?> get props => [
    days,
    studySessions,
    studyMinutesTotal,
    jobActions,
    workNotes,
    workByProject,
    screenTimeEntries,
    dailyScreenTime,
    screenTimeAvgMin,
    screenTimeDays,
  ];
}

WorkPeriodBreakdown computeWorkBreakdown(
  List<Event> events,
  List<String> days, {
  Map<String, List<Event>>? indexed,
}) {
  final idx = indexed ?? byDate(events);
  final study = <StudyEntry>[];
  final jobs = <JobActionEntry>[];
  final work = <WorkLogEntry>[];
  final workByProj = <String, int>{};
  final screenEntries = <ScreenTimeEntry>[];
  final dailyScreen = <double?>[];
  var studyMins = 0;
  var hasStudyMins = false;
  var screenDays = 0;

  for (final d in days) {
    final dayEvents = idx[d] ?? const <Event>[];
    double? totalRowMin;
    var appSumMin = 0.0;
    var hasAppMin = false;

    for (final e in dayEvents) {
      switch (e.type) {
        case EventType.study:
          final mins = e.qty?.round();
          if (mins != null) {
            hasStudyMins = true;
            studyMins += mins;
          }
          final lbl = e.label?.trim();
          study.add(
            StudyEntry(
              date: d,
              time: e.time,
              topic: (lbl != null && lbl.isNotEmpty) ? lbl : 'Study session',
              minutes: mins,
              note: e.note?.trim().isEmpty == true ? null : e.note?.trim(),
            ),
          );
          break;
        case EventType.jobAction:
          final k = e.label?.trim();
          jobs.add(
            JobActionEntry(
              date: d,
              time: e.time,
              kind: (k != null && k.isNotEmpty) ? k : 'job_action',
              company: e.note?.trim().isEmpty == true ? null : e.note?.trim(),
            ),
          );
          break;
        case EventType.work:
          final lbl = e.label?.trim();
          final note = e.note?.trim();
          final cat = e.category?.trim();
          final hasLbl = lbl != null && lbl.isNotEmpty;
          final hasNote = note != null && note.isNotEmpty;
          final hasCat = cat != null && cat.isNotEmpty;
          final project = (hasNote || hasCat) && hasLbl ? lbl : null;
          final summary = hasNote
              ? note
              : (hasLbl ? lbl : (hasCat ? cat : 'Work'));
          final bucket = project ?? 'general';
          workByProj[bucket] = (workByProj[bucket] ?? 0) + 1;
          final src = e.source.trim();
          work.add(
            WorkLogEntry(
              date: d,
              time: e.time,
              summary: summary,
              project: project,
              category: hasCat ? cat : null,
              source: src.isEmpty ? null : src,
              approx: e.approx,
            ),
          );
          break;
        case EventType.screenTime:
          final mins = e.qty?.round();
          final app = e.label?.trim();
          screenEntries.add(
            ScreenTimeEntry(
              date: d,
              time: e.time,
              app: (app != null && app.isNotEmpty) ? app : 'Screen time',
              minutes: mins,
            ),
          );
          if (e.qty != null) {
            if (app?.toLowerCase() == 'total') {
              totalRowMin = totalRowMin == null
                  ? e.qty!
                  : (e.qty! > totalRowMin ? e.qty! : totalRowMin);
            } else {
              hasAppMin = true;
              appSumMin += e.qty!;
            }
          }
          break;
        default:
          break;
      }
    }

    final dayScreen = totalRowMin ?? (hasAppMin ? appSumMin : null);
    if (dayScreen != null) screenDays++;
    dailyScreen.add(dayScreen);
  }

  final projectEntries = workByProj.entries.toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    });

  return WorkPeriodBreakdown(
    days: days,
    studySessions: study.reversed.toList(),
    studyMinutesTotal: hasStudyMins ? studyMins : null,
    jobActions: jobs.reversed.toList(),
    workNotes: work.reversed.toList(),
    workByProject: {for (final entry in projectEntries) entry.key: entry.value},
    screenTimeEntries: screenEntries.reversed.toList(),
    dailyScreenTime: dailyScreen,
    screenTimeAvgMin: meanOf(dailyScreen),
    screenTimeDays: screenDays,
  );
}

class NoteEntry extends Equatable {
  const NoteEntry({required this.date, this.time, required this.text});

  final String date;
  final String? time;
  final String text;

  @override
  List<Object?> get props => [date, time, text];
}

class EnergyMoodEntry extends Equatable {
  const EnergyMoodEntry({
    required this.date,
    this.time,
    required this.isMood,
    required this.text,
    this.score,
  });

  final String date;
  final String? time;
  final bool isMood;
  final String text;
  final double? score;

  @override
  List<Object?> get props => [date, time, isMood, text, score];
}

class NotesPeriodBreakdown extends Equatable {
  const NotesPeriodBreakdown({
    this.days = const [],
    this.notes = const [],
    this.dailyNoteCounts = const [],
    this.noteDays = 0,
    this.energyEntries = const [],
    this.moodEntries = const [],
    this.dailyMoodScores = const [],
    this.moodAvg,
  });

  final List<String> days;
  final List<NoteEntry> notes;
  final List<double?> dailyNoteCounts;
  final int noteDays;
  final List<EnergyMoodEntry> energyEntries;
  final List<EnergyMoodEntry> moodEntries;
  final List<double?> dailyMoodScores;
  final double? moodAvg;

  @override
  List<Object?> get props => [
    days,
    notes,
    dailyNoteCounts,
    noteDays,
    energyEntries,
    moodEntries,
    dailyMoodScores,
    moodAvg,
  ];
}

NotesPeriodBreakdown computeNotesBreakdown(
  List<Event> events,
  List<String> days, {
  Map<String, List<Event>>? indexed,
  Set<String>? cdTimes,
}) {
  final privateKeys = cdTimes ?? cdTimeKeys(events);
  final idx = indexed ?? byDate(events);
  final notes = <NoteEntry>[];
  final dailyNotes = <double?>[];
  final energy = <EnergyMoodEntry>[];
  final mood = <EnergyMoodEntry>[];
  final dailyMood = <double?>[];
  var noteDays = 0;

  for (final d in days) {
    var dayNotes = 0;
    double? dayMood;

    for (final e in idx[d] ?? const <Event>[]) {
      if (e.type == EventType.cd || isPrivateCdNote(e, privateKeys)) continue;

      if (e.type == EventType.note) {
        final lbl = e.label?.trim();
        final note = e.note?.trim();
        final text = (lbl != null && lbl.isNotEmpty)
            ? (note != null && note.isNotEmpty && note != lbl
                  ? '$lbl · $note'
                  : lbl)
            : (note ?? 'Note');
        notes.add(NoteEntry(date: d, time: e.time, text: text));
        dayNotes++;
      } else if (e.type == EventType.energy || e.type == EventType.mood) {
        final isMood = e.type == EventType.mood;
        final lbl = e.label?.trim();
        final note = e.note?.trim();
        final rawText = (lbl != null && lbl.isNotEmpty)
            ? lbl
            : ((note != null && note.isNotEmpty) ? note : '');
        final text = e.qty != null
            ? '${isMood ? 'Mood' : 'Energy'} ${e.qty == e.qty!.roundToDouble() ? e.qty!.toStringAsFixed(0) : e.qty!.toStringAsFixed(1)}/10'
                  '${rawText.isEmpty ? '' : ' · $rawText'}'
            : (rawText.isEmpty ? (isMood ? 'Mood' : 'Energy') : rawText);
        final entry = EnergyMoodEntry(
          date: d,
          time: e.time,
          isMood: isMood,
          text: text,
          score: e.qty,
        );
        if (isMood) {
          mood.add(entry);
          if (e.qty != null) dayMood = e.qty;
        } else {
          energy.add(entry);
        }
      }
    }

    if (dayNotes > 0) noteDays++;
    dailyNotes.add(dayNotes > 0 ? dayNotes.toDouble() : null);
    dailyMood.add(dayMood);
  }

  return NotesPeriodBreakdown(
    days: days,
    notes: notes.reversed.toList(),
    dailyNoteCounts: dailyNotes,
    noteDays: noteDays,
    energyEntries: energy.reversed.toList(),
    moodEntries: mood.reversed.toList(),
    dailyMoodScores: dailyMood,
    moodAvg: meanOf(dailyMood),
  );
}

/// Monthly series for Year view on Plan C screens; 12 slots Jan–Dec.
class YearPlanCDetails extends Equatable {
  const YearPlanCDetails({
    required this.foodMealsPerDay,
    required this.travelTotals,
    required this.screenTimePerDay,
    required this.noteCounts,
  });

  final List<double?> foodMealsPerDay;
  final List<double?> travelTotals;
  final List<double?> screenTimePerDay;
  final List<double?> noteCounts;

  @override
  List<Object?> get props => [
    foodMealsPerDay,
    travelTotals,
    screenTimePerDay,
    noteCounts,
  ];
}

YearPlanCDetails yearDetailsOfYear(
  List<Event> events,
  int year, {
  required String firstDate,
  required String today,
}) {
  final idx = byDate(events);
  final cdTimes = cdTimeKeys(events);
  final foodMeals = <double?>[];
  final travelTotals = <double?>[];
  final screenAvgs = <double?>[];
  final noteCounts = <double?>[];

  for (var m = 1; m <= 12; m++) {
    final p = Period.containing(
      PeriodKind.month,
      '$year-${m.toString().padLeft(2, '0')}-01',
    );
    final tracked = p.tracked(firstDate, today);
    if (tracked.isEmpty) {
      foodMeals.add(null);
      travelTotals.add(null);
      screenAvgs.add(null);
      noteCounts.add(null);
      continue;
    }
    final f = computeFoodBreakdown(events, tracked, indexed: idx);
    final t = computeTravelBreakdown(events, tracked, indexed: idx);
    final w = computeWorkBreakdown(events, tracked, indexed: idx);
    final n = computeNotesBreakdown(
      events,
      tracked,
      indexed: idx,
      cdTimes: cdTimes,
    );
    foodMeals.add(f.mealsPerDay);
    travelTotals.add(t.total);
    screenAvgs.add(w.screenTimeAvgMin);
    noteCounts.add(n.notes.isEmpty ? null : n.notes.length.toDouble());
  }

  return YearPlanCDetails(
    foodMealsPerDay: foodMeals,
    travelTotals: travelTotals,
    screenTimePerDay: screenAvgs,
    noteCounts: noteCounts,
  );
}
