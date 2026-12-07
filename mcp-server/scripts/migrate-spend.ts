/**
 * Spend system migration (DECISIONS.md #77). Two steps, run from mcp-server/:
 *
 *   node scripts/migrate-spend.ts plan <events.json> <overrides.json> <outDir>
 *     Pure: no network. Writes <outDir>/spend_migration_plan.json (fix_event calls) and
 *     <outDir>/spend_migration_review.md (table for the owner). Exit 1 if there are errors.
 *
 *   SA_MCP_TOKEN=sa_... node scripts/migrate-spend.ts apply <plan.json> --yes [--limit N]
 *     Sends each fix_event call to the live MCP server, one at a time, and stops at the first
 *     error. Retrying is safe: request ids are fixed, so done rows come back as skipped.
 *     Needs the worker with `replacements` support deployed first. MCP_URL overrides the endpoint.
 *     The token is read from the environment and never printed.
 *
 * events.json: a JSON array of events (Firestore field names or the app's JSON export).
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import type { FirestoreEventDoc } from '../src/firestore.ts';
import {
  buildMigrationPlan,
  planToMarkdown,
  type FixCall,
  type Override,
} from '../src/spend_migration.ts';

const DEFAULT_MCP_URL = 'https://starting-again-mcp.starting-again.workers.dev/mcp';

function readEvents(path: string): FirestoreEventDoc[] {
  const raw = JSON.parse(readFileSync(path, 'utf8')) as Array<Record<string, unknown>>;
  return raw.map((r) => ({
    ...(r as unknown as FirestoreEventDoc),
    endTime: (r.endTime ?? r.end_time ?? null) as string | null,
    amountInr: (r.amountInr ?? r.amount_inr ?? null) as number | null,
    approx: Boolean(r.approx),
    source: String(r.source ?? 'app'),
  }));
}

function plan(eventsPath: string, overridesPath: string, outDir: string): number {
  const events = readEvents(eventsPath);
  const overrides = JSON.parse(readFileSync(overridesPath, 'utf8')) as Record<string, Override>;
  delete (overrides as Record<string, unknown>)['$comment'];
  const { calls, lines, errors } = buildMigrationPlan(events, overrides, new Date().toISOString());
  writeFileSync(join(outDir, 'spend_migration_plan.json'), JSON.stringify(calls, null, 2));
  writeFileSync(join(outDir, 'spend_migration_review.md'), planToMarkdown(lines, errors));
  const review = lines.filter((l) => l.how === 'review').length;
  console.log(
    `spend rows ${lines.length} | calls ${calls.length} | need a decision ${review} | errors ${errors.length}`,
  );
  for (const e of errors) console.log(`  error: ${e}`);
  return errors.length ? 1 : 0;
}

async function apply(planPath: string, args: string[]): Promise<number> {
  if (!args.includes('--yes')) {
    console.log('Refusing to write: add --yes after the owner has approved the plan.');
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
  const calls = (JSON.parse(readFileSync(planPath, 'utf8')) as FixCall[]).slice(0, limit);

  let added = 0;
  let skipped = 0;
  for (const [i, call] of calls.entries()) {
    const res = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
      body: JSON.stringify({
        jsonrpc: '2.0',
        id: i + 1,
        method: 'tools/call',
        params: { name: 'fix_event', arguments: call },
      }),
    });
    if (!res.ok) {
      console.log(`[${i + 1}/${calls.length}] ${call.target_id}: HTTP ${res.status}. Stopped.`);
      return 1;
    }
    const body = (await res.json()) as {
      result?: { isError?: boolean; content?: Array<{ text: string }> };
      error?: { message: string };
    };
    const text = body.result?.content?.[0]?.text ?? body.error?.message ?? '';
    if (body.error || body.result?.isError) {
      console.log(`[${i + 1}/${calls.length}] ${call.target_id}: ${text}. Stopped.`);
      return 1;
    }
    const out = JSON.parse(text) as { added: string[]; skipped: string[] };
    added += out.added.length;
    skipped += out.skipped.length;
    console.log(
      `[${i + 1}/${calls.length}] ${call.target_id}: added ${out.added.length}, skipped ${out.skipped.length}`,
    );
  }
  console.log(`Done. ${calls.length} calls, ${added} rows added, ${skipped} already there.`);
  return 0;
}

const [cmd, ...rest] = process.argv.slice(2);
let code = 1;
if (cmd === 'plan' && rest.length >= 3) code = plan(rest[0], rest[1], rest[2]);
else if (cmd === 'apply' && rest.length >= 1) code = await apply(rest[0], rest.slice(1));
else console.log('Usage: plan <events.json> <overrides.json> <outDir> | apply <plan.json> --yes [--limit N]');
process.exit(code);
