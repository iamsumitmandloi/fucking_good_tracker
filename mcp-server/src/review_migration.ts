import type { ReviewLevel, ReviewSection } from './firestore.ts';

export interface SheetReviewRow {
  _row?: number;
  Level?: string;
  'Period start'?: string;
  'Period end'?: string;
  'Created at'?: string;
  Numbers?: string;
  'What changed vs previous'?: string;
  Patterns?: string;
  'Previous change done?'?: string;
  'Did it help?'?: string;
  'One change for next period'?: string;
  'Check-in input'?: string;
  Notes?: string;
}

export interface SaveReviewCall {
  id: string;
  level: ReviewLevel;
  period_start: string;
  period_end: string;
  written_at: string | null;
  written_by: string;
  body: string;
  sections: ReviewSection[];
  one_thing: string;
  has_journal: boolean;
  migrated_from_sheet: boolean;
  inputs: {
    event_count: number;
    journal_ids: string[];
    lower_review_ids: string[];
    note: string;
  };
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const REAL_TIMESTAMP_RE = /^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}/;

function clean(v: unknown): string {
  return v === null || v === undefined ? '' : String(v).trim();
}

function normalizeLevel(raw: string): ReviewLevel | null {
  const key = raw.trim().toLowerCase().replace(/[\s-]+/g, '');
  switch (key) {
    case 'daily':
    case 'weekly':
    case 'biweekly':
    case 'monthly':
    case 'quarterly':
    case 'halfyearly':
    case 'yearly':
      return key;
    default:
      return null;
  }
}

export function buildReviewMigrationPlan(rows: SheetReviewRow[]): {
  calls: SaveReviewCall[];
  errors: string[];
} {
  const calls: SaveReviewCall[] = [];
  const errors: string[] = [];

  for (let i = 0; i < rows.length; i++) {
    const r = rows[i];
    const rowLabel = r._row ? `row ${r._row}` : `index ${i}`;
    const level = normalizeLevel(clean(r.Level));
    const periodStart = clean(r['Period start']);
    const periodEnd = clean(r['Period end']);
    const createdAt = clean(r['Created at']);
    const oneThing = clean(r['One change for next period']);

    if (!level) {
      errors.push(`${rowLabel}: unsupported level "${clean(r.Level)}"`);
      continue;
    }
    if (!DATE_RE.test(periodStart) || !DATE_RE.test(periodEnd)) {
      errors.push(`${rowLabel}: invalid period dates "${periodStart}".."${periodEnd}"`);
      continue;
    }
    if (!oneThing) {
      errors.push(`${rowLabel}: missing "One change for next period"`);
      continue;
    }

    const sectionPairs: Array<[string, string]> = [
      ['NUMBERS', clean(r.Numbers)],
      ['WHAT CHANGED VS PREVIOUS', clean(r['What changed vs previous'])],
      ['PATTERNS', clean(r.Patterns)],
      ['PREVIOUS CHANGE DONE?', clean(r['Previous change done?'])],
      ['DID IT HELP?', clean(r['Did it help?'])],
      ['CHECK-IN INPUT', clean(r['Check-in input'])],
      ['NOTES', clean(r.Notes)],
    ];
    const sections: ReviewSection[] = sectionPairs
      .filter(([, text]) => text.length > 0)
      .map(([label, text]) => ({ label, text }));

    const body = sections.map((s) => `${s.label}\n${s.text}`).join('\n\n');
    const writtenAt = REAL_TIMESTAMP_RE.test(createdAt)
      ? new Date(createdAt).toISOString()
      : null;
    const checkInLower = clean(r['Check-in input']).toLowerCase();
    const hasJournal =
      checkInLower.length > 0 && !checkInLower.startsWith('none');

    calls.push({
      id: `${level}_${periodStart}_${periodEnd}`,
      level,
      period_start: periodStart,
      period_end: periodEnd,
      written_at: writtenAt,
      written_by: 'sheet_migration',
      body,
      sections,
      one_thing: oneThing,
      has_journal: hasJournal,
      migrated_from_sheet: true,
      inputs: {
        event_count: 0,
        journal_ids: [],
        lower_review_ids: [],
        note: `Moved from the Reviews tab of the Google Sheet (${rowLabel}, created ${createdAt || periodEnd}).`,
      },
    });
  }

  return { calls, errors };
}

export function reviewPlanToMarkdown(
  calls: SaveReviewCall[],
  errors: string[],
): string {
  const counts: Record<string, number> = {};
  for (const c of calls) {
    counts[c.level] = (counts[c.level] ?? 0) + 1;
  }
  const summary = Object.entries(counts)
    .map(([k, v]) => `${v} ${k}`)
    .join(', ');
  const lines = [
    '# Review Migration Dry-Run Plan',
    '',
    `Total: **${calls.length}** reviews (${summary || 'none'}) · Errors: **${errors.length}**`,
    '',
  ];
  if (errors.length > 0) {
    lines.push('## Errors', ...errors.map((e) => `- ${e}`), '');
  }
  lines.push(
    '| ID | Level | Period | Written at | Sections | One thing |',
    '| --- | --- | --- | --- | --- | --- |',
  );
  for (const c of calls) {
    const safeOne = c.one_thing.replace(/\|/g, '\\|');
    const writtenCol = c.written_at ? c.written_at.slice(0, 10) : 'migrated from sheet';
    lines.push(
      `| \`${c.id}\` | ${c.level} | ${c.period_start} → ${c.period_end} | ${writtenCol} | ${c.sections.length} | ${safeOne} |`,
    );
  }
  lines.push('');
  return lines.join('\n');
}
