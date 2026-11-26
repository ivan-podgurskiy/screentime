"""Read upstream SQLite, delivering only explicitly assigned devices to Phoenix.

No delivery cursor: retries replay the snapshot and the receiver upserts by the
upstream event key. Collection can continue while analytics is unavailable.
"""

from __future__ import annotations

import argparse
from datetime import timedelta
import json
from pathlib import Path
import sqlite3
from urllib.parse import urlsplit

import requests

from .db import connect, parse_timestamp
from .locking import process_lock


def validate_url(url: str) -> str:
    parsed = urlsplit(url)
    if (
        parsed.scheme not in ("http", "https")
        or not parsed.hostname
        or parsed.username or parsed.password or parsed.query or parsed.fragment
        or parsed.path not in ("", "/")
        or (parsed.scheme == "http" and parsed.hostname not in ("localhost", "127.0.0.1", "::1"))
    ):
        raise ValueError("API URL must be an HTTPS origin, or HTTP on loopback")
    return url.rstrip("/")


def batches(path: Path, device_id: str, *, batch_size: int = 500):
    if not 1 <= batch_size <= 1000:
        raise ValueError("batch_size must be between 1 and 1000")
    conn = connect(path, read_only=True)
    try:
        conn.execute("BEGIN")  # consistent snapshot; never mutate collector state
        if conn.execute("SELECT 1 FROM devices WHERE device_id = ?", (device_id,)).fetchone() is None:
            raise ValueError("mapped device is absent from the collector database")
        cursor = conn.execute(
            """SELECT event_key, bundle_id, title, category, started_at_utc, duration_s
               FROM screen_events WHERE device_id = ? ORDER BY started_at_utc, event_key""",
            (device_id,),
        )
        while rows := cursor.fetchmany(batch_size):
            sessions = []
            for row in rows:
                start = parse_timestamp(row["started_at_utc"])
                sessions.append({
                    "external_key": row["event_key"], "bundle_id": row["bundle_id"],
                    "title": row["title"], "category": row["category"],
                    "started_at": start.isoformat(),
                    "ended_at": (start + timedelta(seconds=row["duration_s"])).isoformat(),
                })
            yield {"sessions": sessions}
    finally:
        conn.close()


def delivery_lock_path(path: Path) -> Path:
    return path.resolve().with_suffix(".family-bridge.lock")


def deliver(path: Path, url: str, devices: dict[str, str]) -> int:
    url = validate_url(url)
    if not devices or any(not key or not token for key, token in devices.items()):
        raise ValueError("explicit device IDs and ingestion tokens are required")
    if len(set(devices.values())) != len(devices):
        raise ValueError("each physical device requires a distinct ingestion token")
    with process_lock(delivery_lock_path(path)):
        return _deliver_locked(path, url, devices)


def _deliver_locked(path: Path, url: str, devices: dict[str, str]) -> int:
    sent = 0
    for device_id, token in devices.items():
        for batch in batches(path, device_id):
            response = requests.post(
                f"{url}/api/v1/sessions", json=batch,
                headers={"Authorization": f"Bearer {token}"},
                timeout=30, allow_redirects=False,
            )
            if response.status_code != 200:
                # Avoid echoing response bodies, IDs, or credentials to logs.
                raise RuntimeError(f"delivery rejected (HTTP {response.status_code}); retry after fixing the cause")
            sent += len(batch["sessions"])
    return sent


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database", required=True, type=Path)
    parser.add_argument("--mapping", required=True, type=Path, help="private JSON file: api_url, devices {upstream_id: token}")
    args = parser.parse_args(argv)
    try:
        if args.mapping.stat().st_mode & 0o077:
            raise ValueError("mapping contains credentials; run chmod 600 on it")
        mapping = json.loads(args.mapping.read_text())
        count = deliver(args.database.expanduser(), mapping["api_url"], mapping["devices"])
    except (OSError, ValueError, KeyError, TypeError, sqlite3.Error, requests.RequestException, RuntimeError) as exc:
        print(f"Family delivery failed: {type(exc).__name__}. Check configuration and connectivity; no cursor advanced.")
        return 1
    print(json.dumps({"sessions_delivered": count, "mode": "idempotent_snapshot"}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
