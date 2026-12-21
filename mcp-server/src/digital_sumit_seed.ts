import type {
  FirestoreCommitmentDoc,
  FirestoreProfileFactDoc,
  FirestoreProjectDoc,
  ProfileFactConfidence,
  ProfileFactKind,
  ProfileFactSection,
} from './firestore.ts';
import {
  FACT_CONFIDENCES,
  FACT_KINDS,
  FACT_SECTIONS,
  normalizeProposeFactArgs,
} from './reflect.ts';

export interface SeedFactCall {
  id: string;
  section: ProfileFactSection;
  text: string;
  kind: ProfileFactKind;
  confidence?: ProfileFactConfidence | null;
  note?: string | null;
  source: {
    type: 'yap' | 'review' | 'chat' | 'user';
    date: string;
    label?: string | null;
  };
  valid_from?: string;
}

export interface SeedCommitmentCall {
  seedKey: string;
  text: string;
  week_start: string;
  metric?: string | null;
  target_count?: number | null;
}

export interface SeedProjectCall {
  id: string;
  name: string;
  kind: 'office' | 'personal';
  status: 'active' | 'paused' | 'shipped';
  current_work?: string | null;
  next_step?: string | null;
  blockers?: string | null;
  links?: string | null;
}

export interface SeedSkippedItem {
  id: string;
  reason: string;
}

export interface DigitalSumitSeedInput {
  generatedFrom?: string;
  facts: SeedFactCall[];
  commitments?: SeedCommitmentCall[];
  projects?: SeedProjectCall[];
  excludedFromExport?: SeedSkippedItem[];
  openQuestions?: string[];
}

export interface DigitalSumitSeedPlan {
  generatedFrom: string;
  facts: SeedFactCall[];
  skippedExistingFacts: string[];
  commitments: SeedCommitmentCall[];
  skippedExistingCommitments: string[];
  projects: SeedProjectCall[];
  skippedExistingProjects: string[];
  excludedFromExport: SeedSkippedItem[];
  openQuestions: string[];
  errors: string[];
}

const PROJECT_ID_RE = /^[a-z0-9][a-z0-9_-]{0,63}$/;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export function buildDigitalSumitSeedPlan(
  input: DigitalSumitSeedInput,
  existing?: {
    existingFacts?: FirestoreProfileFactDoc[];
    existingCommitments?: FirestoreCommitmentDoc[];
    existingProjects?: FirestoreProjectDoc[];
    now?: Date;
  },
): DigitalSumitSeedPlan {
  const existingFacts = existing?.existingFacts ?? [];
  const existingCommitments = existing?.existingCommitments ?? [];
  const existingProjects = existing?.existingProjects ?? [];
  const now = existing?.now ?? new Date();

  const existingFactIds = new Set(existingFacts.map((f) => f.id));
  const existingFactKeys = new Set(
    existingFacts
      .filter((f) => f.status !== 'retired')
      .map((f) => `${f.section}:${f.text.trim().toLowerCase()}`),
  );

  const facts: SeedFactCall[] = [];
  const skippedExistingFacts: string[] = [];
  const errors: string[] = [];

  for (let i = 0; i < (input.facts ?? []).length; i++) {
    const item = input.facts[i];
    if (!item?.id) {
      errors.push(`facts[${i}]: id is required`);
      continue;
    }
    if (!FACT_SECTIONS.has(item.section)) {
      errors.push(`facts[${i}] (${item.id}): invalid section "${item.section}"`);
      continue;
    }
    if (!FACT_KINDS.has(item.kind)) {
      errors.push(`facts[${i}] (${item.id}): invalid kind "${item.kind}"`);
      continue;
    }
    if (item.confidence != null && !FACT_CONFIDENCES.has(item.confidence)) {
      errors.push(`facts[${i}] (${item.id}): invalid confidence "${item.confidence}"`);
      continue;
    }
    const normCheck = normalizeProposeFactArgs({ ...item }, [], now);
    if (normCheck.error || !normCheck.fact) {
      errors.push(`facts[${i}] (${item.id}): ${normCheck.error ?? 'invalid fact'}`);
      continue;
    }
    if (normCheck.fact.status !== 'proposed') {
      errors.push(`facts[${i}] (${item.id}): seed facts must start as proposed`);
      continue;
    }

    const key = `${item.section}:${item.text.trim().toLowerCase()}`;
    if (existingFactIds.has(item.id) || existingFactKeys.has(key)) {
      skippedExistingFacts.push(item.id);
    } else {
      facts.push(item);
    }
  }

  const activeCommitmentTexts = new Set(
    existingCommitments
      .filter((c) => c.status === 'active')
      .map((c) => c.text.trim().toLowerCase()),
  );
  const commitments: SeedCommitmentCall[] = [];
  const skippedExistingCommitments: string[] = [];
  for (let i = 0; i < (input.commitments ?? []).length; i++) {
    const c = input.commitments![i];
    if (!c?.seedKey || !c.text?.trim() || !DATE_RE.test(c.week_start ?? '')) {
      errors.push(`commitments[${i}]: seedKey, text, and yyyy-MM-dd week_start are required`);
      continue;
    }
    const norm = c.text.trim().toLowerCase();
    if (activeCommitmentTexts.has(norm)) {
      skippedExistingCommitments.push(c.seedKey);
    } else {
      commitments.push(c);
    }
  }

  const existingProjectIds = new Set(
    existingProjects.map((p) => p.id.toLowerCase()),
  );
  const projects: SeedProjectCall[] = [];
  const skippedExistingProjects: string[] = [];
  for (let i = 0; i < (input.projects ?? []).length; i++) {
    const p = input.projects![i];
    if (!p?.id || !PROJECT_ID_RE.test(p.id) || !p.name?.trim()) {
      errors.push(`projects[${i}]: valid slug id and name are required`);
      continue;
    }
    if (existingProjectIds.has(p.id.toLowerCase())) {
      skippedExistingProjects.push(p.id);
    } else {
      projects.push(p);
    }
  }

  return {
    generatedFrom: input.generatedFrom?.trim() || 'Digital Sumit Seed Input',
    facts,
    skippedExistingFacts,
    commitments,
    skippedExistingCommitments,
    projects,
    skippedExistingProjects,
    excludedFromExport: [...(input.excludedFromExport ?? [])],
    openQuestions: [...(input.openQuestions ?? [])],
    errors,
  };
}

export function digitalSumitSeedPlanToMarkdown(
  plan: DigitalSumitSeedPlan,
): string {
  const bySection: Record<string, number> = {};
  for (const f of plan.facts) {
    bySection[f.section] = (bySection[f.section] ?? 0) + 1;
  }
  const sectionSummary = Object.entries(bySection)
    .map(([k, v]) => `${v} ${k}`)
    .join(', ');

  const lines = [
    '# Digital Sumit Seed Dry-Run Plan',
    '',
    `Source: **${plan.generatedFrom}** · Errors: **${plan.errors.length}**`,
    `- Profile facts to propose (\`status="proposed"\`): **${plan.facts.length}** (${sectionSummary || 'none'}) · Skipped existing: **${plan.skippedExistingFacts.length}**`,
    `- Standing commitments to create: **${plan.commitments.length}** · Skipped existing: **${plan.skippedExistingCommitments.length}**`,
    `- Projects to register: **${plan.projects.length}** · Skipped existing: **${plan.skippedExistingProjects.length}**`,
    '',
  ];

  if (plan.errors.length > 0) {
    lines.push('## Errors', ...plan.errors.map((e) => `- ${e}`), '');
  }

  lines.push(
    '## 1. Profile Facts (staged as `proposed` — awaiting owner Yes/No in Guesses)',
    '',
    '| ID | Section | Kind | Conf. | Text | Note |',
    '| --- | --- | --- | --- | --- | --- |',
  );

  for (const f of plan.facts) {
    const safeText = f.text.replace(/\|/g, '\\|');
    const safeNote = (f.note ?? '—').replace(/\|/g, '\\|');
    lines.push(
      `| \`${f.id}\` | ${f.section} | ${f.kind} | ${f.confidence ?? '—'} | ${safeText} | ${safeNote} |`,
    );
  }

  lines.push(
    '',
    '## 2. Standing Commitments (`set_commitment`)',
    '',
    ...(plan.commitments.length
      ? plan.commitments.map(
          (c) =>
            `- **${c.seedKey}** (${c.week_start}${c.metric ? `, metric \`${c.metric}\`` : ''}${c.target_count != null ? `, target ${c.target_count}` : ''}): ${c.text}`,
        )
      : ['- None.']),
    '',
    '## 3. Projects (`upsert_project`)',
    '',
    ...(plan.projects.length
      ? [
          '| ID | Kind | Status | Name | Current work |',
          '| --- | --- | --- | --- | --- |',
          ...plan.projects.map(
            (p) =>
              `| \`${p.id}\` | ${p.kind} | ${p.status} | ${p.name.replace(/\|/g, '\\|')} | ${(p.current_work ?? '—').replace(/\|/g, '\\|')} |`,
          ),
        ]
      : ['- None.']),
    '',
  );

  if (plan.excludedFromExport.length > 0) {
    lines.push(
      '## 4. Excluded from Import (by design)',
      '',
      ...plan.excludedFromExport.map((e) => `- **${e.id}:** ${e.reason}`),
      '',
    );
  }

  if (plan.openQuestions.length > 0) {
    lines.push(
      '## 5. Open Questions Still Needing Confirmation',
      '',
      ...plan.openQuestions.map((q) => `- ${q}`),
      '',
    );
  }

  return lines.join('\n');
}
