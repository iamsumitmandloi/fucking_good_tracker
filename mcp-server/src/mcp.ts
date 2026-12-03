import type {
  FirestoreCommitmentDoc,
  FirestoreEventDoc,
} from './firestore.ts';
import { buildBrief, formatEventSummary, istToday } from './stats.ts';

export const ALLOWED_TYPES = new Set([
  'sleep',
  'wake',
  'weight',
  'cigarette',
  'tea',
  'coffee',
  'water_ml',
  'meal',
  'snack',
  'supplement',
  'bus_board',
  'bus_arrive',
  'exercise',
  'steps',
  'work',
  'study',
  'spend',
  'energy',
  'mood',
  'activity',
  'note',
  'void',
  // Added 2026-12-02 (sheet parity + daily check-in)
  'drink',
  'commute',
  'cd',
  'screen_time',
  'job_action',
]);

/** Allowed values for the optional cigarette `trigger` field. */
export const CIG_TRIGGERS = new Set([
  'tea',
  'food',
  'stress',
  'bored',
  'social',
  'commute',
  'habit',
  'other',
]);

export interface TrackerBackend {
  listEvents(uid: string): Promise<FirestoreEventDoc[]>;
  createEventsIdempotent(
    uid: string,
    events: FirestoreEventDoc[],
  ): Promise<{ added: string[]; skipped: string[] }>;
  listCommitments(uid: string): Promise<FirestoreCommitmentDoc[]>;
  saveCommitment(uid: string, c: FirestoreCommitmentDoc): Promise<void>;
}

interface RawEventInput {
  id?: string;
  date?: string;
  time?: string | null;
  end_time?: string | null;
  endTime?: string | null;
  type?: string;
  qty?: number | null;
  unit?: string | null;
  label?: string | null;
  amount_inr?: number | null;
  amountInr?: number | null;
  category?: string | null;
  approx?: boolean;
  source?: string;
  note?: string | null;
  trigger?: string | null;
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const TIME_RE = /^\d{2}:\d{2}$/;

export function normalizeEventInput(
  raw: RawEventInput,
  requestId: string,
  index: number,
  nowIso: string,
): { event?: FirestoreEventDoc; error?: string } {
  const type = String(raw.type ?? '').trim();
  if (!ALLOWED_TYPES.has(type)) {
    return { error: `events[${index}]: unsupported type "${type}"` };
  }
  const date = String(raw.date ?? '').trim();
  if (!DATE_RE.test(date)) {
    return { error: `events[${index}]: date must be yyyy-MM-dd` };
  }
  const time = raw.time ? String(raw.time).trim() : null;
  if (time && !TIME_RE.test(time)) {
    return { error: `events[${index}]: time must be HH:mm` };
  }
  const endTimeRaw = raw.end_time ?? raw.endTime;
  const endTime = endTimeRaw ? String(endTimeRaw).trim() : null;
  if (endTime && !TIME_RE.test(endTime)) {
    return { error: `events[${index}]: end_time must be HH:mm` };
  }
  const amount = raw.amount_inr ?? raw.amountInr ?? null;
  if (amount !== null && type !== 'spend') {
    return {
      error: `events[${index}]: amount_inr is only allowed on spend events (separate consumption and payment into two rows)`,
    };
  }
  const triggerRaw = raw.trigger ? String(raw.trigger).trim().toLowerCase() : null;
  if (triggerRaw && type !== 'cigarette') {
    return { error: `events[${index}]: trigger is only allowed on cigarette events` };
  }
  if (triggerRaw && !CIG_TRIGGERS.has(triggerRaw)) {
    return {
      error: `events[${index}]: trigger must be one of ${Array.from(CIG_TRIGGERS).join(', ')}`,
    };
  }
  const safeReq = requestId.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 64);
  const id = raw.id?.trim() || `mcp_${safeReq}_${index}`;
  return {
    event: {
      id,
      date,
      time,
      endTime,
      type,
      qty: typeof raw.qty === 'number' ? raw.qty : null,
      unit: raw.unit ?? null,
      label: raw.label ?? null,
      amountInr: typeof amount === 'number' ? amount : null,
      category: raw.category ?? null,
      approx: Boolean(raw.approx),
      source: (raw.source ?? 'mcp').slice(0, 64) || 'mcp',
      note: raw.note ?? null,
      ...(triggerRaw ? { trigger: triggerRaw } : {}),
      requestId,
      createdAt: nowIso,
    },
  };
}

const TOOLS = [
  {
    name: 'log_events',
    description:
      'Log one or more structured events from the user conversation. Separate activity and spend rows (amount_inr only on spend). Plans are never events. Missing fields stay null; mark guesses approx=true. Types: drink (non-tea/coffee drinks), commute (label=mode, e.g. rapido_car/bus/auto; pair with a spend row category=transport), cd (private; qty=1, no label), screen_time (qty=minutes, label=app), job_action (label=applied/called/interview/followup/offer, note=company). One-off or bill spends use category one_off or bills so they stay out of daily burn.',
    inputSchema: {
      type: 'object',
      required: ['request_id', 'events'],
      properties: {
        request_id: {
          type: 'string',
          description: 'Unique idempotency key for this batch so retries never duplicate.',
        },
        events: {
          type: 'array',
          minItems: 1,
          maxItems: 50,
          items: {
            type: 'object',
            required: ['date', 'type'],
            properties: {
              id: { type: 'string' },
              date: { type: 'string', description: 'yyyy-MM-dd (IST)' },
              time: { type: ['string', 'null'], description: 'HH:mm (IST)' },
              end_time: { type: ['string', 'null'], description: 'HH:mm (IST)' },
              type: { type: 'string', enum: Array.from(ALLOWED_TYPES) },
              qty: { type: ['number', 'null'] },
              unit: { type: ['string', 'null'] },
              label: { type: ['string', 'null'] },
              amount_inr: {
                type: ['number', 'null'],
                description: 'Only on type="spend"',
              },
              category: { type: ['string', 'null'] },
              approx: { type: 'boolean' },
              source: { type: 'string' },
              note: { type: ['string', 'null'] },
              trigger: {
                type: ['string', 'null'],
                enum: [...Array.from(CIG_TRIGGERS), null],
                description: 'Only on type="cigarette": what set it off',
              },
            },
          },
        },
      },
    },
  },
  {
    name: 'fix_event',
    description:
      'Void an erroneous event by id and optionally replace it in one append-only step.',
    inputSchema: {
      type: 'object',
      required: ['request_id', 'target_id'],
      properties: {
        request_id: { type: 'string' },
        target_id: { type: 'string', description: 'ID of event to void' },
        reason: { type: 'string' },
        replacement: {
          type: 'object',
          description: 'Optional replacement event object (same schema as log_events item)',
        },
      },
    },
  },
  {
    name: 'get_brief',
    description:
      'Get compact pre-aggregated tracker stats, missing dates, quality flags, active weekly commitment, and last 8 events. Always prefer this over reading raw logs.',
    inputSchema: {
      type: 'object',
      properties: {
        days: { type: 'integer', minimum: 1, maximum: 31, default: 7 },
        end_date: { type: 'string', description: 'yyyy-MM-dd (IST), defaults to today' },
      },
    },
  },
  {
    name: 'set_commitment',
    description: 'Set or update the user active weekly commitment / focus.',
    inputSchema: {
      type: 'object',
      required: ['text'],
      properties: {
        text: { type: 'string' },
        metric: { type: 'string' },
        target_count: { type: 'number' },
        week_start: { type: 'string', description: 'yyyy-MM-dd (IST)' },
      },
    },
  },
];

export interface JsonRpcRequest {
  jsonrpc?: string;
  id?: string | number | null;
  method?: string;
  params?: Record<string, unknown>;
}

export async function handleMcpRpc(
  req: JsonRpcRequest,
  uid: string,
  backend: TrackerBackend,
  now = new Date(),
): Promise<Record<string, unknown> | null> {
  const id = req.id ?? null;
  const method = req.method ?? '';

  if (method === 'notifications/initialized') {
    return null;
  }

  if (method === 'ping') {
    return { jsonrpc: '2.0', id, result: {} };
  }

  if (method === 'initialize') {
    return {
      jsonrpc: '2.0',
      id,
      result: {
        protocolVersion: '2025-03-26',
        capabilities: { tools: { listChanged: false }, prompts: { listChanged: false } },
        serverInfo: { name: 'starting-again-mcp', version: '1.0.0' },
        instructions:
          'Starting Again rules: (1) Separate consumption and payment into two rows; amount_inr ONLY on type="spend". (2) Buying a pack != consuming. (3) Never log future plans. (4) Missing is never 0; use approx=true for estimates. (5) Use fix_event to void+replace. (6) Use get_brief for low-token summaries.',
      },
    };
  }

  if (method === 'tools/list') {
    return { jsonrpc: '2.0', id, result: { tools: TOOLS } };
  }

  if (method === 'prompts/list') {
    return {
      jsonrpc: '2.0',
      id,
      result: {
        prompts: [
          {
            name: 'log_this_chat',
            description: 'Extract real events from this chat, preview, then log via log_events.',
          },
          {
            name: 'weekly_review',
            description: 'Fetch get_brief and deliver an honest weekly review with receipts.',
          },
        ],
      },
    };
  }

  if (method === 'prompts/get') {
    const name = String(req.params?.name ?? '');
    const text =
      name === 'weekly_review'
        ? 'Call get_brief(days=7), highlight patterns, call out missing_dates honestly without guilt, review activeCommitment progress, and propose one optional change via set_commitment.'
        : 'Scan our conversation for events that actually happened to the user (skip plans/hypotheticals). Preview 1 line per entry. After confirmation, call log_events with a unique request_id.';
    return {
      jsonrpc: '2.0',
      id,
      result: {
        messages: [{ role: 'user', content: { type: 'text', text } }],
      },
    };
  }

  if (method === 'tools/call') {
    const toolName = String(req.params?.name ?? '');
    const args = (req.params?.arguments ?? {}) as Record<string, unknown>;
    const nowIso = now.toISOString();

    try {
      if (toolName === 'log_events') {
        const requestId = String(args.request_id ?? '').trim();
        const rawList = Array.isArray(args.events) ? args.events : [];
        if (!requestId || rawList.length === 0) {
          return toolError(id, 'request_id and non-empty events[] are required.');
        }
        const normalized: FirestoreEventDoc[] = [];
        for (let i = 0; i < rawList.length; i++) {
          const { event, error } = normalizeEventInput(
            rawList[i] as RawEventInput,
            requestId,
            i,
            nowIso,
          );
          if (error || !event) return toolError(id, error ?? 'Invalid event');
          normalized.push(event);
        }
        const res = await backend.createEventsIdempotent(uid, normalized);
        const receipt = normalized.map((e) => ({
          id: e.id,
          date: e.date,
          time: e.time ?? null,
          type: e.type,
          summary: formatEventSummary(e),
          status: res.added.includes(e.id) ? 'added' : 'duplicate_skipped',
        }));
        return toolOk(id, { added: res.added.length, skipped: res.skipped.length, receipt });
      }

      if (toolName === 'fix_event') {
        const requestId = String(args.request_id ?? '').trim();
        const targetId = String(args.target_id ?? '').trim();
        if (!requestId || !targetId) {
          return toolError(id, 'request_id and target_id are required.');
        }
        const today = istToday(now);
        const voidDoc: FirestoreEventDoc = {
          id: `void_${requestId.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 64)}`,
          date: today,
          time: null,
          endTime: null,
          type: 'void',
          qty: null,
          unit: null,
          label: targetId,
          amountInr: null,
          category: null,
          approx: false,
          source: 'mcp',
          note: args.reason ? String(args.reason) : 'Corrected via fix_event',
          requestId,
          createdAt: nowIso,
        };
        const toWrite: FirestoreEventDoc[] = [voidDoc];
        if (args.replacement && typeof args.replacement === 'object') {
          const { event, error } = normalizeEventInput(
            args.replacement as RawEventInput,
            requestId,
            0,
            nowIso,
          );
          if (error || !event) return toolError(id, error ?? 'Invalid replacement');
          toWrite.push(event);
        }
        const res = await backend.createEventsIdempotent(uid, toWrite);
        return toolOk(id, { voided: targetId, added: res.added, skipped: res.skipped });
      }

      if (toolName === 'get_brief') {
        const days = typeof args.days === 'number' ? args.days : 7;
        const endDate =
          typeof args.end_date === 'string' && DATE_RE.test(args.end_date)
            ? args.end_date
            : istToday(now);
        const [events, commitments] = await Promise.all([
          backend.listEvents(uid),
          backend.listCommitments(uid),
        ]);
        const brief = buildBrief(events, commitments, days, endDate);
        return toolOk(id, brief);
      }

      if (toolName === 'set_commitment') {
        const text = String(args.text ?? '').trim();
        if (!text) return toolError(id, 'text is required.');
        const weekStart =
          typeof args.week_start === 'string' && DATE_RE.test(args.week_start)
            ? args.week_start
            : istToday(now);
        const doc: FirestoreCommitmentDoc = {
          id: `week_${weekStart}`,
          weekStart,
          text: text.slice(0, 500),
          metric: args.metric ? String(args.metric).slice(0, 64) : null,
          targetCount:
            typeof args.target_count === 'number' ? args.target_count : null,
          status: 'active',
          createdAt: nowIso,
          updatedAt: nowIso,
        };
        await backend.saveCommitment(uid, doc);
        return toolOk(id, { saved: doc });
      }

      return toolError(id, `Unknown tool: ${toolName}`);
    } catch (err) {
      return toolError(
        id,
        err instanceof Error ? err.message : 'Unexpected server error',
      );
    }
  }

  return {
    jsonrpc: '2.0',
    id,
    error: { code: -32601, message: `Method not found: ${method}` },
  };
}

function toolOk(id: string | number | null, data: unknown): Record<string, unknown> {
  return {
    jsonrpc: '2.0',
    id,
    result: {
      content: [{ type: 'text', text: JSON.stringify(data) }],
    },
  };
}

function toolError(id: string | number | null, message: string): Record<string, unknown> {
  return {
    jsonrpc: '2.0',
    id,
    result: {
      isError: true,
      content: [{ type: 'text', text: message }],
    },
  };
}
