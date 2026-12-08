# Worker: many commitments + trip purpose — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let Claude keep zero or many commitments until removed, tag each trip as office or other, and log study minutes and topic, so the redesigned viewer has the data it needs.

**Architecture:** All writes stay in the Cloudflare Worker (`mcp-server/`). Firestore rules gain the new fields. The Flutter `Event` model reads `purpose`. The logging skill (`SKILL.md`, mirrored in `agent_skill.dart`) teaches the agent the new rules. No migration of old rows.

**Tech Stack:** TypeScript (Workers, `node --test`), Firestore rules, Dart/Flutter (`fvm flutter`).

**Spec:** `docs/superpowers/specs/2026-12-07-viewer-periods-redesign-design.md` (§8, D2, D4, D13). Decisions `DECISIONS.md` #87, #88, #90.

## Global Constraints

- Events stay append-only. Commitments are never deleted: removal sets `status: 'removed'` and `removedAt`.
- `purpose` is allowed only on `type: 'spend'` rows whose category starts with `transport`. Values: `office` | `other`.
- `amountInr` only on `spend`/`transfer` (unchanged).
- All dates IST `yyyy-MM-dd`; `createdAt`/`updatedAt`/`removedAt` UTC ISO.
- Never print tokens or service-account JSON.
- No commit, push or deploy without asking the owner.
- Gates: `cd mcp-server && npm run typecheck && npm test`; `cd app && dart format --output=none --set-exit-if-changed lib test && fvm flutter analyze && fvm flutter test`.

## Review Focus

1. Old `week_*` commitments with `status: 'active'` must still appear in `activeCommitments` (D4: old ones stay). Test in Task 2.
2. `remove` on an unknown id must fail with a clear error, not create a doc. Test in Task 2.
3. `purpose` on a `transport` row of type `transfer`, or on `food.*` spend, must be rejected. Test in Task 1.
4. A `fix_event` replacement carrying `purpose` must go through the same validation. Test in Task 1.
5. The `weekly_review` prompt must not mention the removed `activeCommitment` field. Test in Task 2.

---

### Task 1: `purpose` on transport spend

**Files:**
- Modify: `mcp-server/src/spend.ts` (add `PURPOSES`)
- Modify: `mcp-server/src/firestore.ts:28` (`FirestoreEventDoc.purpose?: string | null`)
- Modify: `mcp-server/src/mcp.ts:192-280` (`normalizeMoneyFields`), `mcp.ts:~387` (`log_events` schema)
- Modify: `firestore.rules:147-172` (field list + value check)
- Modify: `app/lib/domain/event.dart` (field, `fromSheetRow`/maps at lines ~107, 144, 169, 200, 225)
- Test: `mcp-server/src/mcp.test.ts`, `app/test/domain/event_test.dart`

**Interfaces:**
- Produces: `export const PURPOSES = new Set(['office', 'other'])`; Firestore field `purpose`; Dart `Event.purpose` (`String?`).

- [ ] **Step 1: Write the failing tests** in `mcp.test.ts`:
  - `log_events accepts purpose on transport spend`: one row `{type:'spend', category:'transport.ride', amount_inr:120, purpose:'office'}` → saved doc has `purpose === 'office'`.
  - `log_events rejects purpose outside transport spend`: `category:'food.delivery_meal'` + `purpose:'office'` → error text contains `purpose is only allowed on transport spend`; `type:'transfer'` + `purpose` → error contains `only allowed on spend`.
  - `log_events rejects unknown purpose`: `purpose:'gym'` → error contains `purpose must be one of office, other`.
  - `fix_event replacement validates purpose`: replacement with `purpose:'gym'` → error, nothing written.
- [ ] **Step 2: Run** `cd mcp-server && npm test` → the 4 new tests FAIL.
- [ ] **Step 3: Implement.** In `normalizeMoneyFields`, read `const purpose = cleanKey(raw.purpose)`; add it to the "not allowed" lists for non-money types and transfers; for spend, reject unless `topCategory(category) === 'transport'` and `PURPOSES.has(purpose)`; emit `...(purpose ? { purpose } : {})`. Add `purpose` to `RawEventInput`, and to the `log_events` schema as `{ type: ['string','null'], enum: ['office','other',null], description: 'transport.* spend only: was this trip for the office?' }`.
- [ ] **Step 4: Run** `npm run typecheck && npm test` → all PASS.
- [ ] **Step 5: Rules.** Add `'purpose'` to the `isValidEvent` field list and `(!('purpose' in data) || data.purpose == null || data.purpose in ['office', 'other'])`. Run `firebase deploy --only firestore:rules --dry-run` → compiles.
- [ ] **Step 6: App field.** Test first in `event_test.dart`: `Event.fromSheetRow({..., 'purpose': 'office'}).purpose == 'office'` and round-trip through the map the repo writes/reads. Add `final String? purpose;` to `Event` alongside `place`, everywhere `place` appears. Run the app gates → PASS.
- [ ] **Step 7: Commit** (after asking the owner): `feat: optional trip purpose on transport spend`.

### Task 2: Many commitments, each until removed

**Files:**
- Modify: `mcp-server/src/firestore.ts:33-42` (`FirestoreCommitmentDoc`)
- Modify: `mcp-server/src/mcp.ts:444-458` (schema), `mcp.ts:644-663` (handler), `mcp.ts:~524` (`weekly_review` prompt), `mcp.ts:434` (`get_brief` description)
- Modify: `mcp-server/src/stats.ts:74, 350-353, 411` (brief field)
- Modify: `firestore.rules:177-191` (`isValidCommitment`)
- Test: `mcp-server/src/mcp.test.ts` (update the test at ~line 200)

**Interfaces:**
- Produces:
  - `FirestoreCommitmentDoc` adds `removedAt?: string | null`; `status: 'active' | 'removed'`. `weekStart` stays (now "IST date it was set") so old docs and the rule keep working.
  - `set_commitment` args: `text` (required unless `remove`), `metric?`, `target_count?`, `id?` (update or remove that one), `remove?: boolean`.
  - New ids: `c_<yyyyMMddHHmmss of nowIso>_<n>` where `n` = existing commitment count + 1.
  - `get_brief` returns `activeCommitments: FirestoreCommitmentDoc[]` (all `status === 'active'`, oldest `createdAt` first). `activeCommitment` is removed.

- [ ] **Step 1: Write the failing tests:**
  - `set_commitment twice keeps both`: two calls with different `text` → `get_brief.activeCommitments.map(c => c.text)` equals `['3x 30 min study', 'no cigarette before 10:00']`.
  - `set_commitment remove keeps the doc`: then `{id, remove:true}` → brief lists only the second; stored doc has `status === 'removed'` and `removedAt === NOW iso`.
  - `set_commitment update by id`: `{id, text:'4x 30 min study'}` → same id, new text, `createdAt` unchanged, `updatedAt` = now.
  - `remove unknown id fails`: `{id:'c_nope', remove:true}` → tool error `No commitment with id c_nope`; no doc written.
  - `old week_ commitment still active`: seed `db.commitments` with `{id:'week_2026-11-16', status:'active', ...}` → present in `activeCommitments`.
  - `weekly_review prompt names activeCommitments`: prompt text contains `activeCommitments` and not `activeCommitment ` / `activeCommitment progress`.
- [ ] **Step 2: Run** `npm test` → new tests FAIL.
- [ ] **Step 3: Implement** the handler per the Interfaces block (list existing via `backend.listCommitments`, find by `id`). Description: `'Add, update or remove a standing commitment. The user can have zero or several; each stays active until removed. Pass id to update one; id + remove:true to remove it.'` Update `get_brief` description to say "active commitments". Prompt: `review each of activeCommitments` and `propose one optional change via set_commitment`.
- [ ] **Step 4: Run** `npm run typecheck && npm test` → all PASS.
- [ ] **Step 5: Rules.** `isValidCommitment`: add `'removedAt'` to the field list; `data.status in ['active', 'removed']`; `(!('removedAt' in data) || data.removedAt == null || isTimestampOrString(data.removedAt))`. Dry-run deploy compiles.
- [ ] **Step 6: Commit** (after asking): `feat: many standing commitments, removed not deleted`.

### Task 3: Teach the logging agent

**Files:**
- Modify: `skills/starting-again/SKILL.md`, `app/lib/core/agent_skill.dart` (keep identical)

- [ ] **Step 1:** Add three rules, in the skill's existing voice:
  1. Every `transport.*` spend row gets `purpose: office | other`. Ask if unclear.
  2. `study`: `qty` = minutes, `unit: 'min'`, `label` = topic. Ask for whichever is missing.
  3. Commitments: zero or many, each until removed. Adding one never replaces another. Remove only when the owner says it has become a habit. Check-ins do not ask about them.
- [ ] **Step 2:** Run the app gates (agent_skill.dart is compiled) → PASS. `diff` the rule text between the two files → identical wording.
- [ ] **Step 3: Ask the owner** to approve: commit, `npx wrangler deploy`, `firebase deploy --only firestore:rules`, and a Hosting deploy for the `Event.purpose` change. Record the deployed worker version in `PROGRESS.md`.
