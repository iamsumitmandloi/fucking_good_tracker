import type { FirestoreEventDoc } from './firestore.ts';

export interface CommuteLeg {
  start: string;
  end: string | null;
  mode: string;
  open: boolean;
  point: boolean;
}

export interface CommuteTrip {
  start: string;
  end: string;
  minutes: number;
  open: boolean;
  direction: 'office' | 'home' | null;
  waitMin: number;
  legs: CommuteLeg[];
}

export interface CommuteDay {
  minutes: number | null;
  partial: boolean;
  trips: CommuteTrip[];
}

const tripGapMinutes = 120;
// A same-minute ride follows the bus arrival, even if logged first.
const types = ['depart', 'bus_board', 'bus_arrive', 'commute', 'reach'];
export function isCommuteEvent(e: FirestoreEventDoc): boolean {
  return types.includes(e.type);
}

function minutesOf(time?: string | null): number | null {
  const match = /^(\d{1,2}):(\d{2})(?::\d{2})?$/.exec(time?.trim() ?? '');
  if (!match) return null;
  const h = Number(match[1]);
  const m = Number(match[2]);
  return m < 60 && h * 60 + m <= 1440 ? h * 60 + m : null;
}

function hhmm(min: number): string {
  const two = (n: number) => String(n).padStart(2, '0');
  return two(Math.floor(min / 60) % 24) + ':' + two(min % 60);
}

interface Row { event: FirestoreEventDoc; start: number }
interface Leg extends Row { end: number | null; point: boolean; mode: string }

function timedRows(events: FirestoreEventDoc[]): Row[] {
  const rows: Row[] = [];
  for (const event of events) {
    if (!isCommuteEvent(event)) continue;
    const start = minutesOf(event.time);
    if (start != null) rows.push({ event, start });
  }
  return rows.sort((a, b) =>
    a.start - b.start || types.indexOf(a.event.type) - types.indexOf(b.event.type));
}

function legsOn(rows: Row[]): Leg[] {
  const legs: Leg[] = [];
  let bus: Leg | undefined;
  for (const row of rows) {
    const { event, start } = row;
    switch (event.type) {
      case 'bus_board':
        bus = { ...row, mode: 'bus', end: null, point: false };
        legs.push(bus);
        break;
      case 'bus_arrive':
        if (bus) bus.end = start;
        else legs.push({ ...row, mode: 'bus', end: start, point: true });
        bus = undefined;
        break;
      case 'commute': {
        const drop = minutesOf(event.endTime);
        const end = drop == null ? null : start + (drop - start % 1440 + 1440) % 1440;
        legs.push({ ...row, mode: event.label ?? 'commute', end, point: false });
        break;
      }
      case 'depart':
      case 'reach':
        bus = undefined;
        legs.push({ ...row, mode: event.type, end: start, point: true });
        break;
    }
  }
  return legs;
}

function openTail(leg: Leg): boolean {
  return leg.end == null || leg.event.type === 'depart';
}

function trip(group: Leg[]): CommuteTrip {
  const last = group[group.length - 1];
  const start = group[0].start;
  const end = last.end ?? last.start;
  const place = last.event.type === 'reach' ? last.event.label?.trim().toLowerCase() : null;
  const riding = group.reduce((sum, l) => sum + ((l.end ?? l.start) - l.start), 0);
  return {
    start: hhmm(start),
    end: hhmm(end),
    minutes: end - start,
    open: openTail(last),
    direction: place === 'office' ? 'office' : place === 'flat' || place === 'home' ? 'home' : null,
    waitMin: end - start - riding,
    legs: group.map(l => ({
      start: hhmm(l.start), end: l.end == null ? null : hhmm(l.end),
      mode: l.mode, open: l.end == null, point: l.point,
    })),
  };
}

// Consume only the local sorted copy of tomorrow's rows, never the raw events.
function resolveDay(today: Row[], next: Row[]) {
  let legs = legsOn(today);
  if (legs.length && openTail(legs[legs.length - 1])) {
    let used = 0;
    for (const row of next) {
      if (row.start >= 240 || row.event.type === 'depart') break;
      used++;
      if (row.event.type === 'reach') break;
    }
    if (used) {
      const overnight = next.splice(0, used).map(r => ({ ...r, start: r.start + 1440 }));
      legs = legsOn([...today, ...overnight]);
    }
  }

  const groups: Leg[][] = [];
  for (const leg of legs) {
    const prev = groups.at(-1)?.at(-1);
    if (!prev || leg.event.type === 'depart' || prev.event.type === 'reach' ||
        (leg.start < 1440 && leg.start - (prev.end ?? prev.start) > tripGapMinutes)) {
      groups.push([]);
    }
    groups[groups.length - 1].push(leg);
  }
  // All trips count, including any extra outing on an office day.
  const trips = groups.map(trip);
  const minutes = trips.reduce((sum, t) => sum + t.minutes, 0);
  const day = { minutes: minutes || null, partial: trips.some(t => t.open), trips };
  const office = legs.some(l => l.event.type === 'bus_board' || isOfficeSignal(l.event));
  return { day, office };
}

export function commuteDay(dayEvents: FirestoreEventDoc[], nextDayEvents: FirestoreEventDoc[] = []): CommuteDay {
  return resolveDay(timedRows(dayEvents), timedRows(nextDayEvents)).day;
}

export function commuteTrips(dayEvents: FirestoreEventDoc[], nextDayEvents?: FirestoreEventDoc[]): CommuteTrip[] {
  return commuteDay(dayEvents, nextDayEvents).trips;
}

function isOfficeSignal(e: FirestoreEventDoc): boolean {
  return e.type === 'commute' ||
    ((e.type === 'depart' || e.type === 'reach') && e.label?.trim().toLowerCase() === 'office') ||
    (e.type === 'spend' && e.amountInr != null && e.purpose === 'office' &&
      e.category?.startsWith('transport.') === true);
}

/** Resolve carryover before slicing the requested window. */
export function commutesByDate(clean: FirestoreEventDoc[]) {
  const byDate = new Map<string, FirestoreEventDoc[]>();
  const officeDates = new Set<string>();
  for (const e of clean) {
    if (e.type === 'spend' || (isCommuteEvent(e) && minutesOf(e.time) == null)) {
      if (isOfficeSignal(e)) officeDates.add(e.date);
      continue;
    }
    if (!isCommuteEvent(e)) continue;
    const list = byDate.get(e.date) ?? [];
    list.push(e);
    byDate.set(e.date, list);
  }
  const timed = new Map([...byDate].map(([date, events]) => [date, timedRows(events)]));
  const result = new Map<string, CommuteDay & { office: boolean }>();
  for (const date of [...timed.keys()].sort()) {
    const [y, m, d] = date.split('-').map(Number);
    const tomorrow = new Date(Date.UTC(y, m - 1, d + 1)).toISOString().slice(0, 10);
    const { day, office } = resolveDay(timed.get(date)!, timed.get(tomorrow) ?? []);
    result.set(date, { ...day, office: office || officeDates.has(date) });
  }
  return result;
}
