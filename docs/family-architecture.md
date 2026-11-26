# Family prototype architecture

```mermaid
flowchart LR
  A[Apple stores on authorized Mac] --> B[Unchanged upstream collector]
  B --> C[(Private SQLite)]
  C --> D[Explicit device mapping / read-only bridge]
  D -->|Device token / repeatable JSON batches| E[Phoenix ingestion API]
  E --> F[(Local PostgreSQL)]
  F --> G[Timezone-aware analytics]
  G --> H[Password-protected LiveView dashboard]
  C -. opt-in upstream sink .-> I[Home Assistant]
```

Collection, delivery, analytics and presentation have separate boundaries.
An unavailable dashboard does not interrupt collection. The bridge has no
persistent delivery cursor: a separate per-database process lock serializes delivery, and it replays a consistent collector snapshot in
500-row batches. PostgreSQL upserts `(device_id, external_key)`; corrections
replace start/end/application. Failed batches roll back atomically. A later retry
replays all rows, including late corrections. This deliberately favors correctness
for the prototype over large-history bandwidth. No network listener or dependency
on Phoenix is added to the collector.

## PostgreSQL model

| Domain | Ecto module | Ownership and identity |
| --- | --- | --- |
| Family | `Family.Household` | Unique slug, name, IANA timezone, synthetic flag |
| Member | `Family.Member` | Family FK, explicit name/role, salted password hash and credential version; unique family/name |
| Device | `Family.Device` | Member FK, platform/name, SHA-256 ingestion token hash; unique member/name |
| Application | `Family.App` | Family FK and unique family/bundle ID; display name/category |
| UsageSession | `Family.UsageSession` | Device/app FKs, upstream key, UTC start/end; unique device/key |

`Family.App` avoids conflicting with the OTP `Family.Application` module.
No birth date, content, keystrokes, browsing URL, Apple password or Apple token
is collected. A device token supplies device/member/family ownership server-side;
client ownership fields are ignored. Applications are scoped to families so
one token cannot overwrite another household's taxonomy. Tokens can be revoked
without deleting history. Reprovisioning the same named device rotates its token.
Reassignment of historical ownership is intentionally not a UI operation.

## Semantics

Intervals are UTC and half-open `[start, end)`. API accepts explicit ISO-8601
offsets, nonempty bounded fields, 1–1000 sessions per request, and positive
intervals compatible with upstream output. Request body limit is 1 MB. Malformed or
oversized records reject the batch without partial writes. Application and
interval upserts plus the device's ingestion timestamp commit together.

- **Device time:** duration of the union on each device, summed across devices
  and people; duplicate overlapping app records on one device count once.
- **Active time:** union of intervals per member, summed across members.
- **Overlapping usage:** time with at least two distinct devices active for the
  same member, summed across members; three devices still count that minute once.
- Filters by member, device and application constrain all metrics together.
  Consequently selecting just one device makes device overlap zero.
- Daily totals clip at household-local midnight. Hourly totals combine the
  same local hour across the chosen days, including both occurrences at a DST
  fall-back. Spring-forward hours are empty. Charts are totals, not averages;
  the daily-average card divides by the number of selected calendar dates.
- Session table shows the latest 50 matching **full** sessions, while chart
  metrics clip sessions to the selected reporting range.

A sweep-line counts distinct active device IDs per member. Local bucket
boundaries come from the IANA timezone database, handling ambiguous/gap hours.
Reports query only overlapping intervals in the selected 1/7/14/30-day window.
They currently load that range into memory. This is a small household prototype;
large histories/high event rates need measured query plans, an ended-at index
and database-side bucketing/preaggregation before broader deployment.

## Access and deployment

One configured household per dashboard instance (`FAMILY_SLUG`); the data model
supports multiple independent households. Every login belongs to a member:
adults can query self plus children; children can query self only. Other adults'
usage stays private. `Family.Scope` constrains all analytics, application/device
inventories, sessions and profile operations. Role comes from PostgreSQL, never
a client-supplied field. Auth revalidates HTTP and LiveView callbacks against
the current credential version and a hashed revocable browser session in
`profile_sessions`. Login expires after 12 hours; switch/logout revokes the
previous browser session, and password changes revoke the member's sessions.
Credential mutations lock/revalidate the actor before committing. Personal
passwords use PBKDF2-HMAC-SHA256 (600,000 iterations, fresh 16-byte salt).
Bootstrap uses a fresh operator-only secret once, not the legacy shared password.
Local operator enrollment can recover existing adults without allowing peer
adults to view or reset each other. CSRF-protected password forms use POST even
before LiveView connects. Development and Docker use the generated signing key.
API credentials are per device and hashed at rest; redirects
are forbidden by the sender. Plain HTTP is accepted by the bridge on loopback
only; other origins require HTTPS.

Compose publishes dashboard and PostgreSQL on loopback, persists PostgreSQL in a
named volume, waits for DB readiness and applies migrations on boot. Containers
never mount Apple stores. The Phoenix runtime runs as a non-root user. Generated
secrets and collector mappings stay outside Git. No automatic demo seeding occurs
on application startup. PubSub refreshes the dashboard after committed ingestion.
The timezone data updater is disabled to avoid automatic network calls; rebuild
with updated dependencies to refresh IANA rules.

A LAN/reverse-proxy deployment needs an explicit TLS/access-control design and
updated allowed origins. Do not expose the local prototype directly to the
internet. Backups and retention are operator-managed in this slice. Revoking
collection does not erase already-collected data; deletion instructions are in
the setup guide. The optional Home Assistant integration is the existing
upstream sink; its sensors are per collector/device, not newly implemented
cross-household PostgreSQL sensors.
