from datetime import UTC, datetime
from pathlib import Path
import sqlite3

import pytest

from screentime import family_bridge
from screentime.db import connect, init_db


def collector_db(tmp_path):
    path = tmp_path / "collector.db"
    conn = connect(path)
    init_db(conn)
    for device in ("assigned", "unassigned"):
        conn.execute(
            "INSERT INTO screen_events VALUES (?,?,?,?,?,?,?,?,?,?,?)",
            (device, device, "2026-11-26T10:00:00+00:00", 90.5,
             "com.apple.Safari", "Safari", "Browser", "hash", "now", "now", "now"),
        )
    for device in ("assigned", "unassigned"):
        conn.execute("INSERT INTO devices VALUES (?,?,?,?,?,?)", (device, device, "mac", "knowledgec", "now", "now"))
    conn.commit()
    conn.close()
    return path


def test_exports_only_explicit_device_and_preserves_utc_interval(tmp_path):
    path = collector_db(tmp_path)
    before = path.read_bytes()
    batches = list(family_bridge.batches(path, "assigned", batch_size=1))
    assert batches == [{"sessions": [{
        "external_key": "assigned", "bundle_id": "com.apple.Safari", "title": "Safari",
        "category": "Browser", "started_at": "2026-11-26T10:00:00+00:00",
        "ended_at": "2026-11-26T10:01:30.500000+00:00",
    }]}]
    assert path.read_bytes() == before
    assert list(family_bridge.batches(path, "assigned")) == batches


def test_missing_database_is_not_created(tmp_path):
    path = tmp_path / "missing.db"
    with pytest.raises(sqlite3.OperationalError):
        list(family_bridge.batches(path, "assigned"))
    assert not path.exists()


@pytest.mark.parametrize("url", ["http://example.com", "file:///tmp/x", "https://user:pass@host", "http://localhost@evil.test", "https://host/path?token=secret"])
def test_rejects_insecure_or_ambiguous_destinations(url):
    with pytest.raises(ValueError):
        family_bridge.validate_url(url)


def test_allows_loopback_and_https():
    for url in ("http://127.0.0.1:4000", "http://localhost:4000", "https://home.example"):
        assert family_bridge.validate_url(url) == url


def test_failed_delivery_stops_without_skipping_events(tmp_path, monkeypatch):
    path = collector_db(tmp_path)
    calls = []

    def fail(url, **kwargs):
        calls.append(kwargs)
        raise family_bridge.requests.ConnectionError("offline")

    monkeypatch.setattr(family_bridge.requests, "post", fail)
    with pytest.raises(family_bridge.requests.ConnectionError):
        family_bridge.deliver(path, "http://localhost:4000", {"assigned": "secret"})
    assert calls[0]["allow_redirects"] is False
    assert calls[0]["json"] == list(family_bridge.batches(path, "assigned"))[0]


def test_validation_denied_or_empty_never_passes():
    import runpy
    summarize = runpy.run_path(str(Path(__file__).parents[1] / "scripts/validate_family_sources.py"))["summarize"]
    assert summarize([], [], now=datetime.now(UTC))["status"] == "no_events"
    assert summarize([], [], error=PermissionError())["status"] == "blocked_full_disk_access"


def test_duplicate_device_tokens_are_rejected_before_delivery(tmp_path, monkeypatch):
    def unexpected(*args, **kwargs):
        pytest.fail("must reject mapping before any network request")
    monkeypatch.setattr(family_bridge.requests, "post", unexpected)
    with pytest.raises(ValueError):
        family_bridge.deliver(collector_db(tmp_path), "http://localhost:4000", {"assigned": "same", "unassigned": "same"})


def test_bridge_runs_cannot_send_stale_snapshots_concurrently(tmp_path, monkeypatch):
    from screentime.locking import process_lock, LockBusyError
    path = collector_db(tmp_path)
    with process_lock(family_bridge.delivery_lock_path(path)):
        with pytest.raises(LockBusyError):
            family_bridge.deliver(path, "http://localhost:4000", {"assigned": "secret"})


def test_unknown_device_mapping_fails_instead_of_succeeding_empty(tmp_path):
    with pytest.raises(ValueError):
        list(family_bridge.batches(collector_db(tmp_path), "typo"))


def test_readable_invalid_source_is_not_reported_as_empty(tmp_path, monkeypatch):
    import runpy
    probe = runpy.run_path(str(Path(__file__).parents[1] / "scripts/validate_family_sources.py"))["probe"]
    from screentime.sources.knowledgec import KnowledgeCSource
    monkeypatch.setenv("SCREENTIME_MAC_UUID", "test")
    path = tmp_path / "knowledgeC.db"
    path.write_bytes(b"not a sqlite database")
    result = probe("mac", path, KnowledgeCSource(path))
    assert result["status"] == "read_error"
