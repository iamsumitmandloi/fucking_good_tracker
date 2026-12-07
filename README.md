# Starting Again

An AI-first personal life tracker on **Cloud Firestore** (`feat/firebase-web-mcp`). AI assistants log and review daily habits, sleep, commute, study, and spending through a remote **MCP server** on Cloudflare Workers, while a **read-only Flutter app** (Web, Android, iOS) displays live views and manages MCP credentials.

*(The earlier Google Sheets / Apps Script / Drift / offline Whisper voice-logging app is preserved on branches `main` and `with_voice_loggin`.)*

## Architecture

- **MCP server ([`mcp-server/`](mcp-server/)):** Cloudflare Worker (`starting-again-mcp`) authenticating callers via **OAuth 2.1 + PKCE (`S256`) + DCR** (`/oauth/register`, `/oauth/authorize`, `/oauth/token`) or static SHA-256-hashed **`sa_...` Bearer tokens** (`mcpTokens/{tokenHash}`). Exposes `POST /mcp` (JSON-RPC 2.0) with four tools (`log_events`, `fix_event`, `get_brief`, `set_commitment`) and two prompts (`log_this_chat`, `weekly_review`), reading/writing Firestore via the REST API.
- **Firebase backend (`starting-again-tracker`):** Email/Password + Google Sign-In ([`firebase.json`](firebase.json)), Cloud Firestore rules & indexes ([`firestore.rules`](firestore.rules), [`firestore.indexes.json`](firestore.indexes.json)), and Firebase Hosting serving `app/build/web` (plus [`oauth-login.html`](app/web/oauth-login.html)).
- **Flutter viewer ([`app/`](app/)):** Dark-mode read-only client powered by real-time Firestore `.snapshots()` and built-in offline persistence (`persistenceEnabled: true`).
  - **Day (`/day`):** KPIs vs. 7-day avg, interactive 24h 5-lane [`DayRibbon`](app/lib/features/viewer/widgets/day_ribbon.dart) (`Sleep`, `Commute`, `Smoke`, `Food`, `₹ spent`), untimed chips, entry list, and `‹`/`›` day switching.
  - **Week (`/week`):** 7 stacked mini-ribbons, weekly totals, and automated takeaways.
  - **Trends (`/trends`):** Segmented **Smoking** (bars, hour histogram, tea pairing, office vs. off days, cost estimate) and **Sleep & body** (sleep windows + usual bedtime band, weight dots, steps bars).
  - **Money (`/money`):** Day-to-day burn (excluding `bills` and `one_off`), category breakdown, and LazyPay summary.
  - **Insights (`/insights`):** Confidence-rated pattern cards and 7-day logging coverage grid.
  - **Settings (`/settings`):** Account sign-out, MCP URL & `sa_...` token generation/revocation, `SKILL.md` copy, `targetDate` / `cigBudget` / `proteinTargetG`, and JSON import/export/delete.

## Run locally

Requires the FVM-managed Flutter SDK (`Flutter 3.47.9` / `Dart 3.13.7` at `~/fvm/default/bin`) and Node.js (`>= 22.18`, so `node --test` can run the TypeScript tests directly).

```sh
# 1. Flutter app (Web / Android / iOS)
export PATH="$HOME/fvm/default/bin:$PATH"   # or use `fvm flutter` if fvm CLI is installed
cd app
flutter pub get
flutter run -d chrome                      # or target Android/iOS device
```

Optional `--dart-define` flags for the app:
- `START_AT=/week` — open directly on `/day`, `/week`, `/trends`, `/trends?seg=sleep`, `/money`, `/insights`, or `/settings`.
- `TODAY=2026-11-17` — pin IST "today" (23:00) for checking historical dates.
- `MCP_URL=https://...` — override the MCP endpoint displayed in Settings.
- `DEV_IDS=true` — prefix `newEventId()` with `dev-` (ignored in stats).

```sh
# 2. Cloudflare Worker (local dev)
cd mcp-server
npm install
npm run dev
```

## Test & verify

```sh
# Flutter checks (from app/)
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test   # 14 optional fixture tests skip unless app/fixtures/events_backfill.json exists

# Worker checks (from mcp-server/)
npm run typecheck
npm test
```

## Deploy

```sh
# Web app -> Firebase Hosting (and Auth/Firestore config if changed)
cd app && flutter build web --release
cd .. && firebase deploy --only hosting
# firebase deploy --only firestore:rules,firestore:indexes
# firebase deploy --only auth

# MCP server -> Cloudflare Workers
cd mcp-server
npx wrangler login
npx wrangler secret put FIREBASE_SERVICE_ACCOUNT_JSON   # once per environment
npx wrangler deploy
```

## Docs & history

- Agent rules: [`CLAUDE.md`](CLAUDE.md) / [`AGENTS.md`](AGENTS.md)
- MCP logging rules: [`skills/starting-again/SKILL.md`](skills/starting-again/SKILL.md)
- Review system cadence & prompt: [`docs/REVIEW_SYSTEM.md`](docs/REVIEW_SYSTEM.md)
- Project status & decisions: [`PROGRESS.md`](PROGRESS.md), [`DECISIONS.md`](DECISIONS.md)
- Historical Sheets-era plans & briefs: [`docs/archive/`](docs/archive/), `handoff/`, `handoff_v2/`
