# Upstream inspection and collection limitations

Inspected 2026-11-26, commit `c25696a3ddac32058ae809f63c04e2bfc0c8dc0f`.

## Provenance and license

Requested repository: <https://github.com/ivan-podgurskiy/screentime>.
GitHub identifies it as an existing fork of
<https://github.com/nichtlegacy/screentime>. This implementation reuses that fork
on branch `family-analytics`; it does not create a competing repository or
rewrite history. The checkout retains `origin` (the user's fork) and `upstream`
(the original project). Original `LICENSE` is MIT, copyright 2026 nichtlegacy.
It is preserved verbatim, as is `THIRD_PARTY_NOTICES.md`, which includes the MIT
notice for the vendored CCL Forensics SEGB parser. Dashboard fonts reuse the
upstream Geist assets and retain `OFL.txt`. New prototype code uses the repository's
MIT license. Python collector/source files are unchanged.

## Existing architecture

Python 3.11+ package `screentime-exporter` 2.0.0; CLI and a macOS launchd agent,
normally every 15 minutes. Dependencies: requests; optional MCP support. Sources
return `Device` and `UsageEvent` records. Importer stores UTC intervals and opaque
source state in a local SQLite database, upserts by device/start/bundle identity,
and rebuilds affected local-day aggregates. Optional exporters send aggregates
and intervals to InfluxDB/Grafana and Home Assistant; CLI/MCP read SQLite.
App taxonomy has local overrides, a shipped catalog, installed-app discovery,
and an optional Apple App Store lookup cache.

Relevant inspected files: `src/screentime/sources/{knowledgec,biome}.py`,
`src/screentime/{importer,db,aggregates,config,cli,health,taxonomy,homeassistant}.py`,
`docs/{architecture,setup,home-assistant}.md`, `LICENSE`, `THIRD_PARTY_NOTICES.md`.
Baseline test result before changes: **95 passed**.

## Data collection mechanisms

| Source | How it works | What must be true |
| --- | --- | --- |
| This Mac | `KnowledgeCSource` reads `/app/usage` in `~/Library/Application Support/Knowledge/knowledgeC.db`; local rows only. Copies DB/WAL to a private temporary directory and queries the copy, retrying inconsistent copies. Native IOPlatformUUID identifies the Mac. | Screen Time actually records intervals; the responsible process has Full Disk Access. |
| iPhone / iPad | `BiomeSource` reads iCloud-synced `~/Library/Biome/streams/restricted/App.InFocus/remote/<UUID>` SEGB records. Parses focus/loss protobuf fields and stitches closed intervals; names/models come from local Apple peer metadata. | Same Apple Account, Share Across Devices enabled, iCloud sync reaching the Mac, readable stores and compatible record format. |

Neither source writes to Apple's stores. The bridge reads **only the collector's
SQLite output**, never Apple's databases. Docker runs analytics, not collection:
a Linux container cannot replace a macOS process authorized to read these stores.

## Limits that affect a family product

- **Separate Apple Accounts:** upstream documents same-account iCloud syncing.
  A parent's Family Sharing Screen Time UI does not prove that a child's raw
  App.InFocus records are present in the parent's Biome store. No cross-account
  or Family Sharing API extraction is implemented or claimed. Collect from each
  appropriately authorized Mac/account where records actually exist, or defer
  that member. Do not sign children into another account to manufacture access.
- **Private storage formats:** these are undocumented Apple stores, not a stable
  Screen Time export API. macOS/iOS updates, SEGB changes, missing peer models,
  pruning and retention can produce missing or misclassified records.
- **Not real-time:** launchd intervals, delayed iCloud sync, and open focus
  intervals create latency. Biome emits an interval once it closes; unknown
  iOS peer models cannot establish that the physical device was an iPhone.
- **Not a usage ground truth:** foreground focus intervals can differ from
  Apple's UI totals, which may use different deduplication, exclusions and sync
  windows. Idle/sleep behavior and late source updates require physical checks.
  This is analytics, not parental enforcement or content surveillance.
- **No public general-purpose iPhone export added:** Apple FamilyControls and
  DeviceActivity have their own authorization, entitlements and privacy model.
  Building an approved native integration is a separate gated investigation;
  it would not justify escaping an extension sandbox or extracting hidden data.
- **Consent and permissions:** use explicit household agreement and an owner-
  approved device assignment. Full Disk Access and Local Network permissions
  must be granted through system settings by the operator; a sandbox escalation
  is not permission to bypass TCC, disable SIP, or grant access programmatically.
- **Optional network disclosure:** upstream App Store lookup is on by default
  and sends bundle IDs and storefront country to Apple. Disable `[lookup]
  enabled = false` for the strict local-only configuration. iCloud transport is
  Apple's prerequisite; this project does not make it local. Influx, HA and MCP
  are optional and are not enabled by the dashboard.

## Observed physical-device validation

Initial read-only probe on this host, **2026-11-26 13:50 UTC / 16:50 Europe/Istanbul**:

| Target | Result | Real intervals validated? |
| --- | --- | --- |
| Mac knowledgeC | `PermissionError` → `blocked_full_disk_access` | No |
| Synced iPhone Biome | `PermissionError` → `blocked_full_disk_access` | No |

The same denial was reproduced at **17:17:27 Europe/Istanbul**, including
a read-only execution outside the filesystem sandbox.

No grant was changed, no protected data copied, no Apple Account accessed,
and no substitute extraction attempted. `scripts/validate_family_sources.py`
repeats the probe through the unchanged upstream sources and prints only counts,
latest timestamp and state. Exit 0 means **recent Mac and identified iPhone
intervals observed**, not agreement with Apple's UI. iPad-only or unknown-model
peers cannot satisfy the iPhone gate. The first slice uses synthetic data while
this gate remains blocked. Do not expand physical-device support or claim a
working child data pipeline until the protocol below is completed.

## Required physical validation protocol

1. Obtain device-owner/guardian authorization and age-appropriate assent. Agree
   on collected fields (app identifier, device, start/end) and deletion/retention.
2. In system settings, grant Full Disk Access to the terminal/responsible Python
   process deliberately; restart it. Enable Screen Time and Share Across Devices
   on the same-account Mac and iPhone. Never alter TCC databases or use an
   unrelated already-privileged process as a workaround.
3. Run `uv sync --group dev`, then `.venv/bin/python scripts/validate_family_sources.py`.
   Record OS versions and redacted output locally. Missing/denied/empty/stale
   records are failed gates, not a successful empty dataset.
4. On each physical device, open a chosen app for a measured 5–10 minutes, switch
   away to close the interval, and record wall-clock times. Repeat with 2 minutes
   of simultaneous use of both devices and an idle/sleep period. Allow iCloud and
   one or more collection cycles to catch up; report measured latency.
5. Run unchanged `screentime sync` with the private local config. Compare intervals
   and device IDs to the controlled observations and the per-device Screen Time
   UI, in the same timezone/date window. Explain discrepancies; do not assert a
   tolerance before seeing the source behavior. Unknown iPhone classification,
   missing intervals, or implausible open/idle durations keep the gate closed.
6. Explicitly assign these observed device IDs to their consenting owners, deliver
   to a **non-demo** household, and compare API/session/chart totals. Repeat a
   delivery and verify no duplication; disconnect analytics and verify collector
   SQLite continues recording, then reconnect and recover.
7. Validate a child's distinct Apple Account separately, without assuming Family
   Sharing exports raw intervals. If no authorized readable source exists, record
   it as unsupported and stop that expansion.

Record reviewer/date, OS versions, source platform, observed app-switch interval,
latency, UI comparison, overlap result and disposition. Keep raw identifiers and
real usage out of Git, screenshots, issues and demo fixtures.
