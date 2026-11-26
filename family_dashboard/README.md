# Together — Family Screen Time dashboard

Phoenix LiveView and PostgreSQL analytics application. Start with the repository
root's [setup guide](../docs/family-setup.md), [architecture](../docs/family-architecture.md)
and [collection limitations](../docs/family-upstream-audit.md).

The unchanged Python/macOS collector runs separately from Docker. This dashboard
reads only its explicitly delivered intervals. Demo data is synthetic and kept
in a separate household. No real-device validation is claimed.
