/**
 * Migrate existing Google Sheet Reviews tab into Firestore `reviews` via save_review.
 *
 *   node scripts/migrate-reviews.ts plan <raw_reviews.json> <outDir>
 *     Pure: no network. Writes <outDir>/review_migration_plan.json and
 *     <outDir>/review_migration_review.md and prints a dry-run summary.
 *
 *   SA_MCP_TOKEN=sa_... node scripts/migrate-reviews.ts apply <plan.json> --yes [--limit N]
 *     Sends each save_review call via Authorization: Bearer to the live MCP server.
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  buildReviewMigrationPlan,
  reviewPlanToMarkdown,
  type SaveReviewCall,
  type SheetReviewRow,
} from '../src/review_migration.ts';

const DEFAULT_MCP_URL =
  'https://starting-again-mcp.starting-again.workers.dev/mcp';

function readSheetRows(path: string): SheetReviewRow[] {
  const parsed = JSON.parse(readFileSync(path, 'utf8')) as
    | SheetReviewRow[]
    | { tabs?: { Reviews?: SheetReviewRow[] }; Reviews?: SheetReviewRow[] };
  if (Array.isArray(parsed)) return parsed;
  return parsed.tabs?.Reviews ?? parsed.Reviews ?? [];
}

function plan(rawPath: string, outDir: string): number {
  const rows = readSheetRows(rawPath);
  const { calls, errors } = buildReviewMigrationPlan(rows);
  writeFileSync(
    join(outDir, 'review_migration_plan.json'),
    JSON.stringify(calls, null, 2),
  );
  writeFileSync(
    join(outDir, 'review_migration_review.md'),
    reviewPlanToMarkdown(calls, errors),
  );
  console.log(reviewPlanToMarkdown(calls, errors));
  return errors.length ? 1 : 0;
}

async function apply(planPath: string, args: string[]): Promise<number> {
  if (!args.includes('--yes')) {
    console.log(
      'Refusing to write: inspect the dry-run plan first and pass --yes to apply.',
    );
    return 1;
  }
  const token = process.env.SA_MCP_TOKEN;
  if (!token) {
    console.log('Set SA_MCP_TOKEN (an sa_... token from Settings).');
    return 1;
  }
  const url = process.env.MCP_URL ?? DEFAULT_MCP_URL;
  const limitAt = args.indexOf('--limit');
  const limit = limitAt >= 0 ? Number(args[limitAt + 1]) : Infinity;
  const calls = (
    JSON.parse(readFileSync(planPath, 'utf8')) as SaveReviewCall[]
  ).slice(0, limit);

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
        params: { name: 'save_review', arguments: call },
      }),
    });
    if (!res.ok) {
      console.log(
        `[${i + 1}/${calls.length}] ${call.id}: HTTP ${res.status}. Stopped.`,
      );
      return 1;
    }
    const body = (await res.json()) as {
      result?: { isError?: boolean; content?: Array<{ text: string }> };
      error?: { message: string };
    };
    const text = body.result?.content?.[0]?.text ?? body.error?.message ?? '';
    if (body.error || body.result?.isError) {
      console.log(`[${i + 1}/${calls.length}] ${call.id}: ${text}. Stopped.`);
      return 1;
    }
    console.log(`[${i + 1}/${calls.length}] ${call.id}: saved`);
  }
  console.log(`Done. ${calls.length} reviews saved.`);
  return 0;
}

const [cmd, ...rest] = process.argv.slice(2);
let code = 1;
if (cmd === 'plan' && rest.length >= 2) {
  code = plan(rest[0], rest[1]);
} else if (cmd === 'apply' && rest.length >= 1) {
  code = await apply(rest[0], rest.slice(1));
} else {
  console.log(
    'Usage: plan <raw_reviews.json> <outDir> | apply <plan.json> --yes [--limit N]',
  );
}
process.exit(code);
