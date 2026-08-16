# Padosi

A hyperlocal community platform connecting individuals, local businesses, and residential
communities. Every feature answers one question: *"Is this happening near me, right now, and
can I trust it?"*

> **Rebrandable:** "Padosi" is a working name. It appears only in branding/config files,
> never in feature logic.

## Features

| Module | What it is |
|---|---|
| **Nearby Right Now** | Live, short-lived, geotagged local feed (traffic, civic issues, utilities, events). Posts auto-expire and are only visible within a radius. Realtime via Supabase Realtime. |
| **Verified Help** | Community-verified local service directory (cooks, tutors, plumbers…). Trust shown as "Verified by N neighbors", not vague star averages. |
| **Need It Now** | Urgent walking-distance request board: borrow/lend, ride shares, spare tickets. Per-post chat threads, prominent distance badges. |
| **Search** | One box across all three modules — finds alerts, requests, and providers near you (`/search`). |
| **Save & share** | Bookmark posts/requests/providers (`/saved`, device-local) and share any alert via the native share sheet or clipboard. |
| **Dark mode** | System-aware light/dark theme with a header toggle (persisted). |
| **Notifications** | Header bell with unread badge — replies, confirms, and reviews deep-link to the source. |
| **Locality switcher** | Browse another locality's feed/requests/directory from the header (desktop) or feed page (mobile). |
| **Post detail page** | Dedicated URL per alert (`/posts/:id`) — shareable, with confirm/resolve/report actions. |
| **Installable PWA** | Manifest + generated icons + network-first service worker (production only; dev never caches). |
| **User-to-user chat** | Private neighbour inbox (`/messages`) with unread badges, delivered live via Supabase Realtime. Accepting a booking opens a chat automatically. |
| **AI assistant** | Floating helper chat bubble — finds providers, live posts and open requests near you, and answers how-to questions (no external AI key needed). |
| **Area map** | Grounded Leaflet/OpenStreetMap view (`/map`) of nearby pulses, requests and providers with distance chips and detail popups. |
| **Service bookings** | In-app contact requests on provider profiles; providers accept/decline from a bookings inbox on their profile. |
| **Admin Portal** | A dedicated, separate admin experience at `/admin` — its own login, sidebar layout and no customer nav. Platform super-admin + locality-scoped society (RWA) dashboards with Recharts analytics and moderation. |

## Stack

- **Frontend:** React 19 + TypeScript (strict) + Vite + Tailwind CSS v4 + TanStack Query
- **Backend:** Supabase (PostgreSQL + PostGIS, Auth, Realtime, RLS)

There is **no** FastAPI, SQLAlchemy, Alembic, Redis, Celery, WebSocket, or Docker anywhere in
the stack. Everything runs from the browser directly against Supabase with Row Level Security
enforcing permissions.

## Architecture

```
React + TypeScript + Vite (PWA)
        │
        ├── supabase.auth            → authentication (login, signup, reset, sessions)
        ├── PostgreSQL + PostGIS     → data + radius queries (RPCs: feed_list, providers_list…)
        ├── Row Level Security       → authorization (users, admins, community/RWA)
        ├── Supabase Realtime        → live feed posts + chat messages
        └── Supabase Auth admin API  → dev seed script only (service-role key, never in the browser)
```

### Repository layout

```
├── frontend/          React + Vite app (design tokens in src/styles/theme.css)
├── supabase/
│   ├── migrations/    0001 schema → 0002 functions/RPCs → 0003 RLS → 0004 localities → 0005 optional pg_cron
│   └── seed.mjs       dev demo data (see below)
├── design-reference/  Ground-truth UI mockups (Google Stitch) — source of truth for styling
└── docs/              ARCHITECTURE.md
```

## Prerequisites

- Node.js 20+ (npm)
- A Supabase project (free tier is fine) — <https://supabase.com>

## Supabase setup

1. **Create a project** and note the URL + anon key
   (Dashboard → Project Settings → API).
2. **Enable PostGIS** (Database → Extensions → `postgis`).
3. **Run the migrations.** Easiest: paste each file from `supabase/migrations/` into
   the SQL editor (Dashboard → SQL Editor) in order, or run them via the Supabase CLI:

   ```bash
   supabase db push   # needs the CLI linked to your project
   ```

4. **Enable Realtime** on the tables the app uses for live updates
   (Database → Replication → enable `feed_posts` and `messages`). The migration
   already adds them to the `supabase_realtime` publication, but double-check
   Replication is on in your project.
5. **(Optional) Email confirmation:** for local development you can disable
   "Confirm email" under Auth → Providers → Email. With it on, signup sends a
   confirmation email instead of signing the user in immediately.
6. **(Optional) pg_cron** for the tidy-up jobs: enable the `pg_cron` extension,
   then run `supabase/migrations/0005_maintenance.sql`. Everything still works
   without it (expiry is filtered at query time).

## Environment variables

Copy `frontend/.env.example` → `frontend/.env` and fill in:

```
VITE_SUPABASE_URL=https://<project-ref>.supabase.co
VITE_SUPABASE_ANON_KEY=<anon public key>
```

The anon key is safe for the browser. The **service-role key must never appear in
frontend code** — it is only used by the dev seed script (see below).

## Local development

```bash
cd frontend
npm install
npm run dev        # http://localhost:5173
```

### Dev seed (demo accounts + content)

Demo users are NOT baked into the app or the migrations — they are created by an
isolated script that uses the service-role key, so production UI never shows
demo credentials.

```bash
# frontend/.env needs:
#   VITE_SUPABASE_URL=…
#   VITE_SUPABASE_ANON_KEY=…
#   SUPABASE_SERVICE_ROLE_KEY=…   (Settings → API → service_role — dev only)
npm run seed:supabase
```

The script creates the demo accounts (`demo@`, `provider@`, `society@`, `admin@`,
plus a few neighbours) and sample feed posts, requests, providers, a DM thread and a
booking. All share the dev password `password123` — this is dev-only convenience;
nothing in the app's UI or source references these accounts.

## Admin setup

The Admin Portal lives at `/admin` and is a completely separate experience:

- Signed-out visitors to `/admin` see **only the Admin Login** (no customer nav,
  no demo accounts, no signup).
- Signing in verifies the account's role through Supabase Auth + the database.
  Only `admin` (platform super-admin) and `community` (RWA/society) roles may enter.
- Normal users are denied with a generic message — nothing about who *can* enter is
  revealed.

To grant admin or community access, sign in as an admin, open **Admin → Users**, and
change the account's role. Public signup only allows `individual`/`business` roles —
self-selecting `community`/`admin` is blocked by both the UI and the database.

## Production deployment

Static hosting (Vercel, Netlify, Cloudflare Pages, or any static host):

```bash
cd frontend
npm ci
npm run build      # outputs to frontend/dist
```

Deploy `dist/` and set the two `VITE_SUPABASE_*` env vars on the host. Set the
site URL in Supabase (Auth → URL Configuration) to your deployed domain so
password-reset emails redirect correctly.

## Security notes

- **Authorization is enforced by the database**, never by the frontend. Every
  table has Row Level Security; admin/community RPCs verify the caller's role
  server-side (`security definer` with explicit checks).
- **No role spoofing.** The browser cannot change its own role, verification
  flags, or another user's data — RLS policies and a trigger block it.
- **Private data stays private.** Conversations/messages are visible only to
  participants; bookings only to the customer and the provider; reports only to
  admins.
- **Geo queries run in PostGIS** (`ST_DWithin`), never reimplemented in the browser.
- **No secrets in the repo.** Only the anon key reaches the browser; the
  service-role key is used solely by the local seed script.

## Documentation

- `docs/ARCHITECTURE.md` — system design, data model, RPCs, realtime flow, security model
- `supabase/migrations/` — the complete schema, functions and RLS policies

## Deployment

This repository contains two frontends. Decide which one you are deploying:

### 1. Supabase SPA (repo root) — deploy to Vercel

The Vite app at the **repo root** (`src/`, `package.json`) is a self-contained
SPA backed by **Supabase** (auth, Postgres, storage). It deploys directly to
Vercel as a static site — no server needed.

- **Framework preset:** Vite (auto-detected)
- **Build command:** `npm run build` (runs `tsc -b && vite build`)
- **Output directory:** `dist`
- **SPA routing:** `vercel.json` rewrites all paths to `/index.html`, so direct
  navigation to `/login`, `/nearby`, `/help`, `/admin`, etc. never 404s.
- **Environment variables** (set in Vercel → Project → Settings → Environment
  Variables):
  - `VITE_SUPABASE_URL` — Supabase project URL
  - `VITE_SUPABASE_ANON_KEY` — Supabase anon/publishable key (browser-safe)

> `VITE_*` vars are inlined at build time — set them **before** the build runs
> (or trigger a redeploy after adding them). The anon key is safe to ship to
> the browser; never expose the `service_role` key (it is only used by
> `scripts/seed-supabase.mjs` via `SUPABASE_SERVICE_ROLE_KEY`, dev-only).

### 2. FastAPI full-stack app (`frontend/` + `backend/`) — host the backend separately

The `frontend/` app talks to the FastAPI backend (`backend/`) over REST
(`/api/v1`) and WebSocket (`/ws`). The backend needs **PostgreSQL + PostGIS**,
**Redis** (cache / Celery broker / WS pub-sub) and **Celery** workers — this
stack **cannot run on Vercel serverless**. Deploy the backend on a platform
with persistent processes (Render, Railway, Fly.io, a VPS, or the included
`docker-compose.prod.yml`) and host the SPA on Vercel with:

- **Build command:** `npm run build` (run inside `frontend/`)
- **Output directory:** `frontend/dist`
- **Environment variable:** `VITE_API_URL` — the deployed backend's API base,
  e.g. `https://api.example.com/api/v1` (defaults to `/api/v1`, same-origin).

Backend requirements (`backend/.env.prod.example`):

| Variable | Purpose |
|---|---|
| `APP_ENV` | `production` disables dev conveniences (seed data) |
| `DATABASE_URL` | `postgresql+asyncpg://…` Postgres with **PostGIS** extension |
| `REDIS_URL` | Redis instance (cache, Celery broker, WS pub-sub) |
| `JWT_SECRET` | **Set a long random value in production** |
| `CORS_ORIGINS` | Must include the SPA origin, e.g. `https://yourapp.vercel.app` |
| `SEED_DEMO_DATA` | `false` in production |

Run migrations before first start: `alembic upgrade head`, then launch
`uvicorn app.main:app` plus the Celery worker/beat (see `docs/ARCHITECTURE.md`).
The live-feed WebSocket connects to the **same host** as the SPA
(`<origin>/ws/feed`), so route `/ws` to the backend via a reverse proxy
(nginx/gateway) or disable realtime (feed still works via polling).

## Engineering standards (non-negotiable)

1. TypeScript strict — no `any`, no `as any` without a documented reason.
2. No silent failures — every data call handles loading/error/empty states (React Query).
3. No hardcoded secrets/URLs — `.env` + `.env.example` only.
4. Every schema change is a Supabase migration (numbered files in `supabase/migrations/`).
5. Geo queries use PostGIS functions (`ST_DWithin`), never manual lat/lng math in JS.
6. Accessibility basics: semantic HTML, contrast-safe palette, keyboard-navigable forms.
