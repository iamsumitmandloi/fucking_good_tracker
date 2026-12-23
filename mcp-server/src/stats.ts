import type {
  FirestoreCommitmentDoc,
  FirestoreEventDoc,
  FirestoreProjectDoc,
} from './firestore.ts';
import { commutesByDate } from './commute.ts';
import { isCommuteSpend, isDeliverySpend, isFlexSpend } from './spend.ts';

export function isDevOrTestId(id: string): boolean {
  return id.startsWith('dev-') || id.startsWith('test-');
}

export function effectiveEvents(events: FirestoreEventDoc[]): FirestoreEventDoc[] {
  const voided = new Set<string>();
  for (const e of events) {
    if (e.type === 'void' && !isDevOrTestId(e.id) && e.label) {
      voided.add(e.label);
    }
  }
  return events
    .filter(
      (e) =>
        !isDevOrTestId(e.id) && e.type !== 'void' && !voided.has(e.id),
    )
    .sort((a, b) => {
      const ka = `${a.date} ${a.time ?? '99:99'} ${a.createdAt ?? ''}`;
      const kb = `${b.date} ${b.time ?? '99:99'} ${b.createdAt ?? ''}`;
      return ka.localeCompare(kb);
    });
}

export function istToday(now = new Date()): string {
  const ist = new Date(now.getTime() + 330 * 60_000);
  return ist.toISOString().slice(0, 10);
}

export function dateRangeEnding(endDate: string, days: number): string[] {
  const [y, m, d] = endDate.split('-').map(Number);
  const out: string[] = [];
  for (let i = days - 1; i >= 0; i--) {
    const dt = new Date(Date.UTC(y, m - 1, d - i));
    out.push(dt.toISOString().slice(0, 10));
  }
  return out;
}

export interface BriefSummary {
  window: { start: string; end: string; days: number };
  daysLogged: number;
  missingDates: string[];
  totals: {
    cigarettes: number | null;
    tea: number | null;
    dayToDaySpendInr: number | null;
    oneOffOrBillsInr: number | null;
    sleepAvgH: number | null;
    sleepNights: number;
    napMinutes: number | null;
    stepsAvg: number | null;
    studyMinutes: number | null;
    /** Days in window on which the cig count was within the budget (default 5). */
    cigDaysWithinBudget: number | null;
    commuteSpendInr: number | null;
    commuteAvgMin: number | null;
    commutePartialDays: number;
    deliverySpendInr: number | null;
    cdCount: number | null;
    screenTimeAvgMin: number | null;
    jobActions: number | null;
    weightStartKg: number | null;
    weightEndKg: number | null;
  };
  cigTriggers: Record<string, number> | null;
  jobActionsByKind: Record<string, number> | null;
  /** One row per day, like the sheet's Daily Review. Missing = null, never 0. */
  daily: DailyRow[];
  quality: {
    approxEvents: number;
    untimedEvents: number;
  };
  activeCommitments: FirestoreCommitmentDoc[];
  activeProjects: Array<{
    id: string;
    name: string;
    kind: string;
    status: string;
    currentWork: string | null;
    nextStep: string | null;
    lastWorkedDate: string | null;
  }>;
  recentEvents: Array<{
    id: string;
    date: string;
    time: string | null;
    type: string;
    summary: string;
  }>;
}

export interface WorkSummaryItem {
  id: string;
  date: string;
  time: string | null;
  category: string | null;
  summary: string;
  approx: boolean;
  source: string;
}

export interface WorkProjectBucket {
  projectId: string;
  name: string;
  kind: string | null;
  status: string | null;
  currentWork: string | null;
  nextStep: string | null;
  totalEntries: number;
  byCategory: Record<string, number>;
  byMonth: Record<string, number>;
  entries: WorkSummaryItem[];
}

export interface WorkSummaryResult {
  window: { start: string; end: string; days: number };
  totalWorkEntries: number;
  projects: FirestoreProjectDoc[];
  byProject: WorkProjectBucket[];
}

export interface DailyRow {
  commuteMin: number | null;
  commutePartial: boolean;
  date: string;
  cigarettes: number | null;
  spendInr: number | null;
  oneOffInr: number | null;
  steps: number | null;
  weightKg: number | null;
  sleepH: number | null;
  napMin: number | null;
  studyMin: number | null;
  screenTimeMin: number | null;
  cd: number | null;
}

/** Fixed and non-monthly spend: kept out of daily burn (old rows: bills / one_off). */
export function isOneOffSpend(e: FirestoreEventDoc): boolean {
  return !isFlexSpend(e);
}

function minutesOf(t: string | null | undefined): number | null {
  if (!t) return null;
  const m = /^(\d{1,2}):(\d{2})$/.exec(t);
  return m ? Number(m[1]) * 60 + Number(m[2]) : null;
}

function addDays(date: string, n: number): string {
  const [y, m, d] = date.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10);
}

/** Same rule as the app (nights.dart): bedtime at or after 12:00 wakes the next day. */
export function sleepWakeDate(e: FirestoreEventDoc): string {
  const bed = minutesOf(e.time);
  return bed != null && bed >= 720 ? addDays(e.date, 1) : e.date;
}

/** qty, else time -> end_time. Null when neither is known. */
export function sleepHours(e: FirestoreEventDoc): number | null {
  if (e.qty != null) return e.qty;
  const bed = minutesOf(e.time);
  const wake = minutesOf(e.endTime);
  if (bed == null || wake == null) return null;
  return (((wake - bed) % 1440) + 1440) % 1440 / 60;
}

/** Duration in minutes from qty (or time -> end_time). Null when unknown. */
export function napMinutesOf(e: FirestoreEventDoc): number | null {
  if (e.qty != null) {
    return e.unit?.trim().toLowerCase().startsWith('m')
      ? Math.round(e.qty)
      : Math.round(e.qty * 60);
  }
  const h = sleepHours(e);
  return h == null ? null : Math.round(h * 60);
}

/** Hours slept per wake date; rows sharing a wake date add up (night sleep only). */
export function sleepByWakeDate(clean: FirestoreEventDoc[]): Map<string, number> {
  const out = new Map<string, number>();
  for (const e of clean) {
    if (e.type !== 'sleep') continue;
    const h = sleepHours(e);
    if (h == null) continue;
    const d = sleepWakeDate(e);
    out.set(d, (out.get(d) ?? 0) + h);
  }
  return out;
}

function r1(n: number): number {
  return Math.round(n * 10) / 10;
}
function r2(n: number): number {
  return Math.round(n * 100) / 100;
}

export function buildDailyRows(
  clean: FirestoreEventDoc[],
  days: string[],
  commutes = commutesByDate(clean),
): DailyRow[] {
  const sleepByDay = sleepByWakeDate(clean);
  const byDate = new Map<string, FirestoreEventDoc[]>();
  for (const e of clean) {
    const list = byDate.get(e.date);
    if (list) list.push(e);
    else byDate.set(e.date, [e]);
  }
  return days.map((date) => {
    const evs = byDate.get(date) ?? [];
    const commute = commutes.get(date);
    let cigs: number | null = null;
    let spend: number | null = null;
    let oneOff: number | null = null;
    let steps: number | null = null;
    let weight: number | null = null;
    let weightKey = '';
    const sleep = sleepByDay.get(date) ?? null;
    let napMin: number | null = null;
    let study: number | null = null;
    let screen: number | null = null;
    let cd: number | null = null;
    for (const e of evs) {
      switch (e.type) {
        case 'cigarette':
          cigs = (cigs ?? 0) + (e.qty ?? 1);
          break;
        case 'spend':
          if (e.amountInr != null) {
            if (isOneOffSpend(e)) oneOff = (oneOff ?? 0) + e.amountInr;
            else spend = (spend ?? 0) + e.amountInr;
          }
          break;
        case 'steps':
          if (e.qty != null) steps = Math.max(steps ?? 0, e.qty);
          break;
        case 'weight': {
          // Latest reading of the day wins.
          const k = `${e.time ?? '00:00'} ${e.createdAt ?? ''}`;
          if (e.qty != null && k >= weightKey) {
            weight = e.qty;
            weightKey = k;
          }
          break;
        }
        case 'nap': {
          const mins = napMinutesOf(e);
          if (mins != null) napMin = (napMin ?? 0) + mins;
          break;
        }
        case 'study':
          study = (study ?? 0) + (e.qty ?? 0);
          break;
        case 'screen_time':
          if (e.qty != null) screen = (screen ?? 0) + e.qty;
          break;
        case 'cd':
          cd = (cd ?? 0) + (e.qty ?? 1);
          break;
      }
    }
    return {
      date,
      commuteMin: commute?.minutes ?? null,
      commutePartial: commute?.partial ?? false,
      cigarettes: cigs == null ? null : r1(cigs),
      spendInr: spend == null ? null : r2(spend),
      oneOffInr: oneOff == null ? null : r2(oneOff),
      steps,
      weightKg: weight,
      sleepH: sleep == null ? null : r1(sleep),
      napMin,
      studyMin: study == null ? null : Math.round(study),
      screenTimeMin: screen == null ? null : Math.round(screen),
      cd,
    };
  });
}

export function formatEventSummary(e: FirestoreEventDoc): string {
  if (e.type === 'depart' || e.type === 'reach') {
    return [e.type === 'depart' ? 'Left' : 'Reached', e.label].filter(Boolean).join(' ');
  }
  if (e.type === 'spend' || e.type === 'transfer') {
    const amt = e.amountInr != null ? `₹${e.amountInr}` : e.type;
    return `${amt}${e.category ? ` (${e.category})` : ''}${e.label ? ` · ${e.label}` : ''}`;
  }
  if (e.type === 'sleep' || e.type === 'nap') {
    const h = e.qty != null ? `${e.qty}h` : e.type;
    const prefix = e.type === 'nap' ? 'nap ' : '';
    return `${prefix}${e.approx ? '~' : ''}${h} (${e.time ?? '?'} → ${e.endTime ?? '?'})`;
  }
  if (e.type === 'work') {
    const tag = [e.label, e.category].filter(Boolean).join(' · ');
    const summary = e.note?.trim() || e.label || 'Work';
    return tag && e.note ? `[${tag}] ${e.note}` : summary;
  }
  const qtyPart = e.qty != null ? `${e.qty}${e.unit ? ` ${e.unit}` : ''}` : '';
  return [qtyPart, e.label ?? e.type].filter(Boolean).join(' · ');
}

export function buildBrief(
  rawEvents: FirestoreEventDoc[],
  commitments: FirestoreCommitmentDoc[],
  days = 7,
  endDate = istToday(),
  cigBudget = 5,
  projects: FirestoreProjectDoc[] = [],
): BriefSummary {
  const clean = effectiveEvents(rawEvents);
  const windowDays = dateRangeEnding(endDate, Math.max(1, Math.min(31, days)));
  const daySet = new Set(windowDays);
  const inWindow = clean.filter((e) => daySet.has(e.date));

  const loggedDays = new Set(inWindow.map((e) => e.date));
  const missingDates = windowDays.filter((d) => !loggedDays.has(d));

  let cigs = 0;
  let hasCigs = false;
  let tea = 0;
  let hasTea = false;
  let daySpend = 0;
  let hasDaySpend = false;
  let excludedSpend = 0;
  let hasExcludedSpend = false;
  let studyMin = 0;
  let hasStudy = false;
  let approxEvents = 0;
  let untimedEvents = 0;
  const maxStepsByDay = new Map<string, number>();
  let commuteSpend = 0;
  let hasCommuteSpend = false;
  let deliverySpend = 0;
  let hasDeliverySpend = false;
  let jobActions = 0;
  const cigTriggers: Record<string, number> = {};
  const jobKinds: Record<string, number> = {};

  for (const e of inWindow) {
    if (e.approx) approxEvents++;
    if (!e.time) untimedEvents++;
    switch (e.type) {
      case 'cigarette':
        hasCigs = true;
        cigs += e.qty ?? 1;
        if (e.trigger) {
          cigTriggers[e.trigger] = (cigTriggers[e.trigger] ?? 0) + (e.qty ?? 1);
        }
        break;
      case 'tea':
        hasTea = true;
        tea += e.qty ?? 1;
        break;
      case 'spend':
        if (e.amountInr != null) {
          if (isOneOffSpend(e)) {
            hasExcludedSpend = true;
            excludedSpend += e.amountInr;
          } else {
            hasDaySpend = true;
            daySpend += e.amountInr;
            if (isCommuteSpend(e)) {
              hasCommuteSpend = true;
              commuteSpend += e.amountInr;
            }
            if (isDeliverySpend(e)) {
              hasDeliverySpend = true;
              deliverySpend += e.amountInr;
            }
          }
        }
        break;
      case 'job_action': {
        jobActions += e.qty ?? 1;
        const kind = (e.label ?? 'other').toLowerCase();
        jobKinds[kind] = (jobKinds[kind] ?? 0) + (e.qty ?? 1);
        break;
      }
      case 'steps':
        if (e.qty != null) {
          const prev = maxStepsByDay.get(e.date) ?? 0;
          if (e.qty > prev) maxStepsByDay.set(e.date, e.qty);
        }
        break;
      case 'study':
        hasStudy = true;
        studyMin += e.qty ?? 0;
        break;
    }
  }

  const stepsVals = Array.from(maxStepsByDay.values());
  const commutes = commutesByDate(clean);
  const daily = buildDailyRows(clean, windowDays, commutes);
  const commuteDays = daily.filter(d => d.commuteMin != null && commutes.get(d.date)?.office);
  // Sleep is per wake date (a night logged the day before the window can wake inside it).
  const sleepDays = daily.filter((d) => d.sleepH != null);
  const sleepNights = sleepDays.length;
  const sleepTotal = sleepDays.reduce((a, d) => a + (d.sleepH ?? 0), 0);
  const napDays = daily.filter((d) => d.napMin != null);
  const cigDays = daily.filter((d) => d.cigarettes != null);
  const cdDays = daily.filter((d) => d.cd != null);
  const screenDays = daily.filter((d) => d.screenTimeMin != null);
  const weightDays = daily.filter((d) => d.weightKg != null);
  const activeCommitments = commitments
    .filter((c) => c.status === 'active')
    .sort((a, b) => (a.createdAt ?? '').localeCompare(b.createdAt ?? ''));
  const activeProjects = projects
    .filter((p) => p.status === 'active')
    .sort((a, b) => (b.updatedAt ?? '').localeCompare(a.updatedAt ?? ''))
    .map((p) => ({
      id: p.id,
      name: p.name,
      kind: p.kind,
      status: p.status,
      currentWork: p.currentWork ?? null,
      nextStep: p.nextStep ?? null,
      lastWorkedDate: p.lastWorkedDate ?? null,
    }));

  return {
    window: {
      start: windowDays[0],
      end: windowDays[windowDays.length - 1],
      days: windowDays.length,
    },
    daysLogged: loggedDays.size,
    missingDates,
    totals: {
      cigarettes: hasCigs ? Math.round(cigs * 10) / 10 : null,
      tea: hasTea ? Math.round(tea * 10) / 10 : null,
      dayToDaySpendInr: hasDaySpend ? Math.round(daySpend * 100) / 100 : null,
      oneOffOrBillsInr: hasExcludedSpend
        ? Math.round(excludedSpend * 100) / 100
        : null,
      sleepAvgH:
        sleepNights > 0
          ? Math.round((sleepTotal / sleepNights) * 10) / 10
          : null,
      sleepNights,
      napMinutes:
        napDays.length > 0
          ? napDays.reduce((a, d) => a + (d.napMin ?? 0), 0)
          : null,
      stepsAvg:
        stepsVals.length > 0
          ? Math.round(
              stepsVals.reduce((a, b) => a + b, 0) / stepsVals.length,
            )
          : null,
      studyMinutes: hasStudy ? Math.round(studyMin) : null,
      cigDaysWithinBudget:
        cigDays.length > 0
          ? cigDays.filter((d) => (d.cigarettes ?? 0) <= cigBudget).length
          : null,
      commuteAvgMin: commuteDays.length
        ? commuteDays.reduce((sum, d) => sum + d.commuteMin!, 0) / commuteDays.length
        : null,
      commutePartialDays: daily.filter(d => d.commutePartial).length,
      commuteSpendInr: hasCommuteSpend ? r2(commuteSpend) : null,
      deliverySpendInr: hasDeliverySpend ? r2(deliverySpend) : null,
      cdCount:
        cdDays.length > 0
          ? cdDays.reduce((a, d) => a + (d.cd ?? 0), 0)
          : null,
      screenTimeAvgMin:
        screenDays.length > 0
          ? Math.round(
              screenDays.reduce((a, d) => a + (d.screenTimeMin ?? 0), 0) /
                screenDays.length,
            )
          : null,
      jobActions: Object.keys(jobKinds).length > 0 ? jobActions : null,
      weightStartKg: weightDays[0]?.weightKg ?? null,
      weightEndKg: weightDays[weightDays.length - 1]?.weightKg ?? null,
    },
    cigTriggers: Object.keys(cigTriggers).length > 0 ? cigTriggers : null,
    jobActionsByKind: Object.keys(jobKinds).length > 0 ? jobKinds : null,
    daily,
    quality: { approxEvents, untimedEvents },
    activeCommitments,
    activeProjects,
    recentEvents: inWindow.slice(-8).map((e) => ({
      id: e.id,
      date: e.date,
      time: e.time ?? null,
      type: e.type,
      summary: formatEventSummary(e),
    })),
  };
}

export function buildWorkSummary(
  rawEvents: FirestoreEventDoc[],
  projects: FirestoreProjectDoc[],
  days = 180,
  endDate = istToday(),
  projectFilter?: string | null,
): WorkSummaryResult {
  const clampedDays = Math.max(1, Math.min(365, days));
  const windowDays = dateRangeEnding(endDate, clampedDays);
  const start = windowDays[0];
  const end = windowDays[windowDays.length - 1];
  const filterKey = projectFilter?.trim().toLowerCase() || null;

  const sortedProjects = [...projects].sort((a, b) =>
    (b.updatedAt ?? '').localeCompare(a.updatedAt ?? ''),
  );
  const projectMap = new Map<string, FirestoreProjectDoc>();
  for (const p of sortedProjects) projectMap.set(p.id.toLowerCase(), p);

  const clean = effectiveEvents(rawEvents).filter(
    (e) => e.type === 'work' && e.date >= start && e.date <= end,
  );

  const buckets = new Map<string, WorkProjectBucket>();
  for (const p of sortedProjects) {
    if (filterKey && p.id.toLowerCase() !== filterKey) continue;
    buckets.set(p.id.toLowerCase(), {
      projectId: p.id,
      name: p.name,
      kind: p.kind,
      status: p.status,
      currentWork: p.currentWork ?? null,
      nextStep: p.nextStep ?? null,
      totalEntries: 0,
      byCategory: {},
      byMonth: {},
      entries: [],
    });
  }

  let totalWorkEntries = 0;
  for (let i = clean.length - 1; i >= 0; i--) {
    const e = clean[i];
    const rawKey = e.label?.trim() || 'unassigned';
    const key = rawKey.toLowerCase();
    if (filterKey && key !== filterKey) continue;
    totalWorkEntries++;

    let b = buckets.get(key);
    if (!b) {
      const meta = projectMap.get(key);
      b = {
        projectId: meta?.id ?? rawKey,
        name: meta?.name ?? rawKey,
        kind: meta?.kind ?? null,
        status: meta?.status ?? null,
        currentWork: meta?.currentWork ?? null,
        nextStep: meta?.nextStep ?? null,
        totalEntries: 0,
        byCategory: {},
        byMonth: {},
        entries: [],
      };
      buckets.set(key, b);
    }
    b.totalEntries++;
    const cat = e.category?.trim().toLowerCase() || 'uncategorized';
    b.byCategory[cat] = (b.byCategory[cat] ?? 0) + 1;
    const ym = e.date.slice(0, 7);
    b.byMonth[ym] = (b.byMonth[ym] ?? 0) + 1;
    b.entries.push({
      id: e.id,
      date: e.date,
      time: e.time ?? null,
      category: e.category ?? null,
      summary: e.note?.trim() || e.label?.trim() || 'Work',
      approx: Boolean(e.approx),
      source: e.source,
    });
  }

  const byProject = Array.from(buckets.values()).sort(
    (a, b) => b.totalEntries - a.totalEntries || a.name.localeCompare(b.name),
  );

  return {
    window: { start, end, days: windowDays.length },
    totalWorkEntries,
    projects: filterKey
      ? sortedProjects.filter((p) => p.id.toLowerCase() === filterKey)
      : sortedProjects,
    byProject,
  };
}
