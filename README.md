# Goofy Mendeleev Prod

Production-ready, horizontally scalable TypeScript + PostgreSQL + Rust desktop architecture for **Goofy Mendeleev**, preserving the existing dashboard UI while replacing single-user localhost SQLite/Werkzeug bottlenecks with:

- **`@goofy/core`**: Pure domain rules, BigInt quit streaks, hydration tiers, task/subtask scoring, Limit Break archive curve, race pace, training validation, Zod schemas, and per-user IANA timezone math.
- **`@goofy/db`**: Multi-tenant PostgreSQL schema (`user_id` on every table, append-only `point_ledger`, indexed queries, SQL migrations) with dual driver support: `pg.Pool` in `cloud` mode and embedded `@electric-sql/pglite` in `local` mode.
- **`@goofy/agent`**: Stateful DB-persisted AI agent threads & confirmation drafts (no in-memory dicts), async retryable Claude/DeepSeek clients, Nango OAuth/proxy adapter + HMAC verification, and feature-flagged WhatsApp Cloud API webhook verification/parsing.
- **`@goofy/importer`**: Read-only copy importer (`node:sqlite`) that migrates your existing `%LOCALAPPDATA%\Goofy Mendeleev\tracker.db` into your new local database without modifying or locking the original file.
- **`@goofy/api`**: Fastify 5 API server (`APP_MODE=local` or `APP_MODE=cloud`) + standalone Postgres `FOR UPDATE SKIP LOCKED` background job worker (`apps/api/dist/worker.js`).
- **`apps/desktop`**: Fast Rust desktop supervisor (`goofy-desktop`) + Tauri 2 config scaffold.

---

## 1. Run Locally (Your Personal Workspace)

Your new local database lives at `%LOCALAPPDATA%\Goofy Mendeleev Prod\pgdata`, completely separate from `%LOCALAPPDATA%\Goofy Mendeleev\tracker.db`.

Double-click **`Launch Goofy Prod.cmd`**, or run in PowerShell:

```powershell
.\run-local.ps1
```


### Run on macOS

Install the native macOS desktop app (`~/Applications/Goofy Mendeleev.app`, powered by Node 22 + PGlite):

```sh
./install-mac.sh
open -a "Goofy Mendeleev"
```

Or run the local CLI server + browser directly:

```sh
./run-local.sh
```

To populate sample year-to-date training, muscle recovery, bodyweight, and hydration data (refuses to overwrite non-empty data unless `--reset` is passed):

```sh
npm run build
npm run seed:demo
```

### Import your existing local SQLite data (read-only copy)

To copy your existing tasks, habits, water logs, races, training history, bodyweight logs, and points from `%LOCALAPPDATA%\Goofy Mendeleev\tracker.db`:

```powershell
npm run build
npm run import:legacy
```

Or launch with automatic import:

```powershell
.\run-local.ps1 -ImportLegacy
```

Your original `%LOCALAPPDATA%\Goofy Mendeleev\tracker.db` is **never modified** — the importer copies it to a temporary file, validates `PRAGMA quick_check`, and reads only the copy.

---

## 2. Host in Production (`APP_MODE=cloud`)

Run with Docker Compose (PostgreSQL 16 + Redis + API + Worker):

```sh
docker compose up --build
```

Or deploy `Dockerfile` to Fly.io, Railway, Render, or AWS ECS with a managed PostgreSQL database (`DATABASE_URL`) and strong `AUTH_SECRET` + `ENCRYPTION_KEY` environment variables (see `.env.example`).

### Enabling Nango & Direct Meta WhatsApp later
- **Nango (user OAuth integrations like Calendar, Todoist, Notion, Slack):** Set `NANGO_SECRET_KEY` to activate `/v1/integrations/nango/session` and `/v1/webhooks/nango`.
- **Direct Meta WhatsApp Business Cloud API:** Leave off (`WHATSAPP_ENABLED=false`) until you have your Meta App & Business Phone Number keys, then set `WHATSAPP_ENABLED=true`, `WHATSAPP_VERIFY_TOKEN`, `WHATSAPP_APP_SECRET`, `WHATSAPP_ACCESS_TOKEN`, and `WHATSAPP_PHONE_NUMBER_ID`.
  - Users link their phone via a 1-hour pairing code from `POST /v1/whatsapp/pairing-code` (`LINK <CODE>`); unlinked senders are silently dropped without LLM spend.
  - Strictly task-scoped to Goofy Mendeleev (`STATUS`, `WATER`, `HELP`, `SUPPORT`, `UNLINK`, interactive `Confirm`/`Cancel` buttons, and tracker requests) with 24-hour window checks and per-user daily outbound caps.

---

## 3. Development & Verification

```sh
npm run typecheck
npm test
npm run build
```

Rust desktop checks (inside `apps/desktop`):

```sh
cargo test
cargo build --release
```
