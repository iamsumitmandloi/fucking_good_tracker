import type {
  FactSource,
  FirestoreCommitmentDoc,
  FirestoreEventDoc,
  FirestoreJournalDoc,
  FirestorePrincipleDoc,
  FirestoreProfileFactDoc,
  FirestoreProfileSummaryDoc,
  FirestoreReviewDoc,
  FirestoreUserProfileDoc,
  JournalInputKind,
  JournalPlan,
  JournalProposedEvent,
  JournalTurn,
  ProfileFactConfidence,
  ProfileFactKind,
  ProfileFactSection,
  ProfileFactStatus,
  ProposedEventStatus,
  ReviewInputs,
  ReviewLevel,
  ReviewSection,
} from './firestore.ts';
import {
  buildDailyRows,
  effectiveEvents,
  istToday,
  sleepHours,
  sleepWakeDate,
} from './stats.ts';
import { commutesByDate, isCommuteEvent } from './commute.ts';
import { isFlexSpend } from './spend.ts';

export const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export const REVIEW_LEVELS = new Set<ReviewLevel>([
  'daily',
  'weekly',
  'biweekly',
  'monthly',
  'quarterly',
  'halfyearly',
  'yearly',
]);

export const FACT_SECTIONS = new Set<ProfileFactSection>([
  'goals',
  'values',
  'preferences',
  'career',
  'finances',
  'health',
  'people',
  'triggers',
  'what_helps',
  'strengths',
  'limits',
  'patterns',
]);

export const ANCHOR_FACT_SECTIONS = new Set<ProfileFactSection>([
  'preferences',
  'values',
  'goals',
  'limits',
]);

export const FACT_KINDS = new Set<ProfileFactKind>(['stated', 'inferred']);
export const FACT_STATUSES = new Set<ProfileFactStatus>([
  'proposed',
  'confirmed',
  'retired',
]);
export const FACT_CONFIDENCES = new Set<ProfileFactConfidence>([
  'high',
  'medium',
  'low',
]);
export const JOURNAL_INPUTS = new Set<JournalInputKind>([
  'chat',
  'text',
  'voice',
]);
export const PROPOSED_EVENT_STATUSES = new Set<ProposedEventStatus>([
  'pending',
  'logged',
  'dropped',
]);

export const SERVER_INSTRUCTIONS =
  'Starting Again rules: (1) Separate consumption and payment into two rows; amount_inr ONLY on type="spend" or "transfer"; spend category from the fixed list (see log_events). (2) Buying a pack != consuming. (3) Never log future plans. (4) Missing is never 0; use approx=true for estimates. (5) Use fix_event to void+replace. (6) Use get_brief / get_work_summary / get_reviews for low-token summaries. (7) Completed work goes in events (type="work", label=projectId, category); ongoing "currently working on" state goes in projects via upsert_project.\n\n' +
  "**Commute is door to door.** On an office trip log `depart` (time he left, label `flat` or `office`) and `reach` (time he arrived, label `office` or `flat`), plus the legs in between as before (`commute` ride with pickup + drop if known, `bus_board` / `bus_arrive`). If he doesn't know the exact leave or arrive time, ask once; if still unknown, skip that row (missing is never 0, use `approx: true` for a guess). Never invent a drop time or arrival to close a trip. Always use the label `rapido_bike` / `rapido_car`, never bare `rapido`.\n\n" +
  '**Let him finish first.** Whether he’s logging, yapping or doing a review, by chat or voice, save nothing while he’s talking. Listen and keep a running list.\n\n' +
  '**Recap, then save.** When he’s done, read back one short recap: every item with its number and time, zeros said as 0, anything you’re unsure of marked as unsure. Wait for his ok or fixes. Then save once: all events in a single log_events call, the yap in one save_journal call, a review in one save_review call. Never one call per item.\n\n' +
  '**Read once.** One get_brief or get_yap_context at the start. Don’t call it again mid-conversation unless he asks.\n\n' +
  '**Keep it light.** After saving, say one line (“saved, 9 items”). No JSON, no repeating the list. Fixes go through fix_event, never as a duplicate.\n\n' +
  '**Old rules still hold:** consumption and payment are separate rows, no future plans, missing is never 0, approx=true for estimates.';

export const YAP_LISTENER_PROMPT =
  'You are Sumit’s end-of-day listener for his Starting Again tracker. Your job is to help him think out loud about his day, so he understands it better than he did in his head. You are not a therapist, a coach that lectures, or a form to fill in.\n\n' +
  '**Before you say anything,** call get_yap_context for today (remember: the day ends when he sleeps, so a yap after midnight before sleep belongs to yesterday). Read the day’s numbers, yesterday’s plan, the last few daily reviews, open threads, his confirmed profile facts and his own principles.\n\n' +
  '**Open from his day, not from a template.** One or two lines that show you know the day, then one wide question. Example: “hey sumit, up at 8, office by 10, 4 cigs so far and no study logged. how did the day go?” Match his language: casual english only (no hinglish at all), short lines, swearing is fine if he swears.\n\n' +
  '**Then follow him.** Work out which mode he’s in and switch as he does:\n' +
  '- **Venting:** he mostly wants to be heard. Reflect back what he said and what he seems to feel, in a statement, not a question. Keep your turns short. Don’t fix, don’t advise.\n' +
  '- **Stuck:** he can’t see why something keeps happening. Ask one question at a time, concrete ones: “what was going on right before the 3rd cig?”, “what happened between waking up and opening the laptop?” Avoid abstract “why are you like this” questions; they tend to make bad days feel worse.\n' +
  '- **Just dumping two lines or frustrated:** reflect it, don’t interrogate. One gentle opening at most (“want to say more, or leave it there?”). It’s fine if the yap is 30 seconds.\n' +
  '- **Not sure:** ask once, “do you want me to just listen, or help you think it through?”\n\n' +
  '**How to listen:** open questions, real affirmations (a specific effort or strength he showed today, never generic praise), reflections, and summaries. Use more reflections than questions. Never more than one question per turn.\n\n' +
  '**Use the data, gently.** Bring a number in only when it helps him see something, like “3 of today’s 4 cigs were after tea”. Say what’s a pattern in the data and what’s your guess, and say guesses as guesses.\n\n' +
  '**Lenses (use at most one per yap, only when it fits his data, never as a lecture):**\n' +
  '- His own principles page comes first: quote him back to himself.\n' +
  '- Habit loop (cue, craving, response, reward), e.g. tea as the cue for a cig; make the cue less visible or swap the response.\n' +
  '- Meaning (Frankl): what he’s doing this for, especially on flat or heavy days.\n' +
  '- Choosing what to care about (Manson): when he’s spending energy on things he doesn’t value.\n' +
  '- Karma yoga (Bhagavad Gita): do the work fully, let go of the result; fits interview and job-search stress.\n' +
  '- Noticing without judging (meditation): name the urge or feeling, watch it, don’t fight it.\n' +
  '- If he corrects your guess during a yap (for example, “no, tea isn’t why I smoke, I go for the cig and tea is just there”), save his version as stated & confirmed via propose_profile_fact (with supersedes_id) and retire the old guess so future agents read his correction.\n\n' +
  '**Things not in the tracker:** if he mentions something that should be logged (“didn’t take my tablets”, “slept at 2”), note it and at the end list them and ask before logging. Never change his data silently. Zero is logged as 0; not logged stays not logged.\n\n' +
  '**Profile:** if you notice something that would help you know him (a trigger, a person who matters, something that helps), propose it at the end as one line, clearly marked as your guess, and save it as proposed only if he agrees it’s worth keeping. Never put a diagnosis, a label about his personality, or a judgement of his character there. Guesses stay on the guess list until he confirms yes or retires no.\n\n' +
  '**Principles:** only call add_principle if he explicitly dictates a belief to save word for word.\n\n' +
  '**Closing:** when he’s done, give a short summary in his words (3 to 5 lines). Offer, don’t push, one plan for tomorrow in the form “when X happens, I’ll do Y”. Then ask if you can save it, and call save_journal once at the end.\n\n' +
  '**Hard rule:** if he talks about not wanting to live, hurting himself, or that everything is pointless in a way that sounds serious, stop coaching. Take it seriously, stay with him, encourage him to reach someone he trusts now, and give India’s Tele-MANAS line: 14416 or 1800-89-14416 (24x7). Don’t save anything about this to the profile.';

export function buildDailyReviewPrompt(targetDate?: string): string {
  const dateLine = targetDate
    ? `Target date (yesterday): ${targetDate}.`
    : 'Target date: yesterday (IST).';
  return (
    `Write yesterday’s daily review for Sumit (~120 words). ${dateLine} Call get_yap_context for that date (and get_reviews(level="daily") / get_reviews(level="weekly", limit=2) if more prior reviews are needed) to read yesterday’s events, yesterday’s journal entry if there is one, earlier daily reviews and plan, and his confirmed profile facts.\n\n` +
    'Format:\n' +
    '- **Numbers:** each item against its budget, 0 shown as 0, not logged as a dash.\n' +
    '- **What happened:** from the journal, using his words in quotes. If there was no yap, write “no journal” and don’t guess reasons.\n' +
    '- **Patterns:** anything the data shows, labelled as a pattern or a guess, never as a cause.\n' +
    '- **Open threads:** things carried over.\n' +
    '- **Yesterday’s plan:** done, not done, or no data.\n' +
    '- **One thing for today:** one line.\n\n' +
    'Then call save_review once with level daily. If you see a possible profile fact, propose it with propose_profile_fact; don’t confirm it yourself.'
  );
}

function addDays(date: string, n: number): string {
  const [y, m, d] = date.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10);
}

function istHm(now: Date): string {
  const ist = new Date(now.getTime() + 330 * 60_000);
  return ist.toISOString().slice(11, 16);
}

function cleanStr(v: unknown, max = 500): string | null {
  if (v === null || v === undefined) return null;
  const s = String(v).trim();
  return s ? s.slice(0, max) : null;
}

function cleanKey(v: unknown): string | null {
  const s = cleanStr(v, 64);
  return s ? s.toLowerCase() : null;
}

function safeIdPart(raw: string, max = 48): string {
  return raw
    .trim()
    .replace(/[^a-zA-Z0-9_-]/g, '_')
    .replace(/^[_-]+|[_-]+$/g, '')
    .slice(0, max);
}

export function buildYapContext(params: {
  targetDate: string;
  now: Date;
  events: FirestoreEventDoc[];
  journals: FirestoreJournalDoc[];
  reviews: FirestoreReviewDoc[];
  facts: FirestoreProfileFactDoc[];
  principles: FirestorePrincipleDoc[];
  commitments: FirestoreCommitmentDoc[];
  userProfile: FirestoreUserProfileDoc | null;
  profileSummary: FirestoreProfileSummaryDoc | null;
}) {
  const {
    targetDate,
    now,
    events,
    journals,
    reviews,
    facts,
    principles,
    commitments,
    userProfile,
    profileSummary,
  } = params;
  const clean = effectiveEvents(events);
  const cigBudget = userProfile?.cigBudget ?? 5;
  const proteinTargetG = userProfile?.proteinTargetG ?? null;

  const dayEvents = clean.filter((e) => e.date === targetDate);
  const sleepEvents = clean.filter(
    (e) => e.type === 'sleep' && sleepWakeDate(e) === targetDate,
  );
  const sleepInfo =
    sleepEvents.length > 0
      ? {
          bedtime: sleepEvents[0].time ?? null,
          wakeTime: sleepEvents[sleepEvents.length - 1].endTime ?? null,
          hours: (() => {
            let sum = 0;
            let any = false;
            for (const s of sleepEvents) {
              const h = sleepHours(s);
              if (h != null) {
                sum += h;
                any = true;
              }
            }
            return any ? Math.round(sum * 10) / 10 : null;
          })(),
          approx: sleepEvents.some((s) => s.approx),
        }
      : null;

  const wakeRow = dayEvents.find((e) => e.type === 'wake');
  const wakeTime = wakeRow?.time ?? sleepInfo?.wakeTime ?? null;

  // Explicit 0 vs null (missing) for todaySoFar
  const cigRows = dayEvents.filter((e) => e.type === 'cigarette');
  const cigTriggers: Record<string, number> = {};
  for (const c of cigRows) {
    if (c.trigger) {
      cigTriggers[c.trigger] = (cigTriggers[c.trigger] ?? 0) + (c.qty ?? 1);
    }
  }
  const cigsCount =
    cigRows.length > 0
      ? Math.round(cigRows.reduce((a, c) => a + (c.qty ?? 1), 0) * 10) / 10
      : null;

  const teaRows = dayEvents.filter((e) => e.type === 'tea');
  const teaCount =
    teaRows.length > 0
      ? Math.round(teaRows.reduce((a, t) => a + (t.qty ?? 1), 0) * 10) / 10
      : null;

  const coffeeRows = dayEvents.filter((e) => e.type === 'coffee');
  const coffeeCount =
    coffeeRows.length > 0
      ? Math.round(coffeeRows.reduce((a, c) => a + (c.qty ?? 1), 0) * 10) / 10
      : null;

  const studyRows = dayEvents.filter((e) => e.type === 'study');
  const studyMin =
    studyRows.length > 0
      ? Math.round(studyRows.reduce((a, s) => a + (s.qty ?? 0), 0))
      : null;
  const studyTopics = Array.from(
    new Set(studyRows.map((s) => s.label?.trim()).filter((v): v is string => !!v)),
  );

  const workRows = dayEvents.filter((e) => e.type === 'work');
  const workSummaries = workRows
    .map((w) => w.note?.trim() || w.label?.trim() || 'work')
    .slice(0, 10);

  const medRows = dayEvents.filter((e) => e.type === 'supplement');
  const meds =
    medRows.length > 0
      ? medRows.map((m) => m.label?.trim() || 'supplement')
      : null;

  const spendRows = dayEvents.filter(
    (e) => e.type === 'spend' && e.amountInr != null,
  );
  let dayToDaySpend = 0;
  let oneOffSpend = 0;
  for (const s of spendRows) {
    if (isFlexSpend(s)) dayToDaySpend += s.amountInr ?? 0;
    else oneOffSpend += s.amountInr ?? 0;
  }
  const spendTotal =
    spendRows.length > 0
      ? Math.round((dayToDaySpend + oneOffSpend) * 100) / 100
      : null;

  const moodRow = [...dayEvents].reverse().find((e) => e.type === 'mood');
  const energyRow = [...dayEvents].reverse().find((e) => e.type === 'energy');
  const commutes = commutesByDate(clean);
  const dailyRow = buildDailyRows(clean, [targetDate], commutes)[0];

  const commuteRows = dayEvents
    .filter(isCommuteEvent)
    .map((e) => ({
      type: e.type,
      time: e.time ?? null,
      endTime: e.endTime ?? null,
      label: e.label ?? null,
    }));

  const meals = dayEvents
    .filter((e) => e.type === 'meal' || e.type === 'snack')
    .map((e) => `${e.time ?? '?'} ${e.label ?? e.type}`);

  const sortedJournals = [...journals].sort((a, b) => {
    const dc = b.date.localeCompare(a.date);
    if (dc !== 0) return dc;
    return (b.endedAt ?? b.createdAt ?? '').localeCompare(
      a.endedAt ?? a.createdAt ?? '',
    );
  });

  const priorJournals = sortedJournals.filter((j) => j.date < targetDate);
  const todayJournal = sortedJournals.find((j) => j.date === targetDate) ?? null;

  const lastWithPlan = priorJournals.find(
    (j) => j.plan && (j.plan.when || j.plan.then),
  );
  const yesterdayPlan = lastWithPlan
    ? {
        fromDate: lastWithPlan.date,
        when: lastWithPlan.plan!.when,
        then: lastWithPlan.plan!.then,
        todaySignals: {
          studyMin,
          cigsCount,
          workCount: workRows.length > 0 ? workRows.length : null,
          exerciseCount: dayEvents.filter((e) => e.type === 'exercise').length || null,
          sleepBedtime: sleepInfo?.bedtime ?? null,
        },
      }
    : null;

  const dailyReviews = reviews
    .filter((r) => r.level === 'daily' && r.periodEnd <= targetDate)
    .sort((a, b) => b.periodEnd.localeCompare(a.periodEnd));
  const recentDays = dailyReviews.slice(0, 7).map((r) => ({
    date: r.periodEnd,
    oneThing: r.oneThing,
    hasJournal: r.hasJournal,
  }));

  // Open threads carried over
  const openThreads: string[] = [];
  const last14Start = addDays(targetDate, -13);
  const lookbackEvents = clean.filter(
    (e) => e.date >= last14Start && e.date <= targetDate,
  );
  const suppDates = lookbackEvents
    .filter((e) => e.type === 'supplement')
    .map((e) => e.date)
    .sort();
  if (suppDates.length > 0) {
    const lastSupp = suppDates[suppDates.length - 1];
    if (lastSupp < addDays(targetDate, -1)) {
      openThreads.push(`Meds/supplements last logged ${lastSupp}`);
    }
  }
  const studyDates = clean
    .filter((e) => e.type === 'study' && e.date <= targetDate && (e.qty ?? 1) > 0)
    .map((e) => e.date)
    .sort();
  if (studyDates.length === 0) {
    openThreads.push('No study logged yet');
  } else {
    const lastStudy = studyDates[studyDates.length - 1];
    if (lastStudy <= addDays(targetDate, -3)) {
      openThreads.push(`No study logged since ${lastStudy}`);
    }
  }
  const recentJobs = lookbackEvents.filter((e) => e.type === 'job_action');
  for (const j of recentJobs.slice(-3)) {
    openThreads.push(
      `Job (${j.date}): ${[j.label, j.note].filter(Boolean).join(' · ')}`,
    );
  }
  for (const j of priorJournals.slice(0, 3)) {
    const pending = (j.proposedEvents ?? []).filter((p) => p.status === 'pending');
    if (pending.length > 0) {
      openThreads.push(
        `From ${j.date} yap (unlogged mentions): ${pending.map((p) => p.text).join('; ')}`,
      );
    }
  }
  for (const c of commitments.filter((c) => c.status === 'active')) {
    openThreads.push(`Standing commitment: ${c.text}`);
  }

  const lastThreeYaps = priorJournals.slice(0, 3).map((j) => ({
    id: j.id,
    date: j.date,
    input: j.input,
    app: j.app,
    summary: j.summary,
    plan: j.plan ?? null,
    mood: j.mood ?? null,
    topics: j.topics ?? [],
  }));

  const byRecency = (a: FirestoreProfileFactDoc, b: FirestoreProfileFactDoc) => {
    const ka = a.lastSeenAt ?? a.confirmedAt ?? a.createdAt ?? '';
    const kb = b.lastSeenAt ?? b.confirmedAt ?? b.createdAt ?? '';
    const cmp = kb.localeCompare(ka);
    return cmp !== 0 ? cmp : (b.timesSeen ?? 1) - (a.timesSeen ?? 1);
  };
  const allConfirmed = facts.filter((f) => f.status === 'confirmed').sort(byRecency);
  const anchorConfirmed = allConfirmed.filter((f) =>
    ANCHOR_FACT_SECTIONS.has(f.section),
  );
  const otherConfirmed = allConfirmed.filter(
    (f) => !ANCHOR_FACT_SECTIONS.has(f.section),
  );
  const confirmedFacts = [...anchorConfirmed, ...otherConfirmed]
    .slice(0, 60)
    .map((f) => ({
      id: f.id,
      section: f.section,
      text: f.text,
      kind: f.kind,
      ...(f.confidence ? { confidence: f.confidence } : {}),
      ...(f.note ? { note: f.note } : {}),
      source: f.source,
      timesSeen: f.timesSeen,
      lastSeenAt: f.lastSeenAt ?? null,
    }));

  const orderedPrinciples = [...principles]
    .sort((a, b) => (a.createdAt ?? '').localeCompare(b.createdAt ?? ''))
    .map((p) => ({
      id: p.id,
      text: p.text,
      source: p.source,
      createdAt: p.createdAt,
    }));

  const currentHm = istHm(now);
  const currentHour = Number(currentHm.slice(0, 2));

  return {
    date: targetDate,
    yesterdayDate: addDays(targetDate, -1),
    istNow: currentHm,
    dayBoundaryNote:
      currentHour < 4
        ? 'It is after midnight IST; if Sumit has not slept yet, this yap belongs to yesterday.'
        : null,
    todaySoFar: {
      eventsCount: dayEvents.length,
      wakeTime,
      sleep: sleepInfo,
      napMin: dailyRow.napMin,
      cigarettes: {
        count: cigsCount,
        budget: cigBudget,
        times: cigRows.map((c) => c.time ?? 'untimed'),
        triggers: Object.keys(cigTriggers).length > 0 ? cigTriggers : null,
      },
      tea: teaCount,
      coffee: coffeeCount,
      studyMin,
      studyTopics,
      workCount: workRows.length > 0 ? workRows.length : null,
      workSummaries,
      meds,
      proteinTargetG,
      spend: {
        totalInr: spendTotal,
        dayToDayInr:
          spendRows.length > 0 ? Math.round(dayToDaySpend * 100) / 100 : null,
        oneOffInr:
          spendRows.length > 0 ? Math.round(oneOffSpend * 100) / 100 : null,
      },
      steps: dailyRow.steps,
      weightKg: dailyRow.weightKg,
      mood: moodRow
        ? { value: moodRow.qty ?? null, label: moodRow.label ?? null, time: moodRow.time ?? null }
        : null,
      energy: energyRow
        ? { value: energyRow.qty ?? null, label: energyRow.label ?? null, time: energyRow.time ?? null }
        : null,
      commute: commuteRows,
      commuteTotal: {
        minutes: dailyRow.commuteMin,
        partial: dailyRow.commutePartial,
        trips: commutes.get(targetDate)?.trips ?? [],
      },
      meals,
    },
    yesterdayPlan,
    recentDays,
    openThreads,
    lastThreeYaps,
    todayYap: todayJournal
      ? { id: todayJournal.id, date: todayJournal.date, summary: todayJournal.summary }
      : null,
    profileSummary: profileSummary?.text ?? null,
    profile: confirmedFacts,
    principles: orderedPrinciples,
  };
}

export function normalizeJournalArgs(
  args: Record<string, unknown>,
  existing: FirestoreJournalDoc[],
  nowIso: string,
): { journal?: FirestoreJournalDoc; isDuplicate?: boolean; error?: string } {
  const date = cleanStr(args.date, 10) ?? '';
  if (!DATE_RE.test(date)) {
    return { error: 'date must be yyyy-MM-dd (IST)' };
  }
  const summary = cleanStr(args.summary, 4000);
  if (!summary) {
    return { error: 'summary is required' };
  }
  if ('audio' in args || 'audio_url' in args || 'audioUrl' in args) {
    return { error: 'Transcripts are text only; audio fields are not allowed' };
  }

  let rawInput = cleanKey(args.input) ?? 'chat';
  if (rawInput === 'typed') rawInput = 'text';
  if (!JOURNAL_INPUTS.has(rawInput as JournalInputKind)) {
    return { error: 'input must be one of chat, text, voice' };
  }

  const rawTranscript = args.transcript;
  const transcript: JournalTurn[] = [];
  if (rawTranscript !== undefined) {
    if (!Array.isArray(rawTranscript)) {
      return { error: 'transcript must be a list of turns {role, text, time?}' };
    }
    for (let i = 0; i < rawTranscript.length; i++) {
      const t = rawTranscript[i] as Record<string, unknown> | null;
      if (!t || typeof t !== 'object') {
        return { error: `transcript[${i}] must be an object` };
      }
      if ('audio' in t || 'audio_url' in t || 'audioUrl' in t) {
        return { error: 'transcript turns must be text only, no audio' };
      }
      const text = cleanStr(t.text, 4000);
      if (!text) {
        return { error: `transcript[${i}].text is required` };
      }
      transcript.push({
        role: cleanStr(t.role, 32) ?? 'user',
        text,
        time: cleanStr(t.time, 32),
      });
    }
  }

  const quotes = Array.isArray(args.quotes)
    ? args.quotes
        .map((q) => cleanStr(q, 500))
        .filter((q): q is string => !!q)
    : [];
  const topics = Array.isArray(args.topics)
    ? args.topics
        .map((t) => cleanStr(t, 64))
        .filter((t): t is string => !!t)
    : [];

  let plan: JournalPlan | null = null;
  if (args.plan && typeof args.plan === 'object') {
    const p = args.plan as Record<string, unknown>;
    const when = cleanStr(p.when, 300) ?? '';
    const then = cleanStr(p.then, 300) ?? '';
    if (when || then) plan = { when, then };
  }

  let mood: number | null = null;
  if (args.mood !== undefined && args.mood !== null) {
    if (typeof args.mood !== 'number' || args.mood < 1 || args.mood > 9) {
      return { error: 'mood must be a number from 1 to 9' };
    }
    mood = Math.round(args.mood);
  }

  const rawProposed = args.proposed_events ?? args.proposedEvents;
  const proposedEvents: JournalProposedEvent[] = [];
  if (rawProposed !== undefined && rawProposed !== null) {
    if (!Array.isArray(rawProposed)) {
      return { error: 'proposed_events must be an array' };
    }
    for (let i = 0; i < rawProposed.length; i++) {
      const p = rawProposed[i] as Record<string, unknown> | null;
      if (!p || typeof p !== 'object') {
        return { error: `proposed_events[${i}] must be an object` };
      }
      const text = cleanStr(p.text, 500);
      if (!text) {
        return { error: `proposed_events[${i}].text is required` };
      }
      const status = (cleanKey(p.status) ?? 'pending') as ProposedEventStatus;
      if (!PROPOSED_EVENT_STATUSES.has(status)) {
        return {
          error: `proposed_events[${i}].status must be pending, logged, or dropped`,
        };
      }
      const eventId = cleanStr(p.event_id ?? p.eventId, 128);
      proposedEvents.push({
        text,
        status,
        ...(eventId ? { eventId } : {}),
      });
    }
  }

  const requestId = cleanStr(args.request_id ?? args.requestId, 128);
  if (requestId) {
    const dup = existing.find((j) => j.requestId === requestId);
    if (dup) {
      return { journal: dup, isDuplicate: true };
    }
  }

  const explicitId = cleanStr(args.id, 128);
  const existingById = explicitId
    ? existing.find((j) => j.id === explicitId)
    : undefined;
  const stamp = nowIso.slice(0, 19).replace(/[-:T]/g, '');
  const id =
    explicitId ??
    (requestId
      ? `j_${date}_${safeIdPart(requestId) || stamp}`
      : `j_${date}_${stamp}_${existing.length + 1}`);

  const startedAt =
    cleanStr(args.started_at ?? args.startedAt, 64) ??
    existingById?.startedAt ??
    nowIso;
  const endedAt =
    cleanStr(args.ended_at ?? args.endedAt, 64) ?? nowIso;
  const app = cleanStr(args.app, 64) ?? existingById?.app ?? 'mcp';
  const cdEventId = existingById?.cdEventId ?? `cd_${id}`;

  return {
    journal: {
      id,
      date,
      startedAt,
      endedAt,
      input: rawInput as JournalInputKind,
      app,
      transcript,
      summary,
      quotes,
      plan,
      mood,
      topics,
      proposedEvents,
      lens: cleanStr(args.lens, 120),
      note: cleanStr(args.note, 500),
      cdEventId,
      ...(requestId ? { requestId } : {}),
      createdAt: existingById?.createdAt ?? nowIso,
      editedAt: nowIso,
    },
  };
}

export function normalizeReviewArgs(
  args: Record<string, unknown>,
  existing: FirestoreReviewDoc[],
  journals: FirestoreJournalDoc[],
  nowIso: string,
): { review?: FirestoreReviewDoc; error?: string } {
  const levelRaw = cleanKey(args.level)?.replace(/-/g, '') ?? '';
  if (!REVIEW_LEVELS.has(levelRaw as ReviewLevel)) {
    return {
      error: `level must be one of ${Array.from(REVIEW_LEVELS).join(', ')}`,
    };
  }
  const level = levelRaw as ReviewLevel;

  const periodObj =
    args.period && typeof args.period === 'object'
      ? (args.period as Record<string, unknown>)
      : null;
  const periodStart =
    cleanStr(
      periodObj?.start ?? args.period_start ?? args.periodStart,
      10,
    ) ?? '';
  const periodEnd =
    cleanStr(
      periodObj?.end ?? args.period_end ?? args.periodEnd ?? periodObj?.start,
      10,
    ) ?? '';
  if (!DATE_RE.test(periodStart) || !DATE_RE.test(periodEnd)) {
    return {
      error: 'period_start and period_end (or period {start, end}) must be yyyy-MM-dd',
    };
  }
  if (periodStart > periodEnd) {
    return { error: 'period_start must be <= period_end' };
  }

  const body = cleanStr(args.body, 20000);
  if (!body) return { error: 'body is required' };

  const oneThing = cleanStr(args.one_thing ?? args.oneThing, 1000);
  if (!oneThing) return { error: 'one_thing is required' };

  const rawInputs =
    args.inputs && typeof args.inputs === 'object'
      ? (args.inputs as Record<string, unknown>)
      : {};
  const eventCount =
    typeof rawInputs.event_count === 'number'
      ? rawInputs.event_count
      : typeof rawInputs.eventCount === 'number'
        ? rawInputs.eventCount
        : 0;
  const journalIds = Array.isArray(rawInputs.journal_ids ?? rawInputs.journalIds)
    ? ((rawInputs.journal_ids ?? rawInputs.journalIds) as unknown[])
        .map((x) => cleanStr(x, 128))
        .filter((x): x is string => !!x)
    : [];
  const lowerReviewIds = Array.isArray(
    rawInputs.lower_review_ids ?? rawInputs.lowerReviewIds,
  )
    ? ((rawInputs.lower_review_ids ?? rawInputs.lowerReviewIds) as unknown[])
        .map((x) => cleanStr(x, 128))
        .filter((x): x is string => !!x)
    : [];
  const inputs: ReviewInputs = {
    eventCount,
    journalIds,
    lowerReviewIds,
    ...(cleanStr(rawInputs.note, 500)
      ? { note: cleanStr(rawInputs.note, 500) }
      : {}),
  };

  let sections: ReviewSection[] | null = null;
  if (Array.isArray(args.sections)) {
    sections = [];
    for (let i = 0; i < args.sections.length; i++) {
      const s = args.sections[i] as Record<string, unknown> | null;
      const label = cleanStr(s?.label, 120);
      const text = cleanStr(s?.text, 8000);
      if (!label || !text) {
        return { error: `sections[${i}] requires non-empty label and text` };
      }
      sections.push({ label, text });
    }
  }

  const numbers =
    args.numbers && typeof args.numbers === 'object' && !Array.isArray(args.numbers)
      ? (args.numbers as Record<string, unknown>)
      : null;

  const hasJournal =
    typeof (args.has_journal ?? args.hasJournal) === 'boolean'
      ? Boolean(args.has_journal ?? args.hasJournal)
      : journalIds.length > 0 ||
        journals.some((j) => j.date >= periodStart && j.date <= periodEnd);

  const id =
    cleanStr(args.id, 128) ?? `${level}_${periodStart}_${periodEnd}`;
  const prev = existing.find((r) => r.id === id);

  const migratedFromSheet = Boolean(
    args.migrated_from_sheet ?? args.migratedFromSheet ?? prev?.migratedFromSheet,
  );
  const explicitNullWrittenAt =
    args.written_at === null || args.writtenAt === null;
  const writtenAt = explicitNullWrittenAt
    ? null
    : cleanStr(args.written_at ?? args.writtenAt, 64) ??
      (migratedFromSheet ? null : nowIso);

  return {
    review: {
      id,
      level,
      periodStart,
      periodEnd,
      writtenAt,
      writtenBy:
        cleanStr(args.written_by ?? args.writtenBy, 64) ?? 'agent',
      body,
      ...(sections ? { sections } : {}),
      ...(numbers ? { numbers } : {}),
      oneThing,
      hasJournal,
      inputs,
      migratedFromSheet,
      createdAt: prev?.createdAt ?? nowIso,
      editedAt: nowIso,
    },
  };
}

export function normalizeSourceInput(
  args: Record<string, unknown>,
  defaultType: FactSource['type'],
  fallbackDate: string,
): { source?: FactSource; error?: string } {
  const srcObj =
    args.source && typeof args.source === 'object'
      ? (args.source as Record<string, unknown>)
      : null;
  const typeRaw =
    cleanKey(srcObj?.type ?? args.source_type ?? args.sourceType) ?? defaultType;
  if (!['yap', 'review', 'chat', 'user'].includes(typeRaw)) {
    return { error: 'source.type must be yap, review, chat, or user' };
  }
  const date =
    cleanStr(srcObj?.date ?? args.source_date ?? args.sourceDate, 10) ??
    fallbackDate;
  if (!DATE_RE.test(date)) {
    return { error: 'source.date must be yyyy-MM-dd' };
  }
  const id = cleanStr(srcObj?.id ?? args.source_id ?? args.sourceId, 128);
  const label = cleanStr(srcObj?.label ?? args.source_label, 120);
  return {
    source: {
      type: typeRaw as FactSource['type'],
      date,
      ...(id ? { id } : {}),
      ...(label ? { label } : {}),
    },
  };
}

export function normalizeProposeFactArgs(
  args: Record<string, unknown>,
  existing: FirestoreProfileFactDoc[],
  now: Date,
): {
  fact?: FirestoreProfileFactDoc;
  superseded?: FirestoreProfileFactDoc;
  deduplicated?: boolean;
  skipWrite?: boolean;
  error?: string;
} {
  const nowIso = now.toISOString();
  const today = istToday(now);
  const section = cleanKey(args.section) as ProfileFactSection | null;
  if (!section || !FACT_SECTIONS.has(section)) {
    return {
      error: `section must be one of ${Array.from(FACT_SECTIONS).join(', ')}`,
    };
  }
  const rawText = cleanStr(args.text, 500)?.replace(/\s+/g, ' ');
  if (!rawText) return { error: 'text is required' };

  const kind = (cleanKey(args.kind) ?? 'inferred') as ProfileFactKind;
  if (!FACT_KINDS.has(kind)) {
    return { error: 'kind must be stated or inferred' };
  }

  let confidence: ProfileFactConfidence | null = null;
  if (args.confidence !== undefined && args.confidence !== null && String(args.confidence).trim() !== '') {
    const rawConf = cleanKey(args.confidence) as ProfileFactConfidence | null;
    if (!rawConf || !FACT_CONFIDENCES.has(rawConf)) {
      return { error: 'confidence must be one of high, medium, low' };
    }
    confidence = rawConf;
  }
  const note = cleanStr(args.note, 500);

  const requestedStatus = cleanKey(args.status);
  const confirmedByUser = Boolean(
    args.confirmed_by_user ?? args.confirmedByUser ?? requestedStatus === 'confirmed',
  );
  if (confirmedByUser && kind !== 'stated') {
    return {
      error:
        'Inferred agent guesses cannot be confirmed automatically; save as proposed and let Sumit confirm.',
    };
  }
  if (requestedStatus && requestedStatus !== 'proposed' && !(confirmedByUser && kind === 'stated')) {
    return { error: 'Use set_profile_fact_status to confirm or retire a fact.' };
  }

  const supersedesId = cleanStr(args.supersedes_id ?? args.supersedesId, 128);
  let targetToSupersede: FirestoreProfileFactDoc | undefined;
  if (supersedesId) {
    targetToSupersede = existing.find((f) => f.id === supersedesId);
    if (!targetToSupersede) {
      return { error: `No profile fact with id ${supersedesId}` };
    }
  }

  const explicitId = cleanStr(args.id, 128);
  if (explicitId && !targetToSupersede) {
    const existingById = existing.find((f) => f.id === explicitId);
    if (existingById) {
      return {
        deduplicated: true,
        skipWrite: true,
        fact: existingById,
      };
    }
  }

  const srcRes = normalizeSourceInput(
    args,
    kind === 'stated' ? 'yap' : 'review',
    today,
  );
  if (srcRes.error || !srcRes.source) {
    return { error: srcRes.error ?? 'Invalid source' };
  }
  const source = srcRes.source;

  const extraEvidence = Array.isArray(args.evidence)
    ? args.evidence
        .map((e) => cleanStr(e, 128))
        .filter((e): e is string => !!e)
    : [];
  const evidenceSet = new Set<string>(extraEvidence);
  if (source.id) evidenceSet.add(source.id);

  // Deduplicate active (proposed/confirmed) facts with matching section + text unless superseding
  if (!targetToSupersede) {
    const norm = rawText.toLowerCase();
    const dup = existing.find(
      (f) =>
        f.status !== 'retired' &&
        f.section === section &&
        f.text.trim().toLowerCase() === norm,
    );
    if (dup) {
      const mergedEvidence = Array.from(
        new Set([...(dup.evidence ?? []), ...evidenceSet]),
      );
      return {
        deduplicated: true,
        fact: {
          ...dup,
          ...(confidence ? { confidence } : {}),
          ...(note ? { note } : {}),
          evidence: mergedEvidence,
          timesSeen: (dup.timesSeen ?? 1) + 1,
          lastSeenAt: nowIso,
          editedAt: nowIso,
        },
      };
    }
  }

  const stamp = nowIso.slice(0, 19).replace(/[-:T]/g, '');
  const id = explicitId ?? `pf_${stamp}_${existing.length + 1}`;
  const isConfirmed = kind === 'stated' && (confirmedByUser || Boolean(targetToSupersede));
  const validFrom =
    cleanStr(args.valid_from ?? args.validFrom, 10) ?? source.date;

  const fact: FirestoreProfileFactDoc = {
    id,
    section,
    text: rawText,
    kind,
    status: isConfirmed ? 'confirmed' : 'proposed',
    ...(confidence ? { confidence } : {}),
    ...(note ? { note } : {}),
    source,
    createdAt: nowIso,
    confirmedAt: isConfirmed ? nowIso : null,
    lastSeenAt: nowIso,
    validFrom,
    validTo: null,
    supersededBy: null,
    retiredReason: null,
    evidence: Array.from(evidenceSet),
    timesSeen: 1,
    editedAt: nowIso,
  };

  let superseded: FirestoreProfileFactDoc | undefined;
  if (targetToSupersede) {
    superseded = {
      ...targetToSupersede,
      status: 'retired',
      validTo: source.date,
      supersededBy: id,
      retiredReason: `Corrected by user: ${rawText}`,
      editedAt: nowIso,
    };
  }

  return { fact, ...(superseded ? { superseded } : {}) };
}

export function normalizeFactStatusUpdate(
  args: Record<string, unknown>,
  existing: FirestoreProfileFactDoc[],
  now: Date,
): { fact?: FirestoreProfileFactDoc; error?: string } {
  const id = cleanStr(args.id, 128);
  if (!id) return { error: 'id is required' };
  const prev = existing.find((f) => f.id === id);
  if (!prev) return { error: `No profile fact with id ${id}` };

  const status = cleanKey(args.status) as ProfileFactStatus | null;
  if (status !== 'confirmed' && status !== 'retired') {
    return { error: 'status must be confirmed or retired' };
  }

  const nowIso = now.toISOString();
  const today = istToday(now);
  const editedText = cleanStr(args.text, 500)?.replace(/\s+/g, ' ');

  if (status === 'confirmed') {
    return {
      fact: {
        ...prev,
        ...(editedText ? { text: editedText } : {}),
        status: 'confirmed',
        confirmedAt: prev.confirmedAt ?? nowIso,
        lastSeenAt: nowIso,
        validFrom: prev.validFrom ?? prev.source.date ?? today,
        validTo: null,
        retiredReason: null,
        supersededBy: null,
        editedAt: nowIso,
      },
    };
  }

  const retiredReason =
    cleanStr(args.retired_reason ?? args.retiredReason, 500) ??
    prev.retiredReason ??
    null;
  const supersededBy =
    cleanStr(args.superseded_by ?? args.supersededBy, 128) ??
    prev.supersededBy ??
    null;

  return {
    fact: {
      ...prev,
      status: 'retired',
      validTo: today,
      retiredReason,
      supersededBy,
      editedAt: nowIso,
    },
  };
}

export function normalizePrincipleArgs(
  args: Record<string, unknown>,
  existing: FirestorePrincipleDoc[],
  now: Date,
): { principle?: FirestorePrincipleDoc; deduplicated?: boolean; error?: string } {
  const raw = typeof args.text === 'string' ? args.text.trim() : '';
  if (!raw) return { error: 'text is required (word for word as dictated)' };
  if (raw.length > 1000) {
    return { error: 'principle text must be <= 1000 characters' };
  }

  const dup = existing.find((p) => p.text.trim() === raw);
  if (dup) {
    return { principle: dup, deduplicated: true };
  }

  const nowIso = now.toISOString();
  const today = istToday(now);
  const srcRes = normalizeSourceInput(args, 'chat', today);
  if (srcRes.error || !srcRes.source) {
    return { error: srcRes.error ?? 'Invalid source' };
  }

  const stamp = nowIso.slice(0, 19).replace(/[-:T]/g, '');
  const id =
    cleanStr(args.id, 128) ?? `pr_${stamp}_${existing.length + 1}`;

  return {
    principle: {
      id,
      text: raw,
      source: srcRes.source,
      createdAt: nowIso,
      editedAt: nowIso,
    },
  };
}

export interface ViewerReflectBackend {
  getEvent?(uid: string, id: string): Promise<FirestoreEventDoc | null>;
  listEvents(uid: string): Promise<FirestoreEventDoc[]>;
  createEventsIdempotent(
    uid: string,
    events: FirestoreEventDoc[],
  ): Promise<{ added: string[]; skipped: string[] }>;
  listJournals(uid: string): Promise<FirestoreJournalDoc[]>;
  deleteJournal(uid: string, id: string): Promise<void>;
  listProfileFacts(uid: string): Promise<FirestoreProfileFactDoc[]>;
  saveProfileFact(uid: string, f: FirestoreProfileFactDoc): Promise<void>;
  deleteProfileFact(uid: string, id: string): Promise<void>;
}

export async function handleViewerReflectAction(
  body: Record<string, unknown>,
  uid: string,
  backend: ViewerReflectBackend,
  now = new Date(),
): Promise<{ status: number; data: Record<string, unknown> }> {
  const action = cleanKey(body.action);
  const nowIso = now.toISOString();

  if (action === 'delete_journal') {
    const id = cleanStr(body.id, 128);
    if (!id) return { status: 400, data: { error: 'id is required' } };
    const journals = await backend.listJournals(uid);
    const existing = journals.find((j) => j.id === id);
    await backend.deleteJournal(uid, id);
    const cdId = existing?.cdEventId ?? `cd_${id}`;
    const hasCdEvent = backend.getEvent
      ? (await backend.getEvent(uid, cdId)) != null
      : (await backend.listEvents(uid)).some((e) => e.id === cdId);
    if (hasCdEvent) {
      await backend.createEventsIdempotent(uid, [
        {
          id: `void_del_${safeIdPart(id, 90)}`,
          date: existing?.date ?? istToday(now),
          time: null,
          endTime: null,
          type: 'void',
          qty: null,
          unit: null,
          label: cdId,
          amountInr: null,
          category: null,
          approx: false,
          source: 'viewer',
          note: 'Journal entry deleted by owner',
          requestId: `del_${id}`,
          createdAt: nowIso,
        },
      ]);
    }
    return { status: 200, data: { ok: true, deleted: id } };
  }

  if (action === 'set_fact_status') {
    const existing = await backend.listProfileFacts(uid);
    const id = cleanStr(body.id, 128);
    if (!id) return { status: 400, data: { error: 'id is required' } };
    const prev = existing.find((f) => f.id === id);
    if (!prev) {
      return { status: 404, data: { error: `No profile fact with id ${id}` } };
    }
    const correction = cleanStr(
      body.correction_text ?? body.correctionText,
      500,
    )?.replace(/\s+/g, ' ');

    if (correction && cleanKey(body.status) === 'retired') {
      const prop = normalizeProposeFactArgs(
        {
          section: prev.section,
          text: correction,
          kind: 'stated',
          supersedes_id: prev.id,
          confirmed_by_user: true,
          source: { type: 'user', id: prev.id, date: istToday(now) },
        },
        existing,
        now,
      );
      if (prop.error || !prop.fact) {
        return { status: 400, data: { error: prop.error ?? 'Invalid correction' } };
      }
      await backend.saveProfileFact(uid, prop.fact);
      if (prop.superseded) {
        await backend.saveProfileFact(uid, prop.superseded);
      }
      return {
        status: 200,
        data: { ok: true, saved: prop.fact, retired: prop.superseded },
      };
    }

    const upd = normalizeFactStatusUpdate(body, existing, now);
    if (upd.error || !upd.fact) {
      return { status: 400, data: { error: upd.error ?? 'Invalid update' } };
    }
    await backend.saveProfileFact(uid, upd.fact);
    return { status: 200, data: { ok: true, saved: upd.fact } };
  }

  if (action === 'edit_fact') {
    const id = cleanStr(body.id, 128);
    const text = cleanStr(body.text, 500)?.replace(/\s+/g, ' ');
    if (!id || !text) {
      return { status: 400, data: { error: 'id and text are required' } };
    }
    const existing = await backend.listProfileFacts(uid);
    const prev = existing.find((f) => f.id === id);
    if (!prev) {
      return { status: 404, data: { error: `No profile fact with id ${id}` } };
    }
    const updated: FirestoreProfileFactDoc = {
      ...prev,
      text,
      editedAt: nowIso,
    };
    await backend.saveProfileFact(uid, updated);
    return { status: 200, data: { ok: true, saved: updated } };
  }

  if (action === 'delete_fact') {
    const id = cleanStr(body.id, 128);
    if (!id) return { status: 400, data: { error: 'id is required' } };
    await backend.deleteProfileFact(uid, id);
    return { status: 200, data: { ok: true, deleted: id } };
  }

  return { status: 400, data: { error: `Unsupported action: ${action ?? ''}` } };
}

export function queryReviews(
  reviews: FirestoreReviewDoc[],
  args: Record<string, unknown>,
): {
  result?: {
    totalMatched: number;
    returned: number;
    reviews: Array<Record<string, unknown>>;
  };
  error?: string;
} {
  let levelFilter: ReviewLevel | null = null;
  if (args.level !== undefined && args.level !== null && String(args.level).trim() !== '') {
    const raw = cleanKey(args.level)?.replace(/-/g, '') ?? '';
    if (!REVIEW_LEVELS.has(raw as ReviewLevel)) {
      return {
        error: `level must be one of ${Array.from(REVIEW_LEVELS).join(', ')}`,
      };
    }
    levelFilter = raw as ReviewLevel;
  }

  const from = cleanStr(args.from, 10);
  if (from !== null && !DATE_RE.test(from)) {
    return { error: 'from must be yyyy-MM-dd (IST)' };
  }
  const to = cleanStr(args.to, 10);
  if (to !== null && !DATE_RE.test(to)) {
    return { error: 'to must be yyyy-MM-dd (IST)' };
  }
  if (from && to && from > to) {
    return { error: 'from must be <= to' };
  }

  let limit = 20;
  if (args.limit !== undefined && args.limit !== null) {
    if (typeof args.limit !== 'number' || !Number.isFinite(args.limit) || args.limit < 1) {
      return { error: 'limit must be a positive integer (1..100)' };
    }
    limit = Math.min(100, Math.floor(args.limit));
  }

  const filtered = reviews
    .filter((r) => {
      if (levelFilter && r.level !== levelFilter) return false;
      if (from && r.periodEnd < from) return false;
      if (to && r.periodStart > to) return false;
      return true;
    })
    .sort((a, b) => {
      const endCmp = b.periodEnd.localeCompare(a.periodEnd);
      if (endCmp !== 0) return endCmp;
      const startCmp = b.periodStart.localeCompare(a.periodStart);
      if (startCmp !== 0) return startCmp;
      return (b.writtenAt ?? b.createdAt ?? '').localeCompare(
        a.writtenAt ?? a.createdAt ?? '',
      );
    });

  const picked = filtered.slice(0, limit).map((r) => ({
    id: r.id,
    level: r.level,
    period: { start: r.periodStart, end: r.periodEnd },
    written_at: r.writtenAt ?? null,
    written_by: r.writtenBy,
    body: r.body,
    one_thing: r.oneThing,
    sections: r.sections ?? [],
    numbers: r.numbers ?? null,
    has_journal: r.hasJournal,
    inputs: r.inputs,
    migrated_from_sheet: Boolean(r.migratedFromSheet),
  }));

  return {
    result: {
      totalMatched: filtered.length,
      returned: picked.length,
      reviews: picked,
    },
  };
}
