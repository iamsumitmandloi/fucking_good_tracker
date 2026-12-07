# Starting Again: agent rules

**Active branch:** `feat/firebase-web-mcp` (Firebase + Flutter Web/Mobile viewer + Cloudflare Workers MCP server).
The older Google Sheets / Apps Script / Drift / Whisper voice-logging app lives on `main` and `with_voice_loggin`.

Resume by reading this file, then [`PROGRESS.md`](PROGRESS.md) (top two sections), [`DECISIONS.md`](DECISIONS.md) (#62+), [`docs/REVIEW_SYSTEM.md`](docs/REVIEW_SYSTEM.md), [`skills/starting-again/SKILL.md`](skills/starting-again/SKILL.md), and [`mcp-server/src/mcp.ts`](mcp-server/src/mcp.ts).

## Where things are
- **Flutter viewer (`app/`):** Read-only dark-mode viewer (`Day`, `Week`, `Trends`, `Money`, `Insights`), [`SignInScreen`](app/lib/features/auth/sign_in_screen.dart) (`/sign-in`), and [`SettingsScreen`](app/lib/features/settings/settings_screen.dart) (`/settings`), wired to Firebase project `starting-again-tracker` (Web, Android `com.sumitmandloi.starting_again`, iOS `com.sumitmandloi.startingAgain` in [`app/lib/firebase_options.dart`](app/lib/firebase_options.dart)). Uses Firestore offline persistence (`persistenceEnabled: true`) and `.snapshots()` streams.
- **MCP server (`mcp-server/`):** TypeScript Cloudflare Worker (`starting-again-mcp` in [`mcp-server/wrangler.toml`](mcp-server/wrangler.toml)). Exposes `POST /mcp` (JSON-RPC 2.0: `log_events`, `fix_event`, `get_brief`, `set_commitment`; prompts `log_this_chat`, `weekly_review`) and OAuth 2.1 + PKCE (`S256`) + DCR (`/oauth/register`, `/oauth/authorize`, `/oauth/token`, `.well-known/*`). Talks to Firestore REST API via `FIREBASE_SERVICE_ACCOUNT_JSON` and Google Identity Toolkit via `FIREBASE_WEB_API_KEY`.
- **OAuth login page:** [`app/web/oauth-login.html`](app/web/oauth-login.html) (served by Firebase Hosting at `/oauth-login.html` for Google, Email/Password, or `sa_...` token authorization).
- **Firebase config & schema:** [`firebase.json`](firebase.json), [`.firebaserc`](.firebaserc), [`firestore.rules`](firestore.rules), [`firestore.indexes.json`](firestore.indexes.json).
  - `users/{uid}`: user profile & preferences (`cigBudget`, `proteinTargetG`, `targetDate`).
  - `users/{uid}/events/{eventId}`: append-only events (`update: if false`, 29 allowed `type` values incl. `nap`, `transfer`, optional cigarette `trigger`, spend fields `channel`/`merchant`/`bucket`/`orderRef`/`payRef`/`place` per [`docs/SPEND_SYSTEM.md`](docs/SPEND_SYSTEM.md)).
  - `users/{uid}/commitments/{commitmentId}`: active weekly focus/goal (`mcp-server` reads/writes; not yet shown in Flutter UI).
  - `mcpTokens/{tokenHash}`: SHA-256 hex doc IDs storing `{uid, label, prefix, createdAt}` only (`update: if false`).
- **Agent skill & review rules:** [`skills/starting-again/SKILL.md`](skills/starting-again/SKILL.md) (mirrored in [`app/lib/core/agent_skill.dart`](app/lib/core/agent_skill.dart)) and [`docs/REVIEW_SYSTEM.md`](docs/REVIEW_SYSTEM.md) (Sheets-era review cadence/prompt; Firestore home open per `DECISIONS.md` #65).
- **Backfill:** [`backfill/transform.py`](backfill/transform.py) normalizes sheet exports into Firestore import JSON (`backfill/*.json` are gitignored).
- **Historical docs (Sheets era — not the active spec on this branch):**
  - [`docs/archive/`](docs/archive/): archived `PLAN.md`, `PLAN_v2.md`, and `VOICE_LOGGING_PLAN.md`.
  - `handoff/` and `handoff_v2/`: legacy Google Sheets requirements, `Code.gs`, and designs kept strictly for historical context.
  - `secrets.json` / `secrets.example.json`: unused Sheets-era credential files at the repo root.

## Toolchain & commands
- **Flutter SDK:** FVM-managed `Flutter 3.47.9` / `Dart 3.13.7` at `~/fvm/default/bin` (not bare `flutter` unless `~/fvm/default/bin` is first on `PATH`; use `/Users/nsesumit/fvm/default/bin/flutter`, or `fvm flutter` where the `fvm` CLI is installed).
- **Run app (from `app/`):** `flutter pub get && flutter run` (or `flutter run -d chrome` for web).
  - Optional `--dart-define` flags: `START_AT=/week` (any route), `TODAY=YYYY-MM-DD` (pins IST clock to 23:00), `MCP_URL=https://...` (overrides default endpoint in Settings), `DEV_IDS=true`.
- **Build web & deploy Firebase:**
  - `cd app && flutter build web --release`
  - From repo root: `firebase deploy --only hosting`, `firebase deploy --only firestore:rules,firestore:indexes`, `firebase deploy --only auth`.
- **Run & deploy worker (from `mcp-server/`):**
  - Local dev: `npm run dev` (`wrangler dev`).
  - Secret (once per env): `npx wrangler secret put FIREBASE_SERVICE_ACCOUNT_JSON`.
  - Deploy: `npx wrangler deploy` (requires `npx wrangler login`).

## Quality gates (run after every edit)
- **App (`cd app`):** `dart format --output=none --set-exit-if-changed lib test` → `flutter analyze` (zero issues) → `flutter test` (all pass; 14 optional backfill-fixture tests skip when `app/fixtures/events_backfill.json` is absent).
- **Worker (`cd mcp-server`):** `npm run typecheck` (`tsc --noEmit`) → `npm test` (`node --test src/mcp.test.ts src/spend_migration.test.ts`).

## Hard rules
1. **Tokens & secrets:** Never print, log, commit, or paste tokens, service-account JSON, or `secrets.json`. Mask as `••••`. Raw `sa_...` MCP tokens are shown once in Settings and stored in Firestore only as SHA-256 hashes.
2. **Git:** No `commit`, `push`, `branch`, `reset`, `stash`, or destructive git writes without asking the owner (`git status`, `git diff`, `git log` are fine).
3. **Read-only app + append-only events:** Do not re-add in-app event logging or Drift/Sheets sync on this branch. Never set `amountInr` on events other than `spend`/`transfer` or `trigger` on non-`cigarette` events. Corrections append a `void` row via `fix_event` rather than updating events.
4. **Missing data is never 0:** Show `—` or chart gaps (`null` in `get_brief`). Stats ignore `dev-` and `test-` IDs, `void` rows, and voided targets.
5. **Dates & times:** All `date` (`yyyy-MM-dd`) and `time`/`endTime` (`HH:mm`) values are IST (`+05:30`); `createdAt` is UTC ISO. Overnight sleep counts on its wake date (bedtime `>= 12:00` → next day); daily steps take `MAX`.
6. **Design:** Dark-only theme (`AppColors`, `AppText` with Space Grotesk + Inter, `AppDims`, `SeriesColors`), touch targets ≥ 44 px, no emoji icons.
7. **Verify, don't assume:** Check actual symbols, rules, and tests against the source before claiming anything. Update `PROGRESS.md` and `DECISIONS.md` on meaningful changes.
