import type { FirestoreEventDoc } from './firestore.ts';
import { normalizeEventInput } from './mcp.ts';
import { effectiveEvents } from './stats.ts';

/**
 * One-time migration moving daytime naps stored as `sleep` into `type: "nap"`
 * (DECISIONS.md #63, #84). Every matched row becomes one `fix_event` call: void
 * the old `sleep` row and write an identical `nap` replacement.
 */

export interface NapFixCall {
  request_id: string;
  target_id: string;
  reason: string;
  replacement: Record<string, unknown>;
}

export interface NapCandidate {
  id: string;
  date: string;
  time: string | null;
  endTime: string | null;
  qty: number | null;
  unit: string | null;
  label: string | null;
  note: string | null;
  why: string;
  enrichedFromFallback: boolean;
  missingFields: string[];
}

export type NapOverride = Partial<
  Pick<FirestoreEventDoc, 'date' | 'time' | 'endTime' | 'qty' | 'unit' | 'label' | 'note' | 'approx'>
> & {
  skip?: boolean;
};

function minutesOf(t: string | null | undefined): number | null {
  if (!t) return null;
  const m = /^(\d{1,2}):(\d{2})$/.exec(t.trim());
  return m ? Number(m[1]) * 60 + Number(m[2]) : null;
}

/** Returns the match reason when an effective `sleep` event looks like a daytime nap. */
export function isNapCandidate(e: FirestoreEventDoc): string | null {
  if (e.type !== 'sleep') return null;
  const id = e.id.toLowerCase();
  if (id.includes('nap')) return 'id mentions nap';
  const text = `${e.label ?? ''} ${e.note ?? ''}`;
  if (/\bnap\b|went back to sleep|daytime sleep/i.test(text)) {
    return 'label/note indicates daytime nap';
  }
  const m = minutesOf(e.time);
  if (m != null && m >= 360 && m < 1200 && !/overnight/i.test(e.label ?? '')) {
    return `daytime start (${e.time})`;
  }
  return null;
}

export function buildNapMigrationPlan(
  rawEvents: FirestoreEventDoc[],
  nowIso: string,
  options: {
    fallbackEvents?: FirestoreEventDoc[];
    overrides?: Record<string, NapOverride>;
  } = {},
): {
  sleepsScanned: number;
  calls: NapFixCall[];
  candidates: NapCandidate[];
  errors: string[];
} {
  const eff = effectiveEvents(rawEvents);
  const sleeps = eff.filter((e) => e.type === 'sleep');
  const fallbackById = new Map(
    (options.fallbackEvents ?? []).map((e) => [e.id, e]),
  );
  const overrides = options.overrides ?? {};

  const calls: NapFixCall[] = [];
  const candidates: NapCandidate[] = [];
  const errors: string[] = [];

  for (const e of sleeps) {
    const why = isNapCandidate(e);
    if (!why) continue;
    const ov = overrides[e.id];
    if (ov?.skip) continue;

    const fb = fallbackById.get(e.id);
    const endTime = ov?.endTime ?? e.endTime ?? fb?.endTime ?? null;
    const qty = ov?.qty ?? e.qty ?? fb?.qty ?? null;
    const unit = ov?.unit ?? e.unit ?? fb?.unit ?? null;
    const time = ov?.time !== undefined ? ov.time : (e.time ?? fb?.time ?? null);
    const date = ov?.date ?? e.date;
    const label = ov?.label !== undefined ? ov.label : (e.label ?? fb?.label ?? null);
    const note = ov?.note !== undefined ? ov.note : (e.note ?? fb?.note ?? null);
    const approx = ov?.approx ?? Boolean(e.approx);

    const enrichedFromFallback = Boolean(
      fb &&
        ((e.endTime == null && fb.endTime != null) ||
          (e.qty == null && fb.qty != null) ||
          (e.unit == null && fb.unit != null)),
    );
    const missingFields: string[] = [];
    if (endTime == null) missingFields.push('endTime');
    if (qty == null) missingFields.push('qty');

    const requestId = `nap-mig-${e.id}`.slice(0, 64);
    const replacement: Record<string, unknown> = {
      id: `${e.id}-m`,
      date,
      time,
      end_time: endTime,
      type: 'nap',
      qty,
      unit: unit ?? (qty != null ? 'h' : null),
      label,
      approx,
      source: e.source,
      note,
    };

    const { error } = normalizeEventInput(
      replacement as Parameters<typeof normalizeEventInput>[0],
      requestId,
      0,
      nowIso,
    );
    if (error) {
      errors.push(`${e.id}: ${error}`);
      continue;
    }

    calls.push({
      request_id: requestId,
      target_id: e.id,
      reason: 'Separate daytime nap from night sleep (type=nap, #63)',
      replacement,
    });
    candidates.push({
      id: e.id,
      date,
      time,
      endTime,
      qty,
      unit,
      label,
      note,
      why,
      enrichedFromFallback,
      missingFields,
    });
  }

  for (const id of Object.keys(overrides)) {
    if (!sleeps.some((e) => e.id === id)) {
      errors.push(`override ${id}: no such live sleep row`);
    }
  }

  return { sleepsScanned: sleeps.length, calls, candidates, errors };
}

export function napPlanToMarkdown(
  sleepsScanned: number,
  candidates: NapCandidate[],
  errors: string[],
): string {
  const cell = (s: unknown) =>
    String(s ?? '—').replace(/\|/g, '/').replace(/\n/g, ' ');
  const incomplete = candidates.filter((c) => c.missingFields.length > 0);
  const out: string[] = [
    '# Nap migration dry run (review before apply)',
    '',
    `Effective sleep rows scanned: ${sleepsScanned}. Nap candidates: ${candidates.length}. Errors: ${errors.length}.`,
    '',
  ];
  if (errors.length) {
    out.push('## Errors', '', ...errors.map((e) => `- ${e}`), '');
  }
  if (incomplete.length) {
    out.push(
      '## Warning: fields missing from this JSON export',
      '',
      'Before running `apply`, verify or re-export full Settings JSON so live `endTime`/`qty` fields are not dropped:',
      '',
      ...incomplete.map(
        (c) => `- \`${c.id}\` (${c.date}): missing ${c.missingFields.join(', ')}`,
      ),
      '',
    );
  }
  out.push(
    '## Candidates (`sleep` → `nap`)',
    '',
    '| id | date | time | endTime | qty | label | note | match |',
    '| --- | --- | --- | --- | --- | --- | --- | --- |',
  );
  for (const c of candidates) {
    out.push(
      `| \`${c.id}\` | ${c.date} | ${cell(c.time)} | ${cell(c.endTime)} | ${cell(c.qty)} | ${cell(c.label)} | ${cell(c.note)} | ${cell(c.why)} |`,
    );
  }
  return `${out.join('\n')}\n`;
}
