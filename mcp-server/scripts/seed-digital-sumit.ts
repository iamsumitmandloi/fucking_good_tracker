/**
 * Seed Digital Sumit profile facts, standing commitments, and projects via MCP.
 *
 *   node scripts/seed-digital-sumit.ts plan <seed_input.json> <outDir>
 *     Pure offline dry-run: writes <outDir>/digital_sumit_import_plan.json and
 *     <outDir>/digital_sumit_import_review.md and prints the preview.
 *
 *   SA_MCP_TOKEN=sa_... node scripts/seed-digital-sumit.ts apply <plan.json> --yes [--limit N]
 *     Fetches live profile/projects/brief to stay idempotent, then writes via
 *     propose_profile_fact, set_commitment, and upsert_project.
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  buildDigitalSumitSeedPlan,
  digitalSumitSeedPlanToMarkdown,
  type DigitalSumitSeedInput,
  type DigitalSumitSeedPlan,
} from '../src/digital_sumit_seed.ts';
import type {
  FirestoreCommitmentDoc,
  FirestoreProfileFactDoc,
  FirestoreProjectDoc,
} from '../src/firestore.ts';

const DEFAULT_MCP_URL =
  'https://starting-again-mcp.starting-again.workers.dev/mcp';

async function callMcpTool(
  url: string,
  token: string,
  rpcId: number,
  name: string,
  argumentsObj: Record<string, unknown>,
): Promise<Record<string, unknown>> {
  const res = await fetch(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${token}`,
    },
    body: JSON.stringify({
      jsonrpc: '2.0',
      id: rpcId,
      method: 'tools/call',
      params: { name, arguments: argumentsObj },
    }),
  });
  if (!res.ok) {
    throw new Error(`${name}: HTTP ${res.status} ${await res.text()}`);
  }
  const body = (await res.json()) as {
    result?: { isError?: boolean; content?: Array<{ text: string }> };
    error?: { message: string };
  };
  const text = body.result?.content?.[0]?.text ?? body.error?.message ?? '';
  if (body.error || body.result?.isError) {
    throw new Error(`${name}: ${text}`);
  }
  return JSON.parse(text) as Record<string, unknown>;
}

function plan(inputPath: string, outDir: string): number {
  const rawInput = JSON.parse(
    readFileSync(inputPath, 'utf8'),
  ) as DigitalSumitSeedInput;
  const seedPlan = buildDigitalSumitSeedPlan(rawInput);
  const md = digitalSumitSeedPlanToMarkdown(seedPlan);
  writeFileSync(
    join(outDir, 'digital_sumit_import_plan.json'),
    JSON.stringify(seedPlan, null, 2),
  );
  writeFileSync(join(outDir, 'digital_sumit_import_review.md'), md);
  console.log(md);
  return seedPlan.errors.length ? 1 : 0;
}

async function apply(planPath: string, args: string[]): Promise<number> {
  if (!args.includes('--yes')) {
    console.log(
      'Refusing to write: inspect digital_sumit_import_review.md first and pass --yes to apply.',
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

  const rawPlan = JSON.parse(
    readFileSync(planPath, 'utf8'),
  ) as DigitalSumitSeedPlan;
  if (rawPlan.errors?.length) {
    console.log('Plan has validation errors; fix input and regenerate plan first.');
    return 1;
  }

  const [profileRes, briefRes, projectsRes] = await Promise.all([
    callMcpTool(url, token, 1, 'get_profile', {
      status: 'all',
      include_summary: false,
    }),
    callMcpTool(url, token, 2, 'get_brief', { days: 1 }),
    callMcpTool(url, token, 3, 'get_projects', {}),
  ]);

  const liveFacts = (profileRes.facts ?? []) as FirestoreProfileFactDoc[];
  const liveCommitments = (briefRes.activeCommitments ?? []) as FirestoreCommitmentDoc[];
  const liveProjects = (projectsRes.projects ?? []) as FirestoreProjectDoc[];

  const filtered = buildDigitalSumitSeedPlan(
    {
      generatedFrom: rawPlan.generatedFrom,
      facts: rawPlan.facts,
      commitments: rawPlan.commitments,
      projects: rawPlan.projects,
    },
    {
      existingFacts: liveFacts,
      existingCommitments: liveCommitments,
      existingProjects: liveProjects,
    },
  );

  const factsToWrite = filtered.facts.slice(0, limit);
  let rpcId = 10;
  for (const [i, fact] of factsToWrite.entries()) {
    await callMcpTool(url, token, rpcId++, 'propose_profile_fact', {
      id: fact.id,
      section: fact.section,
      text: fact.text,
      kind: fact.kind,
      ...(fact.confidence ? { confidence: fact.confidence } : {}),
      ...(fact.note ? { note: fact.note } : {}),
      source: fact.source,
      ...(fact.valid_from ? { valid_from: fact.valid_from } : {}),
    });
    console.log(`[fact ${i + 1}/${factsToWrite.length}] ${fact.id}: proposed`);
  }

  for (const c of filtered.commitments) {
    await callMcpTool(url, token, rpcId++, 'set_commitment', {
      text: c.text,
      week_start: c.week_start,
      ...(c.metric ? { metric: c.metric } : {}),
      ...(c.target_count != null ? { target_count: c.target_count } : {}),
    });
    console.log(`[commitment ${c.seedKey}] saved`);
  }

  if (filtered.projects.length > 0) {
    await callMcpTool(url, token, rpcId++, 'upsert_project', {
      projects: filtered.projects,
    });
    console.log(`[projects] upserted ${filtered.projects.length} projects`);
  } else {
    console.log('[projects] all already registered, skipped');
  }

  console.log(
    `Done. ${factsToWrite.length} proposed facts, ${filtered.commitments.length} commitments, ${filtered.projects.length} projects applied.`,
  );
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
    'Usage: plan <seed_input.json> <outDir> | apply <plan.json> --yes [--limit N]',
  );
}
process.exit(code);
