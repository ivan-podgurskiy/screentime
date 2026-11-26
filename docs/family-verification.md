# Verification record — 2026-11-26

## Personal-profile update

- `mix precommit`: **55 Phoenix tests passed**, with compile warnings treated as
  errors, dependency-lock check and formatting. Upstream Python: **109 passed**.
- Added per-member credentials and database-backed revocable browser sessions.
  Old shared-password sessions and credentials no longer grant adult access.
- Adult query scope includes self and children in the same family; child scope
  includes self only. Members/devices/apps/session history and totals are scoped.
- Security regressions cover forged URL/event/session role, another adult's
  privacy, stale actor credentials, reset revocation, profile switch revocation,
  explicit adult enrollment, private native signing secret and POST fallback.
- Actual Docker upgrade migrated existing demo history without deleting it;
  a fresh operator-only secret enrolled Alex once. Subsequent restarts preserved
  personal credentials. Operator recovery of a second existing adult passed.
- Browser: Alex shows Alex/Emma/Noah and 92h58m; Emma shows only Emma and 36h56m.
  Forged member ID did not broaden her report. Her profile page has no create
  form. A second-tab child login replaced an open adult view with the child.
- Mobile profile width 390px equals viewport width. Without JavaScript, the
  password form submitted POST `/profiles`, with no password in its URL.
- Synthetic importer → bridge → PostgreSQL smoke still passes with scoped
  analytics. Physical Mac/iPhone and live Home Assistant remain unverified.

The remaining sections record the initial vertical-slice verification.


## First working vertical slice

- Upstream baseline before changes: **95 Python tests passed**.
- Final `.venv/bin/pytest -q`: **109 passed**.
- Final `python3 scripts/family_mix.py test --warnings-as-errors`: **30 passed**.
- `mix format --check-formatted` and `git diff --check`: passed.
- Docker multi-stage Phoenix release built with `mix compile --warnings-as-errors`;
  runtime is non-root. Compose successfully started PostgreSQL and dashboard,
  applied all three migrations, and explicitly seeded 600 fictional sessions.
- Existing collector files, LICENSE and THIRD_PARTY_NOTICES have no diff against
  upstream baseline. Geist font license retained in static fonts directory.

## Live integration smoke

`.venv/bin/python scripts/family_smoke.py` passed against the running release:
unchanged upstream importer → private synthetic SQLite → bridge → device-token
API → PostgreSQL → analytics. Three deliveries (including replay and a 90→120
second correction) left one 120-second session. The script removed only its
own uniquely named temporary household. No Apple stores were accessed by this test.

## Browser checks

Verified the actual Compose release on <http://localhost:4100>:

- Password login and connected LiveView websocket.
- Seven-day family device time **92h 58m**; selecting Emma changes it to
  **36h 56m**. Selecting just Emma's iPhone sets overlap to **0m**.
- Desktop native sign-out returns to login; reopening `/` requires login.
- At 390px width, document width is 390px; mobile sign-out is visible and works.
- Browser console contains no warnings or errors during the checked flows.
- Synthetic-data notice and unvalidated-collection notice remain visible.

Port 4000 was already allocated by another local service. The ignored local
`.env` selects host port 4100 and matching allowed websocket origins; repository
Compose defaults remain configurable with a default of 4000. PostgreSQL is
loopback-only on 55432. The screenshot in `docs/images/family-dashboard.png`
contains only fictional seeded data.

## Independent review and fixes

An independent read-only review identified six issues. Regression checks exposed
and then verified fixes for: long upstream intervals, connected login expiry,
missing native sign-out behavior, duplicate device tokens, concurrent snapshot
regression, and source errors masked as empty stores. Also verified explicit
parent role provisioning and source-neutral sidebar copy. Delivery serialization
requires one authoritative SQLite collector per physical-device token.

## Physical collection gate: BLOCKED

Latest probe: **2026-11-26 14:17:27 UTC / 17:17:27 Europe/Istanbul**.
Both Mac knowledgeC and iPhone Biome paths returned `blocked_full_disk_access`,
including a read-only execution outside the filesystem sandbox. No settings,
permissions, accounts or protected databases were modified. The user indicated
they would enable access; successful access and controlled UI comparisons have
not yet been observed. No real usage records have been imported into the dashboard.

Real Mac/iPhone interval accuracy, child-account availability, iCloud latency,
OS compatibility and live Home Assistant delivery remain **unverified**.
Synthetic integration tests do not clear that gate. Follow
[the physical-device protocol](family-upstream-audit.md#required-physical-validation-protocol)
before expanding collection support.
