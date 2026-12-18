import assert from 'node:assert/strict';
import test from 'node:test';
import {
  buildReviewMigrationPlan,
  reviewPlanToMarkdown,
  type SheetReviewRow,
} from './review_migration.ts';
import { handleMcpRpc, type TrackerBackend } from './mcp.ts';
import type {
  FirestoreEventDoc,
  FirestoreReviewDoc,
} from './firestore.ts';

test('buildReviewMigrationPlan normalizes levels, keeps text verbatim, and detects errors', () => {
  const rows: SheetReviewRow[] = [
    {
      _row: 2,
      Level: 'Weekly',
      'Period start': '2026-11-11',
      'Period end': '2026-11-15',
      'Created at': '2026-11-22',
      Numbers: 'Sample metrics line.',
      'What changed vs previous': 'First review.',
      Patterns: 'Sample pattern line.',
      'Previous change done?': 'N/A',
      'Did it help?': 'N/A',
      'One change for next period': 'Log study sessions.',
      'Check-in input': 'None (backfilled from data)',
      Notes: 'Partial week.',
    },
    {
      _row: 3,
      Level: 'Bi-weekly',
      'Period start': '2026-11-11',
      'Period end': '2026-11-22',
      'Created at': '2026-11-22',
      Numbers: '12 days sample.',
      'One change for next period': 'Keep weekly change.',
      'Check-in input': 'None',
    },
    {
      _row: 4,
      Level: 'Monthly',
      'Period start': '2026-11-11',
      'Period end': '2026-11-30',
      'Created at': '2026-12-02',
      Numbers: '20 days sample.',
      'One change for next period': 'Study floor.',
      'Check-in input': 'None',
    },
  ];

  const { calls, errors } = buildReviewMigrationPlan(rows);
  assert.deepEqual(errors, []);
  assert.equal(calls.length, 3);
  assert.equal(calls[0].id, 'weekly_2026-11-11_2026-11-15');
  assert.equal(calls[1].id, 'biweekly_2026-11-11_2026-11-22');
  assert.equal(calls[2].id, 'monthly_2026-11-11_2026-11-30');
  assert.equal(calls[0].migrated_from_sheet, true);
  assert.equal(calls[0].has_journal, false);
  assert.equal(calls[0].written_at, null);
  assert.equal(calls[0].sections[0].text, 'Sample metrics line.');

  const md = reviewPlanToMarkdown(calls, errors);
  assert.ok(md.includes('1 weekly, 1 biweekly, 1 monthly'));
  assert.ok(md.includes('migrated from sheet'));

  // Real timestamp preserved when Sheet cell contains a time component
  const { calls: withTs } = buildReviewMigrationPlan([
    {
      _row: 9,
      Level: 'Weekly',
      'Period start': '2026-12-14',
      'Period end': '2026-12-20',
      'Created at': '2026-12-21T08:15:00Z',
      Numbers: 'Sample.',
      'One change for next period': 'Keep steady.',
    },
  ]);
  assert.equal(withTs[0].written_at, '2026-12-21T08:15:00.000Z');
});

test('save_review executes migrated sheet calls idempotently', async () => {
  const reviews: FirestoreReviewDoc[] = [];
  const backend: TrackerBackend = {
    getUserProfile: async () => null,
    listEvents: async (): Promise<FirestoreEventDoc[]> => [],
    createEventsIdempotent: async () => ({ added: [], skipped: [] }),
    listCommitments: async () => [],
    saveCommitment: async () => {},
    listProjects: async () => [],
    saveProject: async () => {},
    listJournals: async () => [],
    saveJournal: async () => {},
    listReviews: async () => reviews,
    saveReview: async (_uid, r) => {
      const idx = reviews.findIndex((x) => x.id === r.id);
      if (idx >= 0) reviews[idx] = r;
      else reviews.push(r);
    },
    listProfileFacts: async () => [],
    saveProfileFact: async () => {},
    listPrinciples: async () => [],
    savePrinciple: async () => {},
    getProfileSummary: async () => null,
    saveProfileSummary: async () => {},
  };

  const { calls } = buildReviewMigrationPlan([
    {
      _row: 2,
      Level: 'Weekly',
      'Period start': '2026-11-11',
      'Period end': '2026-11-15',
      'Created at': '2026-11-22',
      Numbers: 'Sample.',
      'One change for next period': 'Log study.',
      'Check-in input': 'None',
    },
  ]);

  const t1 = new Date('2026-12-18T06:00:00.000Z');
  const t2 = new Date('2026-12-18T07:00:00.000Z');
  await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 1,
      method: 'tools/call',
      params: { name: 'save_review', arguments: calls[0] as unknown as Record<string, unknown> },
    },
    'u1',
    backend,
    t1,
  );
  await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 2,
      method: 'tools/call',
      params: { name: 'save_review', arguments: calls[0] as unknown as Record<string, unknown> },
    },
    'u1',
    backend,
    t2,
  );
  assert.equal(reviews.length, 1);
  assert.equal(reviews[0].migratedFromSheet, true);
  assert.equal(reviews[0].createdAt, t1.toISOString());
  assert.equal(reviews[0].editedAt, t2.toISOString());
});
