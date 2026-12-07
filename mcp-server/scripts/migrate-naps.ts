/**
 * Nap migration (DECISIONS.md #63, #84). Two steps, run from mcp-server/:
 *
 *   node scripts/migrate-naps.ts plan <events.json> <outDir> [--enrich <fallback.json>] [--overrides <overrides.json>]
 *     Pure: no network. Writes <outDir>/nap_migration_plan.json (fix_event calls) and
 *     <outDir>/nap_migration_review.md (candidate list for owner review).
 *
 *   SA_MCP_TOKEN=sa_... node scripts/migrate-naps.ts apply <plan.json> --yes [--limit N]
 *     Sends each fix_event call to the live MCP server and stops at the first error.
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import type { FirestoreEventDoc } from '../src/firestore.ts';
import {
  buildNapMigrationPlan,
  napPlanToMarkdown,
  type NapFixCall,
  type NapOverride,
} from '../src/nap_migration.ts';

const DEFAULT_MCP_URL =
  'https://starting-again-mcp.starting-again.workers.dev/mcp';

function readEvents(path: string): FirestoreEventDoc[] {
  const parsed = JSON.parse(readFileSync(path, 'utf8')) as
    | Array<Record<string, unknown>>
    | { events?: Array<Record<string, unknown>> };
  const raw = Array.isArray(parsed) ? parsed : (parsed.events ?? []);
  return raw.map((r) => ({
    ...(r as unknown as FirestoreEventDoc),
    endTime: (r.endTime ?? r.end_time ?? null) as string | null,
    amountInr: (r.amountInr ?? r.amount_inr ?? null) as number | null,
    approx: Boolean(r.approx),
    source: String(r.source ?? 'app'),
  }));
}

function flagValue(args: string[], flag: string): string | null {
  const idx = args.indexOf(flag);
  return idx >= 0 && idx + 1 < args.length ? args[idx + 1] : null;
}

function plan(eventsPath: string, outDir: string, rest: string[]): number {
  const events = readEvents(eventsPath);
  const enrichPath = flagValue(rest, '--enrich');
  const overridesPath = flagValue(rest, '--overrides');
  const fallbackEvents = enrichPath ? readEvents(enrichPath) : undefined;
  const overrides = overridesPath
    ? (JSON.parse(readFileSync(overridesPath, 'utf8')) as Record<
        string,
        NapOverride
      >)
    : undefined;

  const { sleepsScanned, calls, candidates, errors } = buildNapMigrationPlan(
    events,
    new Date().toISOString(),
    { fallbackEvents, overrides },
  );
  writeFileSync(
    join(outDir, 'nap_migration_plan.json'),
    JSON.stringify(calls, null, 2),
  );
  writeFileSync(
    join(outDir, 'nap_migration_review.md'),
    napPlanToMarkdown(sleepsScanned, candidates, errors),
  );
  console.log(
    `sleeps scanned ${sleepsScanned} | candidates ${candidates.length} | calls ${calls.length} | errors ${errors.length}`,
  );
  for (const c of candidates) {
    const warn = c.missingFields.length
      ? ` [missing in export: ${c.missingFields.join(', ')}]`
      : '';
    console.log(
      `  - ${c.id} (${c.date} ${c.time ?? '?'}->${c.endTime ?? '?'}, ${c.qty ?? '?'}h) | ${c.label ?? '—'} [${c.why}]${warn}`,
    );
  }
  for (const e of errors) console.log(`  error: ${e}`);
  return errors.length ? 1 : 0;
}

async function apply(planPath: string, args: string[]): Promise<number> {
  if (!args.includes('--yes')) {
    console.log(
      'Refusing to write: add --yes after the owner has approved the candidate list.',
    );
    return 1;
  }
  const token = process.env.SA_MCP_TOKEN;
  if (!token) {
    console.log('Set SA_MCP_TOKEN (an sa_... token from the app Settings).');
    return 1;
  }
  const url = process.env.MCP_URL ?? DEFAULT_MCP_URL;
  const limitAt = args.indexOf('--limit');
  const limit = limitAt >= 0 ? Number(args[limitAt + 1]) : Infinity;
  const calls = (JSON.parse(readFileSync(planPath, 'utf8')) as NapFixCall[]).slice(
    0,
    limit,
  );

  let added = 0;
  let skipped = 0;
  for (const [i, call] of calls.entries()) {
    const res = await fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        jsonrpc: '2.0',
        id: i + 1,
        method: 'tools/call',
        params: { name: 'fix_event', arguments: call },
      }),
    });
    if (!res.ok) {
      console.log(
        `[${i + 1}/${calls.length}] ${call.target_id}: HTTP ${res.status}. Stopped.`,
      );
      return 1;
    }
    const body = (await res.json()) as {
      result?: { isError?: boolean; content?: Array<{ text: string }> };
      error?: { message: string };
    };
    const text = body.result?.content?.[0]?.text ?? body.error?.message ?? '';
    if (body.error || body.result?.isError) {
      console.log(
        `[${i + 1}/${calls.length}] ${call.target_id}: ${text}. Stopped.`,
      );
      return 1;
    }
    const out = JSON.parse(text) as { added: string[]; skipped: string[] };
    added += out.added.length;
    skipped += out.skipped.length;
    console.log(
      `[${i + 1}/${calls.length}] ${call.target_id}: added ${out.added.length}, skipped ${out.skipped.length}`,
    );
  }
  console.log(
    `Done. ${calls.length} calls, ${added} rows added, ${skipped} already there.`,
  );
  return 0;
}

const [cmd, ...rest] = process.argv.slice(2);
let code = 1;
if (cmd === 'plan' && rest.length >= 2) {
  code = plan(rest[0], rest[1], rest.slice(2));
} else if (cmd === 'apply' && rest.length >= 1) {
  code = await apply(rest[0], rest.slice(1));
} else {
  console.log(
    'Usage: plan <events.json> <outDir> [--enrich <fallback.json>] [--overrides <overrides.json>] | apply <plan.json> --yes [--limit N]',
  );
}
process.exit(code);
