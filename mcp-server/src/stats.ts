import type { FirestoreCommitmentDoc, FirestoreEventDoc } from './firestore.ts';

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
    stepsAvg: number | null;
    studyMinutes: number | null;
  };
  quality: {
    approxEvents: number;
    untimedEvents: number;
  };
  activeCommitment: FirestoreCommitmentDoc | null;
  recentEvents: Array<{
    id: string;
    date: string;
    time: string | null;
    type: string;
    summary: string;
  }>;
}

export function formatEventSummary(e: FirestoreEventDoc): string {
  if (e.type === 'spend') {
    const amt = e.amountInr != null ? `₹${e.amountInr}` : 'spend';
    return `${amt}${e.category ? ` (${e.category})` : ''}${e.label ? ` · ${e.label}` : ''}`;
  }
  if (e.type === 'sleep') {
    const h = e.qty != null ? `${e.qty}h` : 'sleep';
    return `${e.approx ? '~' : ''}${h} (${e.time ?? '?'} → ${e.endTime ?? '?'})`;
  }
  const qtyPart = e.qty != null ? `${e.qty}${e.unit ? ` ${e.unit}` : ''}` : '';
  return [qtyPart, e.label ?? e.type].filter(Boolean).join(' · ');
}

export function buildBrief(
  rawEvents: FirestoreEventDoc[],
  commitments: FirestoreCommitmentDoc[],
  days = 7,
  endDate = istToday(),
): BriefSummary {
  const clean = effectiveEvents(rawEvents);
  const windowDays = dateRangeEnding(endDate, Math.max(1, Math.min(30, days)));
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
  let sleepTotal = 0;
  let sleepNights = 0;
  let studyMin = 0;
  let hasStudy = false;
  let approxEvents = 0;
  let untimedEvents = 0;
  const maxStepsByDay = new Map<string, number>();

  for (const e of inWindow) {
    if (e.approx) approxEvents++;
    if (!e.time) untimedEvents++;
    switch (e.type) {
      case 'cigarette':
        hasCigs = true;
        cigs += e.qty ?? 1;
        break;
      case 'tea':
        hasTea = true;
        tea += e.qty ?? 1;
        break;
      case 'spend':
        if (e.amountInr != null) {
          if (e.category === 'bills' || e.category === 'one_off') {
            hasExcludedSpend = true;
            excludedSpend += e.amountInr;
          } else {
            hasDaySpend = true;
            daySpend += e.amountInr;
          }
        }
        break;
      case 'sleep':
        if (e.qty != null) {
          sleepTotal += e.qty;
          sleepNights++;
        }
        break;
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
  const activeCommitment =
    commitments
      .filter((c) => c.status === 'active')
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt))[0] ?? null;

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
      stepsAvg:
        stepsVals.length > 0
          ? Math.round(
              stepsVals.reduce((a, b) => a + b, 0) / stepsVals.length,
            )
          : null,
      studyMinutes: hasStudy ? Math.round(studyMin) : null,
    },
    quality: { approxEvents, untimedEvents },
    activeCommitment,
    recentEvents: inWindow.slice(-8).map((e) => ({
      id: e.id,
      date: e.date,
      time: e.time ?? null,
      type: e.type,
      summary: formatEventSummary(e),
    })),
  };
}
