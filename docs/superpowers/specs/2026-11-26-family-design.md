# Family Screen Time: first vertical slice

The requested outcome is a local household dashboard backed by Phoenix LiveView
and PostgreSQL, reusing the existing macOS collector. This slice is bounded by
the real-device validation gate: no new Apple extraction mechanism, child-account
scraping, mobile app, enforcement, or cloud service is introduced.

## Approach

Keep the upstream Python sources and SQLite pipeline unchanged. A separate,
read-only SQLite bridge sends explicit device mappings to a token-authenticated
Phoenix endpoint. PostgreSQL stores Family, Member, Device, Application, and
UsageSession; LiveView reads those records through a separate analytics module.
Directly reading Apple's stores in Phoenix would duplicate collection; replacing
the upstream app with Grafana would not satisfy the requested LiveView stack.
The SQLite/API boundary preserves offline collection and independently retryable
delivery. This approach is the implementer's choice under the user's explicit
instruction to build the first slice without stopping at planning.

One household per running dashboard; configured household slug, password login,
per-device revocable ingestion tokens, loopback-only published ports. Demo and
real households remain distinct. No public hosting. Optional Home Assistant
continues through the existing, explicitly configured upstream sink.

## Data and analytics

Every device belongs to an explicitly assigned member, who belongs to a family.
Application identity is bundle ID. Session identity is device plus upstream event
key; replay updates corrected intervals. UTC intervals are half-open. Reports
clip to local date boundaries and hourly buckets in the family's IANA timezone,
including DST. Show device-seconds (sum), active time (union per member), and
overlapping-device time (at least two distinct devices for the same member).
Filter by member/device/app; daily trends and hourly activity use the same scope.

## Collection gate

Upstream is MIT, copyright 2026 nichtlegacy. Preserve LICENSE and third-party
notices and git history. Both protected Apple stores returned PermissionError
during the initial 2026-11-26 probe. Actual Mac and iPhone collection is BLOCKED,
not verified. A repeatable probe must distinguish denied, absent, empty, stale,
and observed events; observing events alone is not a comparison with Apple's UI.
Separate child Apple Accounts are not established by upstream's same-account
iCloud mechanism. Proceed only with synthetic bounded prototype functionality
until an authorized operator validates both physical devices.

## Acceptance

Docker Compose runs PostgreSQL and the password-protected LiveView dashboard.
An explicit seed command creates synthetic household history. Tests cover
upstream compatibility, read-only bridge/replay, API validation and isolation,
time clipping/DST, distinct-device overlap, filters, and LiveView interaction.
Document setup, consent, device assignment, deletion, limitations and validation.
