# Profile access implementation plan

Goal: adults see themselves and children in their own family; children see only themselves.
The existing parent/child member role becomes the server authorization boundary.

- [x] Add per-member salted PBKDF2 passwords, login version, and one-time first-adult bootstrap.
  Use a newly generated PROFILE_BOOTSTRAP_PASSWORD for the first adult; never reuse the old shared credential.
- [x] Add a Scope module and require it for every analytics/options query; scope apps and devices too.
  An adult cannot read another adult's usage; foreign family IDs and client-supplied roles never grant access.
- [x] Load identity from the database in HTTP and LiveView authentication, revalidate callbacks,
  expire/revoke live sessions, and scope child refresh notifications to their own device usage.
- [x] Add personal login and profile UI: adults create adult/child profiles, visible profiles can
  receive new personal passwords; children may change only their own password and cannot create profiles.
- [x] Test account credentials, bootstrap, full visibility matrix, malicious URL/event/session values,
  password-reset revocation, and live refresh. Update existing tests and synthetic smoke caller.
- [x] Run mix precommit, Python suite, Docker build and browser adult/child checks. Update setup docs,
  commit and push the existing feature branch; keep collector and physical-validation gate unchanged.

Implementation choices: one configured household remains; login names are existing unique member names.
Use Erlang crypto PBKDF2-HMAC-SHA256 (600,000 iterations and fresh random 16-byte salt), no new dependency.
Every browser login is revocable in PostgreSQL, including old tabs during profile switches.
The initial adult is bootstrapped once for the configured household after migrations or explicit demo seed.
Access is enforced in queries and rechecked in LiveView callbacks, not by hiding profile cards alone.

Review rulings: use a new operator-only bootstrap secret rather than elevate the
old shared password. Provide explicit local operator enrollment for existing
adults; regular adults cannot read/reset another adult. Store browser session
token hashes and revoke on switch/logout, preserving other-device sessions.
Serialize credential writes with household/member row locks and reject stale
auth versions. Device provisioning cannot change an existing member's role.
Profile forms explicitly use POST, including before LiveView connects. Native
runtime uses the generated installation signing secret, same as Docker.

Verification: 55 Phoenix tests passed, including the complete visibility matrix,
stale actor/version rejection, old shared-password rejection, server session
switch/logout revocation, native signing secret and POST form fallback. The
109 upstream/Python tests passed. Docker release built and migrated in place.
Browser: Alex sees Alex/Emma/Noah; Emma sees only Emma and 36h56m, forged member
ID preserves that scope. A second-tab Emma login replaces the previous adult
view with Emma. At 390px, profile page width is 390px. Password forms use POST
with JS disabled. Synthetic importer/delivery replay smoke passed; separate
operator enrollment smoke enabled an existing second adult then removed its
own temporary household. Independent security review findings fixed with
regression checks. No physical Apple collection changes or new validations.
