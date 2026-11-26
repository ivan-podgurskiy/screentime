"""Exercise unchanged importer → SQLite bridge → running PostgreSQL/API.

Only synthetic data is used. Creates and removes its own uniquely named
household. Requires the Docker Compose stack; never reads Apple stores.
"""
from datetime import UTC, datetime, timedelta
import json
from pathlib import Path
import subprocess
import tempfile
from uuid import uuid4
from zoneinfo import ZoneInfo

from screentime.db import connect, init_db
from screentime.family_bridge import deliver
from screentime.importer import sync_sources
from screentime.sources import Device, UsageEvent

root = Path(__file__).resolve().parents[1]
slug = f"smoke-{uuid4().hex}"
settings = dict(line.split("=", 1) for line in (root / ".env").read_text().splitlines() if line and not line.startswith("#"))
url = f"http://127.0.0.1:{settings.get('DASHBOARD_PORT', '4000')}"


def rpc(code):
    result = subprocess.run(
        ["docker", "compose", "exec", "-T", "dashboard", "bin/family_dashboard", "rpc", code],
        cwd=root, text=True, capture_output=True, check=True,
    )
    return result.stdout.strip()


class SyntheticSource:
    name = "synthetic-smoke"
    start = datetime.now(UTC).replace(hour=12, minute=0, second=0, microsecond=0) - timedelta(days=1)
    duration = 90

    def devices(self):
        return [Device(slug, "Synthetic Mac", "mac", self.name)]

    def read(self, state):
        return [UsageEvent(slug, "com.apple.Safari", self.start, self.start + timedelta(seconds=self.duration))], {}


created = False
try:
    credential = json.loads(rpc(f'Family.Release.provision(["{slug}", "Synthetic Child", "child", "mac", "Synthetic Mac", "UTC"])'))
    created = True
    source = SyntheticSource()
    with tempfile.TemporaryDirectory(prefix="family-smoke-") as directory:
        path = Path(directory) / "collector.db"
        conn = connect(path)
        init_db(conn)
        sync_sources(conn, [source], ZoneInfo("UTC"), lookup_country=None)
        for _ in range(2):
            assert deliver(path, url, {slug: credential["token"]}) == 1
        source.duration = 120
        sync_sources(conn, [source], ZoneInfo("UTC"), lookup_country=None)
        assert deliver(path, url, {slug: credential["token"]}) == 1
        day = source.start.date().isoformat()
        output = rpc(f'family = Family.Repo.get_by!(Family.Household, slug: "{slug}"); report = Family.Analytics.report(Family.Scope.for_member(Family.Repo.get_by!(Family.Member, family_id: family.id)),  %{{from: ~D[{day}], to: ~D[{day}]}}); IO.puts(Jason.encode!(Map.take(report, [:session_count, :device_seconds])))')
        report = json.loads(output)
        assert report == {"session_count": 1, "device_seconds": 120.0}, report
        conn.close()
    print(json.dumps({"synthetic_vertical_slice": "passed", "deliveries": 3, "stored_sessions": 1, "corrected_seconds": 120}))
finally:
    if created:
        rpc(f'Family.Repo.delete!(Family.Repo.get_by!(Family.Household, slug: "{slug}"))')
