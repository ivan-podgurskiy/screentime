# Family Screen Time Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans inline. Steps use checkbox syntax.

**Goal:** Run the existing collector → SQLite bridge → authenticated API → PostgreSQL → LiveView slice locally.

**Architecture:** Collector remains upstream-owned and unchanged. A separate bridge reads its SQLite snapshot and delivers repeatable device-scoped batches. Phoenix owns household data and reporting.

**Tech Stack:** Python 3.11+, Elixir 1.18, Phoenix LiveView, Ecto, PostgreSQL 16, Docker Compose.

**Spec:** docs/superpowers/specs/2026-11-26-family-design.md

## Global Constraints

- Preserve upstream license, notices, history, and collector source files.
- No Apple security bypasses; real-device collection remains gated on validation.
- Local-first, explicit consent and assignment, separate demo household.
- UTC half-open sessions; IANA timezone reports; device-scoped ingestion secrets.

## Review Focus

- Token cannot inject records into another device or family.
- Network failure/replayed batches cannot lose sessions or inflate counts.
- Midnight, DST, and overlapping apps on one device cannot inflate device overlap.
- Empty or denied Apple stores must not be reported as validated.
- Demo sessions must never be presented as collected observations.

## Task 1: Collection boundary

Files: `src/screentime/family_bridge.py`, `scripts/validate_family_sources.py`, `tests/test_family_bridge.py`.
Consumes upstream `devices` / `screen_events` SQLite tables. Produces JSON batches
`{sessions: [{external_key, bundle_id, title, category, started_at, ended_at}]}`.
- [x] Write and run failing read-only conversion, explicit-device, replay/error, and URL validation tests.
- [x] Implement read-only, bounded, repeatable export with no persistent delivery cursor.
- [x] Run upstream plus new Python tests; expect all passing.

## Task 2: Persistence, ingestion, analytics

Files: `family_dashboard/mix.exs`, config, migrations, `lib/family/*.ex`, `test/family/*`.
Consumes bridge batches authenticated by device token. Produces scoped PostgreSQL
records and `Analytics.report(family_id, filters)` for the dashboard.
- [x] Write and run failing interval and ingestion tests.
- [x] Implement schemas, database constraints, provisioning, transactional upserts,
  timezone-aware bucket splitting and distinct-device sweep-line analytics.
- [x] Run `mix test`; expect isolation, replay, invalid-batch rollback and boundary tests passing.

## Task 3: Running dashboard and delivery

Files: `lib/family_web/*`, assets, LiveView tests, Dockerfile, root Compose, seed,
`.env.example`, `docs/family-*`, README.
- [x] Write and run failing login and interactive-filter LiveView tests.
- [x] Implement responsive dashboard, source labels, filters, trends, hourly activity,
  app/device breakdowns, session list, and live refresh on ingestion.
- [x] Add deterministic synthetic seed and explicit device provisioning task.
- [x] Run Python/Elixir suites, Compose validation/build, HTTP and browser smoke checks.
- [x] Document observed verification results and real-device gate; preserve attribution.

## Execution ledger

- Initial probe: both stores denied by macOS privacy controls. No bypass attempted.
- Ruling: reuse the already-existing user fork and create branch `family-analytics`;
  a second GitHub fork in the same network/account is unnecessary.
- Ruling: user explicitly requests implementation, so no planning approval pause.

- Task 1 complete: read-only bridge, explicit IDs, distinct tokens, replay/error
  behavior and source diagnostics covered; Python suite 109 passed.
- Task 2 complete: transactional scoped ingestion, provisioning and interval
  analytics covered; complete Phoenix suite 30 passed.
- Task 3 complete: Docker release compiled with warnings as errors; Compose
  startup/migrations/seed verified; browser login, live filters, logout and
  responsive viewport checked; synthetic importer→SQLite→API→PostgreSQL smoke
  passed (3 deliveries, 1 stored corrected 120-second session, fixture removed).
- Review: independent requesting-code-review agent found six actionable issues.
  Fixed through failing regression checks: long upstream intervals, live-session
  expiry, native logout, duplicate mappings, serialized snapshot delivery and
  swallowed source warnings. Also fixed parent role display and source-neutral
  sidebar copy. Mobile logout visibility caught by browser QA and corrected.
- Ruling: use a per-database bridge lock instead of adding source revision state;
  one authoritative collector per device token is required and documented.
- Ruling: dashboard is a one-household local prototype; account management,
  enforcement, new Apple extraction and PostgreSQL-backed HA sensors remain
  outside this slice. Physical-device validation remains a separate blocked gate.
- Ruling: host port 4000 was occupied; the ignored local .env selects 4100.
