"""Authorized read-only probe using upstream sources; emits counts, never app IDs.

Run from the checkout: .venv/bin/python scripts/validate_family_sources.py
Exit 0 means recent intervals were observed for BOTH a Mac and an iPhone;
it does not establish agreement with Screen Time's UI or a child's account.
"""

from datetime import UTC, datetime, timedelta
from contextlib import contextmanager
import json
import logging
from pathlib import Path

from screentime.sources.biome import BiomeSource, STREAM
from screentime.sources.knowledgec import KnowledgeCSource


def summarize(devices, events, *, error=None, now=None):
    if error is not None:
        status = "blocked_full_disk_access" if isinstance(error, PermissionError) else "store_missing" if isinstance(error, FileNotFoundError) else "read_error"
        return {"status": status, "devices": 0, "events": 0}
    latest = max((event.end for event in events), default=None)
    status = "no_events" if latest is None else "stale_events" if (now or datetime.now(UTC)) - latest > timedelta(days=3) else "recent_events_observed"
    return {"status": status, "devices": len(devices), "events": len(events), "latest_event": latest.isoformat() if latest else None}


@contextmanager
def source_warnings():
    class Capture(logging.Handler):
        def emit(self, record):
            records.append(record)
    records = []
    handler = Capture()
    saved = []
    for name in ("screentime.sources.knowledgec", "screentime.sources.biome"):
        logger = logging.getLogger(name)
        saved.append((logger, logger.propagate, logger.level))
        logger.addHandler(handler)
        logger.propagate = False
        logger.setLevel(logging.WARNING)
    try:
        yield records
    finally:
        for logger, propagate, level in saved:
            logger.removeHandler(handler)
            logger.propagate = propagate
            logger.setLevel(level)


def probe(name, path, source):
    try:
        if name == "mac":
            with path.open("rb") as file:
                file.read(1)
        else:
            next(path.iterdir(), None)
            # Upstream treats absent/unreadable peer metadata as an empty list.
            with (source.library / "Biome/sync/sync.db").open("rb"):
                pass
        with source_warnings() as warnings:
            devices = source.devices()
            relevant = [d for d in devices if d.platform == name]
            ids = {d.id for d in relevant}
            events, _ = source.read(None)
        if warnings:
            return summarize([], [], error=RuntimeError())
        return summarize(relevant, [e for e in events if e.device_id in ids])
    except Exception as exc:
        return summarize([], [], error=exc)


def main():
    library = Path.home() / "Library"
    mac_path = library / "Application Support/Knowledge/knowledgeC.db"
    checks = []
    for name, path, source in (
        ("mac", mac_path, KnowledgeCSource(mac_path)),
        ("iphone", library / STREAM, BiomeSource(library)),
    ):
        result = probe(name, path, source)
        checks.append({"source": name, **result})
    passed = all(c["status"] == "recent_events_observed" for c in checks)
    print(json.dumps({"checked_at": datetime.now(UTC).isoformat(), "collection_gate": "observed_needs_ui_comparison" if passed else "blocked", "checks": checks}, indent=2))
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
