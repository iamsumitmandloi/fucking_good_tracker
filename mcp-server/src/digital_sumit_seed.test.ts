import assert from 'node:assert/strict';
import test from 'node:test';
import {
  buildDigitalSumitSeedPlan,
  digitalSumitSeedPlanToMarkdown,
  type DigitalSumitSeedInput,
} from './digital_sumit_seed.ts';

const SAMPLE_INPUT: DigitalSumitSeedInput = {
  generatedFrom: 'Synthetic Test Seed',
  facts: [
    {
      id: 'seed_1',
      section: 'goals',
      text: 'Ship clean release by Friday',
      kind: 'stated',
      confidence: 'high',
      note: 'Target milestone',
      source: { type: 'chat', date: '2026-12-20', label: 'notes' },
      valid_from: '2026-12-20',
    },
    {
      id: 'seed_2',
      section: 'preferences',
      text: 'Concise action-first feedback',
      kind: 'stated',
      confidence: 'medium',
      source: { type: 'user', date: '2026-12-20' },
    },
    {
      id: 'seed_3',
      section: 'career',
      text: 'Senior mobile engineer',
      kind: 'inferred',
      confidence: 'high',
      source: { type: 'chat', date: '2026-12-20' },
    },
  ],
  commitments: [
    {
      seedKey: 'c1',
      text: '15 min daily review',
      week_start: '2026-12-20',
      metric: 'study',
      target_count: 15,
    },
  ],
  projects: [
    {
      id: 'sample_app',
      name: 'Sample App',
      kind: 'personal',
      status: 'active',
      current_work: 'Testing seed planner',
      next_step: 'Verify dry run',
    },
    {
      id: 'work_proj',
      name: 'Work Project',
      kind: 'office',
      status: 'shipped',
      current_work: 'Delivered release',
    },
  ],
  excludedFromExport: [{ id: 'x1', reason: 'Volatile metric skipped' }],
  openQuestions: ['Q1: Sample confirmation question?'],
};

test('buildDigitalSumitSeedPlan validates seed items and formats markdown preview', () => {
  const plan = buildDigitalSumitSeedPlan(SAMPLE_INPUT);
  assert.equal(plan.errors.length, 0);
  assert.equal(plan.facts.length, 3);
  assert.equal(plan.commitments.length, 1);
  assert.equal(plan.projects.length, 2);

  const md = digitalSumitSeedPlanToMarkdown(plan);
  assert.ok(md.includes('Digital Sumit Seed Dry-Run Plan'));
  assert.ok(md.includes('status="proposed"'));
  assert.ok(md.includes('seed_1'));
  assert.ok(md.includes('sample_app'));
  assert.ok(md.includes('Q1: Sample confirmation question?'));
});

test('buildDigitalSumitSeedPlan skips existing facts, commitments, and projects idempotently', () => {
  const plan = buildDigitalSumitSeedPlan(SAMPLE_INPUT, {
    existingFacts: [
      {
        id: 'seed_1',
        section: 'goals',
        text: 'Ship clean release by Friday',
        kind: 'stated',
        status: 'confirmed',
        source: { type: 'chat', date: '2026-12-20' },
        createdAt: '2026-12-20T06:00:00.000Z',
        evidence: [],
        timesSeen: 1,
      },
      {
        id: 'other_id',
        section: 'preferences',
        text: '  CONCISE ACTION-FIRST FEEDBACK ',
        kind: 'stated',
        status: 'proposed',
        source: { type: 'user', date: '2026-12-20' },
        createdAt: '2026-12-20T06:00:00.000Z',
        evidence: [],
        timesSeen: 1,
      },
    ],
    existingCommitments: [
      {
        id: 'c_existing',
        weekStart: '2026-12-20',
        text: '15 min daily review',
        status: 'active',
        createdAt: '2026-12-20T06:00:00.000Z',
      },
    ],
    existingProjects: [
      {
        id: 'sample_app',
        name: 'Sample App',
        kind: 'personal',
        status: 'active',
        createdAt: '2026-12-09T06:00:00.000Z',
        updatedAt: '2026-12-20T06:00:00.000Z',
      },
    ],
  });

  assert.equal(plan.errors.length, 0);
  assert.deepEqual(plan.skippedExistingFacts, ['seed_1', 'seed_2']);
  assert.deepEqual(
    plan.facts.map((f) => f.id),
    ['seed_3'],
  );
  assert.equal(plan.commitments.length, 0);
  assert.deepEqual(plan.skippedExistingCommitments, ['c1']);
  assert.deepEqual(
    plan.projects.map((p) => p.id),
    ['work_proj'],
  );
  assert.deepEqual(plan.skippedExistingProjects, ['sample_app']);
});

test('buildDigitalSumitSeedPlan reports invalid sections, confidences, and slugs without throwing', () => {
  const plan = buildDigitalSumitSeedPlan({
    facts: [
      {
        id: 'bad_sec',
        section: 'unknown' as never,
        text: 'Bad section',
        kind: 'stated',
        source: { type: 'chat', date: '2026-12-20' },
      },
      {
        id: 'bad_conf',
        section: 'goals',
        text: 'Bad conf',
        kind: 'stated',
        confidence: 'certain' as never,
        source: { type: 'chat', date: '2026-12-20' },
      },
    ],
    projects: [
      {
        id: 'Bad Slug!',
        name: 'Bad',
        kind: 'personal',
        status: 'active',
      },
    ],
  });

  assert.equal(plan.facts.length, 0);
  assert.equal(plan.projects.length, 0);
  assert.equal(plan.errors.length, 3);
});
