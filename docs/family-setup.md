# Run the Family Screen Time prototype

This is a local prototype on top of the attributed MIT-licensed
[nichtlegacy/screentime](https://github.com/nichtlegacy/screentime) collector.
Start with the synthetic household. **Physical Mac and iPhone collection is not
validated:** both protected stores denied access on the development host.
See [the upstream audit and physical validation protocol](family-upstream-audit.md)
before connecting real devices or expanding collection.

![Synthetic Family Screen Time dashboard](images/family-dashboard.png)

## Docker demo

Requirements: Docker Desktop with Compose; Python 3.11+ for generating secrets.
Run from the repository root:

```sh
python3 scripts/family_init.py
```

The newly generated `.env` contains a fresh `PROFILE_BOOTSTRAP_PASSWORD` for
the first adult. Keep it, `PGPASSWORD` and `SECRET_KEY_BASE` private. For an
existing checkout with the former shared password, run
`python3 scripts/family_profiles_init.py` once to add a **new** bootstrap secret;
the previous `DASHBOARD_PASSWORD` no longer authenticates anyone. The file is mode 0600 and Git-ignored; do not copy it
into issues or screenshots. Re-running the initializer preserves it.

```sh
docker compose up --build -d
docker compose exec dashboard bin/family_dashboard rpc 'Family.Households.seed_demo()'
```

Open <http://localhost:4000> and sign in as **Alex** using
`PROFILE_BOOTSTRAP_PASSWORD` from your private `.env`. The demo is the
fictional Morgan family, with Emma and Noah (children), Alex (parent), five
devices, seven applications and 30 days / 600 synthetic sessions. Re-seeding on
the same date does not duplicate sessions. Synthetic device records have no
collection tokens. Change the member, device, application, period and ending
calendar date to explore hourly activity, daily history and simultaneous devices.
Member cards filter the same report. The session table lists the 50 latest full
sessions matching the window.

Docker runs a compiled Phoenix LiveView release as a non-root user, with
PostgreSQL 16 and migrations applied at startup. No Apple stores are mounted in
containers. Database data persists in `family-screentime_family_pg`.
Only loopback ports 4000 and 55432 are published; leave that default in place.

```sh
docker compose ps
docker compose logs --tail 80 dashboard
docker compose stop                    # keep data and containers
```

If ports are already occupied, stop the other service or deliberately adjust
the `DASHBOARD_PORT` value in `.env` (for example `4100`); update
`ALLOWED_ORIGINS` to `http://localhost:4100,http://127.0.0.1:4100` and the bridge
origin consistently. The container always listens on its internal port 4000.
Changes to `.env` require `docker compose up -d --force-recreate dashboard`.
Do not change an existing database's `PGPASSWORD` without also rotating its
PostgreSQL role password; the initialization variable only applies to a new volume.

## Personal profiles and visibility

![Adult profile management](images/family-adult-profiles.png)

Each member signs in with their unique profile name and personal password.
Adults see **themselves and all children in their own family**; another adult's
activity is private. Children see **only themselves**. Device and application
inventories, hourly charts, totals and session history use the same server-side
scope; editing a URL or sending a hidden event does not broaden it.

Open **Manage profiles** as an adult to create a Child or Adult profile. Set a
personal password for the existing demo children Emma and Noah using their
profile cards. There are no public or default child passwords. Children can
open **My profile** and change only their own password; they cannot create
profiles, change roles, or reset anyone else's credentials. Adults can reset
their own password or a child's, but cannot reset another adult's password.

Passwords use PBKDF2-HMAC-SHA256 with 600,000 iterations and unique random salts.
PostgreSQL stores salted hashes, not plaintext passwords. A password reset
revokes that profile's browser sessions immediately. Switching profiles on a
shared browser revokes the old browser session, including its other live tabs.
Other devices keep their separate sessions. Login lifetime remains 12 hours.

Bootstrap runs once for the configured household and initializes its first
existing adult. It uses the new operator-only secret, **never** the former
shared dashboard password. Later restarts cannot restore it after a personal
password change. Old shared sessions are invalidated by this upgrade.

For a pre-existing second adult, a new household's first adult, or local
operator recovery, run:

```sh
python3 scripts/family_profile.py home Alex parent
```

This trusted local command prompts without echo, enrolls an existing profile
(or creates it in an existing family), preserves its role, and revokes its
old sessions. Use `child` instead of `parent` for a child's profile. The password
is sent through stdin to a private temporary file in the container, read by the
running release, and removed; it never appears in command arguments or URLs.
The command has no HTTP endpoint. An ordinary adult profile does not gain
access to another adult through this operator-only recovery path.

## Local Elixir development and tests

Requirements: Elixir 1.18 / OTP 27, uv, and the PostgreSQL Compose service.
The helper loads `.env` into child process environment variables without shell
interpolation or printing credentials.

```sh
uv sync --locked --group dev
.venv/bin/pytest -q

docker compose up -d db
python3 scripts/family_mix.py deps.get
python3 scripts/family_mix.py ecto.create
python3 scripts/family_mix.py ecto.migrate
python3 scripts/family_mix.py run priv/repo/seeds.exs
python3 scripts/family_mix.py test
python3 scripts/family_mix.py phx.server
```

Stop the dashboard container before starting the local server on the same port.
`family_test` is a separate SQL-sandboxed database. After the Compose stack is running, `.venv/bin/python scripts/family_smoke.py`
exercises the actual unchanged importer → SQLite → HTTP API → PostgreSQL path
with a uniquely named synthetic household, verifies replay and a corrected
interval, then removes only its own fixture household. It does not read Apple
stores. CI runs Python and Elixir
suites, the format check and the Docker build with synthetic fixtures only.

## Validate real sources first

Run the [controlled physical-device protocol](family-upstream-audit.md#required-physical-validation-protocol)
for the authorized Mac and same-account iPhone before treating source data as
validated. This command does not grant permissions or modify Apple's stores:

```sh
.venv/bin/python scripts/validate_family_sources.py
```

A missing store, missing peer metadata, denied path, source warning/error, no
intervals or stale intervals leaves the gate closed. Exit 0 establishes only
recent intervals from both identifiable device types; compare measured app
switches and the Apple UI as described in the protocol. The probe's redacted
counts can be kept locally; raw app and device identifiers should stay private.

Use the existing collector with a separate private config. For example, create
`family-collector.toml` **outside the repository**, mode 0600:

```toml
db_path = "~/Library/Application Support/screentime-family/collector.db"
timezone = "Europe/Istanbul"
[lookup]
enabled = false
```

No sinks are enabled in this config. Review any inherited `INFLUX_*` or `HA_*`
environment variables before running the upstream pipeline. The App Store
lookup is explicitly disabled for strict local-only operation.

```sh
SCREENTIME_CONFIG=/absolute/private/family-collector.toml .venv/bin/screentime sync
SCREENTIME_CONFIG=/absolute/private/family-collector.toml .venv/bin/screentime status
```

Keep the existing launchd mechanism if scheduled collection is wanted. Follow
upstream [setup](setup.md) for granting the responsible Python interpreter
Full Disk Access through system settings and for the 15-minute agent. This
prototype does not install an agent or grant system privileges automatically.

## Explicitly assign a real device

Only after source validation, provision a **non-demo** family and its consenting
member. Roles are explicit (`child` or `parent`); platforms are `mac`, `iphone`,
`ipad`, or `unknown`. Names do not automatically link to Apple Accounts.
Use the same IANA timezone for every device in one household.

```sh
docker compose exec dashboard bin/family_dashboard rpc 'Family.Release.provision(["home", "Emma", "child", "iphone", "Emma iPhone", "Europe/Istanbul"])'
```

This prints a private JSON object containing the server device ID and a one-time
ingestion token. Store it securely. The database holds only its SHA-256 hash.
Running the same command for the same member/device name rotates the token;
previous tokens stop working. Repeat for each physical device with its own token.
Local development equivalent:

```sh
python3 scripts/family_mix.py family.device home Emma child iphone 'Emma iPhone' Europe/Istanbul
```

Create `family-mapping.json` outside Git, mode 0600. Keys are the exact
**upstream device IDs** from the authorized collector's `screentime status`,
not the server's numeric IDs. Never infer owner names or assign all synced
peers to a child automatically.

```json
{
  "api_url": "http://127.0.0.1:4000",
  "devices": {
    "UPSTREAM_DEVICE_UUID": "PRIVATE_DEVICE_INGESTION_TOKEN",
    "mac:UPSTREAM_MAC_UUID": "A_DIFFERENT_PRIVATE_DEVICE_TOKEN"
  }
}
```

```sh
chmod 600 /absolute/private/family-mapping.json
.venv/bin/python -m screentime.family_bridge \
  --database "$HOME/Library/Application Support/screentime-family/collector.db" \
  --mapping /absolute/private/family-mapping.json
```

The bridge reads a consistent snapshot without mutating the collector. Unknown
IDs and duplicate tokens fail configuration validation. Every physical device
needs a distinct token and **one authoritative collector/bridge database**.
A separate bridge lock serializes delivery from that database, so an older
snapshot cannot race a newer correction. Retries replay all mapped records in
500-row batches; PostgreSQL upserts instead of duplicating. No cursor advances
on an error. Collection continues if analytics is offline; rerun delivery after
reconnecting. Multiple independent collector databases feeding the same token
are unsupported. If validation rejects a row, diagnose it explicitly; there is
no silent record dropping or dead-letter deletion.

If this household has no adult profile yet, enroll one with
`python3 scripts/family_profile.py home Alex parent` first.
Set `FAMILY_SLUG=home` in `.env` and recreate the dashboard container to view
this household, then sign in again. Demo records stay in their separate family.
“Collector data” means ingested intervals, not an assertion that the physical
validation protocol was completed. A child's separate Apple Account remains
unsupported until tested against an authorized readable source; Family Sharing
membership alone is insufficient.

## Optional Home Assistant

Reuse the upstream sink rather than adding a second HA implementation:

```toml
[home_assistant]
url = "http://your-home-assistant.local:8123"
entity_prefix = "family_screentime"
```

Supply `HA_TOKEN` through the private collector process environment, then run
`screentime run` with that config. This sends device/current-day sensors from the
collector directly to the explicitly configured HA instance, independently of
Phoenix. Follow [upstream Home Assistant documentation](home-assistant.md) for
sensor names and token setup. HA is disabled by default. No live HA server was
available for validation; upstream's mocked integration tests are retained.
Cross-family PostgreSQL-backed HA sensors are outside this first slice.

## Stop collection, revoke access, and delete data

Stop your collector agent using the upstream `screentime setup --uninstall`
with the exact private config/agent label you installed. Do not uninstall an
unrelated existing agent. Stop any externally scheduled bridge runs as well.
Revoke an ingestion token by numeric **server** device ID:

```sh
docker compose exec dashboard bin/family_dashboard rpc 'Family.Ingestion.revoke(123)'
```

Revocation preserves history. Delete a selected member and their device/session
history, after verifying its numeric ID and family in your local database:

```sh
docker compose exec db psql -U family -d family
```

```sql
SELECT m.id, m.name, f.slug FROM members m JOIN families f ON f.id = m.family_id;
-- Substitute the reviewed ID; do not paste an unreviewed example ID.
BEGIN;
DELETE FROM members WHERE id = YOUR_REVIEWED_MEMBER_ID;
COMMIT;
```

Cascading FKs delete that member's devices and usage sessions. To remove an
entire household including its application catalog, delete its reviewed row
from `families`; other households remain intact. Delete the private collector
SQLite database and its WAL/SHM files only after stopping collection, and remove
private mappings/backups according to your agreed retention policy. PostgreSQL
and collector copies are separate stores; deleting one does not erase the other.

`docker compose down` stops/removes containers and keeps the database volume.
`docker compose down --volumes` permanently deletes **all prototype PostgreSQL
data**, demo and real; run it only when that deletion is intended. No retention
scheduler, cloud backup, or automatic data deletion is configured by this slice.

## Scope and known limits

This is one household dashboard per running instance, with personal adult/child
accounts and a 12-hour login lifetime, including expiry of connected views.
Sign-out revokes its server session and disconnects views sharing that session.
Profile roles are chosen at creation; device token rotation cannot change them.
It is not a
production parental-control or account-management system. Do not expose it
publicly; LAN access requires explicit TLS, access controls and origin changes.
Reports load the selected bounded date range into memory. Bridge retries favor
correctness over bandwidth by replaying history. Long intervals accepted by
the upstream collector are preserved and clipped for reports, not silently
truncated. Backups, database retention and dependency/OS updates are operator
responsibilities. See [architecture](family-architecture.md) and
[the collection audit](family-upstream-audit.md) for the practical limits.
