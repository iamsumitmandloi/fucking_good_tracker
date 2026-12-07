import assert from 'node:assert/strict';
import test from 'node:test';
import type { FirestoreEventDoc } from './firestore.ts';
import {
  buildNapMigrationPlan,
  isNapCandidate,
  napPlanToMarkdown,
} from './nap_migration.ts';

const NOW = '2026-12-07T13:00:00.000Z';

const sleep = (
  id: string,
  date: string,
  extra: Partial<FirestoreEventDoc> = {},
): FirestoreEventDoc => ({
  id,
  date,
  type: 'sleep',
  approx: true,
  source: 'voice',
  ...extra,
});

test('isNapCandidate detects naps and ignores overnight sleep', () => {
  assert.equal(
    isNapCandidate(
      sleep('sleep-20261206', '2026-12-06', {
        time: '23:30',
        endTime: '07:00',
        label: 'Sleep (Sat night)',
      }),
    ),
    null,
  );
  assert.equal(
    isNapCandidate(
      sleep('sleep-20261207', '2026-12-07', {
        time: '02:00',
        label: 'Sleep (Sun night)',
      }),
    ),
    null,
  );
  assert.equal(
    isNapCandidate(
      sleep('sleep-20261206-nap', '2026-12-06', {
        time: '17:00',
        endTime: '18:30',
        label: 'Afternoon nap',
      }),
    ),
    'id mentions nap',
  );
  assert.equal(
    isNapCandidate(
      sleep('s1', '2026-12-04', {
        time: null,
        label: 'Afternoon nap',
      }),
    ),
    'label/note indicates daytime nap',
  );
  assert.equal(
    isNapCandidate(
      sleep('s2', '2026-12-05', {
        time: '14:15',
        label: 'Fell asleep on couch',
      }),
    ),
    'daytime start (14:15)',
  );
});

test('buildNapMigrationPlan voids candidates, preserves/enriches fields, skips voided', () => {
  const events: FirestoreEventDoc[] = [
    sleep('sleep-night', '2026-12-06', {
      time: '01:00',
      endTime: '08:00',
      qty: 7,
      label: 'Overnight sleep',
    }),
    sleep('sleep-20261201-nap', '2026-12-01', {
      time: '08:30',
      label: 'Went back to sleep after waking',
    }),
    sleep('sleep-20261206-nap', '2026-12-06', {
      time: '17:00',
      endTime: '18:30',
      qty: 1.5,
      unit: 'h',
      label: 'Afternoon nap',
    }),
    sleep('sleep-voided-nap', '2026-12-03', {
      time: '15:00',
      label: 'Afternoon nap',
    }),
    {
      id: 'void-1',
      date: '2026-12-03',
      type: 'void',
      label: 'sleep-voided-nap',
      approx: false,
      source: 'mcp',
    },
  ];
  const fallback = [
    sleep('sleep-20261201-nap', '2026-12-01', {
      time: '08:30',
      endTime: '11:00',
      qty: 2.5,
      unit: 'h',
    }),
  ];

  const plan = buildNapMigrationPlan(events, NOW, { fallbackEvents: fallback });
  assert.equal(plan.errors.length, 0);
  assert.equal(plan.sleepsScanned, 3);
  assert.equal(plan.calls.length, 2);

  const first = plan.calls[0];
  assert.equal(first.target_id, 'sleep-20261201-nap');
  assert.equal(first.replacement.type, 'nap');
  assert.equal(first.replacement.end_time, '11:00');
  assert.equal(first.replacement.qty, 2.5);
  assert.equal(plan.candidates[0].enrichedFromFallback, true);
  assert.deepEqual(plan.candidates[0].missingFields, []);

  const second = plan.calls[1];
  assert.equal(second.target_id, 'sleep-20261206-nap');
  assert.equal(second.replacement.type, 'nap');
  assert.equal(second.replacement.end_time, '18:30');
  assert.equal(second.replacement.qty, 1.5);

  const md = napPlanToMarkdown(plan.sleepsScanned, plan.candidates, plan.errors);
  assert.match(md, /sleep-20261201-nap/);
  assert.match(md, /sleep-20261206-nap/);
  assert.doesNotMatch(md, /sleep-night/);
  assert.doesNotMatch(md, /sleep-voided-nap/);
});
