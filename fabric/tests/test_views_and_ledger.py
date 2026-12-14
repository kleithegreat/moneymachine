"""Unit tests for `fabric.views` entity blinding and `fabric.ledger` append-only SQLite store."""

from __future__ import annotations

import hashlib
import inspect
import json
import sqlite3
import subprocess
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

import pytest

from fabric.ledger import ForecastLedger
from fabric.views import EntityBlinder, PodView


def _run_ledger_audit(db_path: Path, *extra_args: str) -> tuple[int, dict[str, Any]]:
    proc = subprocess.run(
        ["ledger-audit", *extra_args, str(db_path)],
        capture_output=True,
        text=True,
        check=False,
    )
    return proc.returncode, json.loads(proc.stdout)


def test_native_ledger_replay(tmp_path: Path) -> None:
    """Replay original inputs, not the OCaml-normalized timestamps or citation strings.

    `ForecastLedger` now drives the native writer too, so Python recomputes formats and hashes.
    """
    native, reference = tmp_path / "native.db", tmp_path / "reference.db"
    lines = subprocess.check_output(["ledger-parity", native]).splitlines()
    opening, *steps, summary = map(json.loads, lines)
    assert opening == {"op": "open", "simulation": True}
    now = datetime.fromisoformat(steps[0]["clock"])
    ledger = ForecastLedger(reference, clock=lambda: now)
    for step in steps:
        now = datetime.fromisoformat(step["clock"])
        if step["op"] == "submit":
            entry = ledger.submit_forecast(
                forecast_id=step["forecast_id"],
                pod_id=step["pod_id"],
                entity_id=step["entity_id"],
                target_event=step["target_event"],
                horizon_end=step["horizon_end_input"],
                prob_estimate=step["prob_estimate"],
                crowd_baseline=step["crowd_baseline"],
                rationale_citations=step["rationale_citations"],
            )
            assert entry.entry_hash == step["entry_hash"]
            # Both writers are native now: Python's datetime stays the format oracle.
            assert entry.submitted_at == now.astimezone(UTC).isoformat()
        else:
            assert step["op"] == "resolve"
            ledger.resolve_forecast(step["forecast_id"], step["outcome"], step["evidence_hash_input"])
    assert ledger.verify_chain() and summary["verify_chain"]
    assert ledger.count_forecasts() == summary["count_forecasts"] == 4
    assert ledger.score_summary()["resolved_count"] == 3
    assert ledger.score_summary() == pytest.approx(summary["score_summary"], abs=1e-14)
    with sqlite3.connect(reference) as py, sqlite3.connect(native) as ml:
        for table in ("ledger_origin", "forecasts", "resolutions"):
            query = f"SELECT * FROM {table} ORDER BY 1"
            assert py.execute(query).fetchall() == ml.execute(query).fetchall()
        # ... and Python's json and hashlib the hash oracle for every stored row.
        ml.row_factory = sqlite3.Row
        prev = ForecastLedger.GENESIS_HASH
        for row in ml.execute("SELECT * FROM forecasts ORDER BY seq"):
            citations = row["rationale_citations"]
            assert citations == json.dumps(json.loads(citations), sort_keys=True, separators=(",", ":"))
            assert row["prev_hash"] == prev
            prev = _raw_hash(
                forecast_id=row["forecast_id"],
                pod_id=row["pod_id"],
                submitted_at=row["submitted_at"],
                entity_id=row["entity_id"],
                target_event=row["target_event"],
                horizon_end=row["horizon_end"],
                prob_estimate=row["prob_estimate"],
                crowd_baseline=row["crowd_baseline"],
                rationale_json=citations,
                prev_hash=prev,
            )
            assert row["entry_hash"] == prev
    rc_native, audit_native = _run_ledger_audit(native)
    rc_ref, audit_ref = _run_ledger_audit(reference)
    assert rc_native == 0 and rc_ref == 0
    assert audit_native == audit_ref
    assert audit_ref["schema"] == "ledger-audit/1"
    assert audit_ref["cutover_safe"] is True
    assert audit_ref["verify_chain"] is True
    assert audit_ref["total_rows"] == 4
    assert audit_ref["chained_rows"] == 4
    assert audit_ref["resolution_rows"] == 3


def test_entity_blinder_determinism_and_redaction() -> None:
    blinder = EntityBlinder("salt-alpha")
    other = EntityBlinder("salt-beta")

    a1 = blinder.entity_alias("uuid-nvda")
    a2 = blinder.entity_alias("uuid-nvda")
    b1 = other.entity_alias("uuid-nvda")
    assert a1 == a2
    assert a1 != b1
    assert a1.startswith("ENT_")
    assert blinder.doc_alias("doc-123").startswith("DOC_")

    redacted = blinder.redact_text(
        "On 2026-04-12T08:00:00Z, NVIDIA (NVDA) expanded capacity at TSMC.",
        {"NVIDIA": a1, "NVDA": a1},
        extra_terms=["TSMC"],
    )
    assert "[DATE]" in redacted
    assert "NVIDIA" not in redacted
    assert "NVDA" not in redacted
    assert "TSMC" not in redacted
    assert a1 in redacted


def test_pod_view_validation() -> None:
    view = PodView(pod_id="macro_pod", allowed_sources=("fred",), min_confidence=0.8)
    assert view.blinding_mode == "NONE"
    with pytest.raises(ValueError):
        PodView(pod_id="bad", min_quality=1.5)


def test_forecast_ledger_append_only_hash_chain_and_scoring(tmp_path: Path) -> None:
    db_path = tmp_path / "ledger.sqlite"
    now = datetime(2026, 1, 10, tzinfo=UTC)
    ledger = ForecastLedger(db_path, clock=lambda: now)

    f1 = ledger.submit_forecast(
        pod_id="pod_a",
        entity_id="ent_1",
        target_event="APPROVED_2026",
        horizon_end="2026-12-31T00:00:00Z",
        prob_estimate=0.8,
        crowd_baseline=0.5,
        rationale_citations=[{"doc_id": "d1", "raw_hash": "abc"}],
    )
    now += timedelta(days=1)
    f2 = ledger.submit_forecast(
        pod_id="pod_a",
        entity_id="ent_2",
        target_event="HIKE_Q2",
        horizon_end="2026-06-30T00:00:00Z",
        prob_estimate=0.2,
        crowd_baseline=0.4,
        rationale_citations=[{"doc_id": "d2"}],
    )
    assert f1.prev_hash == ForecastLedger.GENESIS_HASH
    assert f2.prev_hash == f1.entry_hash
    assert ledger.verify_chain() is True

    # UPDATE and DELETE triggers abort mutations.
    with sqlite3.connect(db_path) as con:
        with pytest.raises(sqlite3.DatabaseError, match="UPDATE on forecasts forbidden"):
            con.execute("UPDATE forecasts SET prob_estimate = 0.9 WHERE forecast_id = ?", (f1.forecast_id,))
        with pytest.raises(sqlite3.DatabaseError, match="DELETE on forecasts forbidden"):
            con.execute("DELETE FROM forecasts WHERE forecast_id = ?", (f1.forecast_id,))

    now = datetime(2026, 6, 30, tzinfo=UTC)
    ledger.resolve_forecast(f2.forecast_id, 0, hashlib.sha256(b"second").hexdigest())
    now = datetime(2026, 12, 31, 1, tzinfo=UTC)
    ledger.resolve_forecast(f1.forecast_id, 1, hashlib.sha256(b"first").hexdigest())
    summary = ledger.score_summary("pod_a")
    assert summary["simulation"] is True
    assert summary["resolved_count"] == 2
    assert summary["mean_brier"] == pytest.approx(0.04)
    assert summary["crowd_mean_brier"] == pytest.approx(0.205)
    assert summary["brier_skill_vs_crowd"] == pytest.approx(1.0 - (0.04 / 0.205))

    # Even if triggers are bypassed offline, verify_chain detects any tampering.
    with sqlite3.connect(db_path) as con:
        con.execute("DROP TRIGGER forecasts_no_update")
        con.execute("UPDATE forecasts SET prob_estimate = 0.55 WHERE forecast_id = ?", (f1.forecast_id,))
        con.commit()
    assert ledger.verify_chain() is False


def _submit(ledger: ForecastLedger, horizon: datetime) -> str:
    return ledger.submit_forecast(
        pod_id="pod",
        entity_id="e",
        target_event="event",
        horizon_end=horizon,
        prob_estimate=0.5,
        rationale_citations=[],
    ).forecast_id


def test_submission_and_settlement_boundaries(tmp_path: Path) -> None:
    now = datetime(2026, 1, 1, tzinfo=UTC)
    ledger = ForecastLedger(tmp_path / "sim.sqlite", clock=lambda: now)
    tick = timedelta(microseconds=1)
    for estimate, crowd in ((-0.0, None), (0.5, -0.0)):
        with pytest.raises(ValueError, match="negative zero"):
            ledger.submit_forecast(
                pod_id="pod",
                entity_id="e",
                target_event="event",
                horizon_end=now + tick,
                prob_estimate=estimate,
                crowd_baseline=crowd,
                rationale_citations=[],
            )
    for horizon in (now - tick, now):
        with pytest.raises(ValueError, match="strictly after"):
            _submit(ledger, horizon)
    fid = _submit(ledger, now + tick)
    evidence = hashlib.sha256(b"settlement").hexdigest()
    with pytest.raises(ValueError, match="horizon_end"):
        ledger.resolve_forecast(fid, 1, evidence)
    now += tick
    for bad in ("", "a" * 63, "z" * 64, evidence + "\n"):
        with pytest.raises(ValueError, match="SHA-256"):
            ledger.resolve_forecast(fid, 1, bad)
    ledger.resolve_forecast(fid, 1, evidence)
    with pytest.raises(sqlite3.IntegrityError):
        ledger.resolve_forecast(fid, 0, evidence)
    assert ledger.score_summary()["resolved_count"] == 1
    now -= tick
    with pytest.raises(ValueError, match="backwards"):
        _submit(ledger, now + tick)
    assert ledger.count_forecasts() == 1
    with pytest.raises(ValueError, match="separate"):
        ForecastLedger(ledger.db_path)


def test_live_ledger_and_untrusted_legacy_history(tmp_path: Path) -> None:
    path = tmp_path / "live.sqlite"
    ledger = ForecastLedger(path)
    assert "submitted_at" not in inspect.signature(ledger.submit_forecast).parameters
    assert "resolved_at" not in inspect.signature(ledger.resolve_forecast).parameters
    with pytest.raises(ValueError, match="separate"):
        ForecastLedger(path, clock=lambda: datetime(2000, 1, 1, tzinfo=UTC))
    with pytest.raises(ValueError, match="strictly after"):
        _submit(ledger, datetime(2000, 1, 1, tzinfo=UTC))
    fid = _submit(ledger, datetime.now(UTC) + timedelta(days=1))
    # Emulate an old database with a hash-valid forecast and invalid settlement.
    with sqlite3.connect(path) as con:
        con.execute("DROP TABLE ledger_origin")
        con.execute(
            "INSERT INTO resolutions (forecast_id, resolved_at, outcome, evidence_hash) VALUES (?, ?, 1, ?)",
            (fid, "2000-01-01T00:00:00Z", "bogus"),
        )
    upgraded = ForecastLedger(path)
    _submit(upgraded, datetime.now(UTC) + timedelta(days=2))
    reopened = ForecastLedger(path)
    assert reopened.verify_chain()
    summary = reopened.score_summary()
    assert summary["total_forecasts"] == 2
    assert summary["excluded_count"] == 1
    assert summary["resolved_count"] == 0
    assert "mean_brier" not in summary
    with sqlite3.connect(path) as con:
        assert con.execute("SELECT evidence_hash FROM resolutions").fetchall() == [("bogus",)]


def _raw_hash(
    *,
    forecast_id: str,
    pod_id: str,
    submitted_at: str,
    entity_id: str,
    target_event: str,
    horizon_end: str,
    prob_estimate: float,
    crowd_baseline: float | None,
    rationale_json: str,
    prev_hash: str,
) -> str:
    payload = json.dumps(
        {
            "forecast_id": forecast_id,
            "pod_id": pod_id,
            "submitted_at": submitted_at,
            "entity_id": entity_id,
            "target_event": target_event,
            "horizon_end": horizon_end,
            "prob_estimate": prob_estimate,
            "crowd_baseline": crowd_baseline,
            "rationale_citations": json.loads(rationale_json),
            "prev_hash": prev_hash,
        },
        sort_keys=True,
        separators=(",", ":"),
    )
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def test_ledger_audit_cli_and_cutover_checks(tmp_path: Path) -> None:
    """Exercise `ledger-audit` exit codes, cutover blockers, legacy tolerance, and read-only guarantees."""
    # 1. Clean Python-written chain + strict read-only verification.
    clean_db = tmp_path / "clean.sqlite"
    now = datetime(2025, 3, 1, tzinfo=UTC)
    clean_ledger = ForecastLedger(clean_db, clock=lambda: now)
    f1 = clean_ledger.submit_forecast(
        forecast_id="py-clean-1",
        pod_id="pod_py",
        entity_id="ent_1",
        target_event="EVT",
        horizon_end="2025-04-01T00:00:00Z",
        prob_estimate=0.65,
        crowd_baseline=0.5,
        rationale_citations=[{"doc_id": "d1"}],
    )
    now = datetime(2025, 4, 1, tzinfo=UTC)
    clean_ledger.resolve_forecast(f1.forecast_id, 1, hashlib.sha256(b"ev1").hexdigest())
    bytes_before = clean_db.read_bytes()
    mtime_before = clean_db.stat().st_mtime_ns
    clean_db.chmod(0o444)
    try:
        rc, report = _run_ledger_audit(clean_db)
        assert rc == 0
        assert report["cutover_safe"] is True
        assert report["verify_chain"] is True
        assert report["total_rows"] == 1
        assert report["chained_rows"] == 1
        assert report["resolution_rows"] == 1
        assert clean_db.read_bytes() == bytes_before
        assert clean_db.stat().st_mtime_ns == mtime_before
    finally:
        clean_db.chmod(0o644)

    # 2. Preserved legacy rows up to legacy_seq + valid chained rows after.
    leg_db = tmp_path / "legacy.sqlite"
    live_ledger = ForecastLedger(leg_db)
    leg_fid = _submit(live_ledger, datetime.now(UTC) + timedelta(days=1))
    with sqlite3.connect(leg_db) as con:
        con.execute("DROP TABLE ledger_origin")
        con.execute(
            "INSERT INTO resolutions (forecast_id, resolved_at, outcome, evidence_hash) VALUES (?, ?, 1, ?)",
            (leg_fid, "2000-01-01T00:00:00Z", "bogus"),
        )
    leg_before = leg_db.read_bytes()
    leg_mtime = leg_db.stat().st_mtime_ns
    rc_pre, rep_pre = _run_ledger_audit(leg_db)
    assert rc_pre == 0
    assert rep_pre["cutover_safe"] is True
    assert rep_pre["legacy_seq"] == 1
    assert rep_pre["legacy_seq_source"] == "implied"
    assert rep_pre["simulation"] is None
    assert leg_db.read_bytes() == leg_before
    assert leg_db.stat().st_mtime_ns == leg_mtime
    upgraded = ForecastLedger(leg_db)
    _submit(upgraded, datetime.now(UTC) + timedelta(days=2))
    rc_up, rep_up = _run_ledger_audit(leg_db)
    assert rc_up == 0
    assert rep_up["cutover_safe"] is True
    assert rep_up["legacy_seq"] == 1
    assert rep_up["legacy_seq_source"] == "ledger_origin"
    assert rep_up["legacy_rows"] == 1
    assert rep_up["chained_rows"] == 1
    assert rep_up["legacy_ordering_anomalies"]["count"] == 1
    assert rep_up["ordering_violations"]["count"] == 0

    # 3. Unsupported timestamps (year 0000, 7 fractional digits, space separator).
    ts_db = tmp_path / "bad_ts.sqlite"
    ForecastLedger(ts_db, clock=lambda: datetime(2025, 1, 1, tzinfo=UTC))
    with sqlite3.connect(ts_db) as con:
        h1 = _raw_hash(
            forecast_id="bad-y0",
            pod_id="pod",
            submitted_at="0000-12-31T00:00:00Z",
            entity_id="e",
            target_event="ev",
            horizon_end="2025-01-02T00:00:00+00:00",
            prob_estimate=0.5,
            crowd_baseline=None,
            rationale_json="[]",
            prev_hash=ForecastLedger.GENESIS_HASH,
        )
        con.execute(
            "INSERT INTO forecasts (forecast_id, pod_id, submitted_at, entity_id, target_event, horizon_end, "
            "prob_estimate, crowd_baseline, rationale_citations, prev_hash, entry_hash) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                "bad-y0",
                "pod",
                "0000-12-31T00:00:00Z",
                "e",
                "ev",
                "2025-01-02T00:00:00+00:00",
                0.5,
                None,
                "[]",
                ForecastLedger.GENESIS_HASH,
                h1,
            ),
        )
        h2 = _raw_hash(
            forecast_id="bad-frac7",
            pod_id="pod",
            submitted_at="2025-01-01T00:00:00+00:00",
            entity_id="e",
            target_event="ev",
            horizon_end="2025-01-02T00:00:00.1234567Z",
            prob_estimate=0.5,
            crowd_baseline=None,
            rationale_json="[]",
            prev_hash=h1,
        )
        con.execute(
            "INSERT INTO forecasts (forecast_id, pod_id, submitted_at, entity_id, target_event, horizon_end, "
            "prob_estimate, crowd_baseline, rationale_citations, prev_hash, entry_hash) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                "bad-frac7",
                "pod",
                "2025-01-01T00:00:00+00:00",
                "e",
                "ev",
                "2025-01-02T00:00:00.1234567Z",
                0.5,
                None,
                "[]",
                h1,
                h2,
            ),
        )
        con.execute(
            "INSERT INTO resolutions (forecast_id, resolved_at, outcome, evidence_hash) VALUES (?, ?, 1, ?)",
            ("bad-frac7", "2025-01-03 00:00:00+00:00", hashlib.sha256(b"sp").hexdigest()),
        )
    rc_ts, rep_ts = _run_ledger_audit(ts_db)
    assert rc_ts == 2
    assert rep_ts["cutover_safe"] is False
    assert rep_ts["unsupported_timestamps"]["count"] == 3
    rc_allow, rep_allow = _run_ledger_audit(ts_db, "--allow-unsafe")
    assert rc_allow == 0
    assert rep_allow == rep_ts

    # 4. -0.0 probability in a legacy hashed entry.
    nz_db = tmp_path / "neg_zero.sqlite"
    ForecastLedger(nz_db)
    nz_hash = _raw_hash(
        forecast_id="nz-legacy",
        pod_id="pod",
        submitted_at="2025-01-01T00:00:00+00:00",
        entity_id="e",
        target_event="ev",
        horizon_end="2025-01-02T00:00:00+00:00",
        prob_estimate=-0.0,
        crowd_baseline=None,
        rationale_json="[]",
        prev_hash=ForecastLedger.GENESIS_HASH,
    )
    with sqlite3.connect(nz_db) as con:
        con.execute(
            "INSERT INTO forecasts (forecast_id, pod_id, submitted_at, entity_id, target_event, horizon_end, "
            "prob_estimate, crowd_baseline, rationale_citations, prev_hash, entry_hash) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                "nz-legacy",
                "pod",
                "2025-01-01T00:00:00+00:00",
                "e",
                "ev",
                "2025-01-02T00:00:00+00:00",
                -0.0,
                None,
                "[]",
                ForecastLedger.GENESIS_HASH,
                nz_hash,
            ),
        )
        con.execute("UPDATE ledger_origin SET legacy_seq = 1")
    rc_nz, rep_nz = _run_ledger_audit(nz_db)
    assert rc_nz == 2
    assert rep_nz["cutover_safe"] is False
    assert rep_nz["negative_zero_probs"]["count"] == 1
    assert rep_nz["negative_zero_probs"]["sample_ids"] == ["nz-legacy"]

    # 5. Lone surrogate in legacy rationale.
    sur_db = tmp_path / "surrogate.sqlite"
    ForecastLedger(sur_db)
    with sqlite3.connect(sur_db) as con:
        con.execute(
            "INSERT INTO forecasts (forecast_id, pod_id, submitted_at, entity_id, target_event, horizon_end, "
            "prob_estimate, crowd_baseline, rationale_citations, prev_hash, entry_hash) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                "sur-legacy",
                "pod",
                "2025-01-01T00:00:00+00:00",
                "e",
                "ev",
                "2025-01-02T00:00:00+00:00",
                0.5,
                None,
                r'[{"note":"\ud800"}]',
                ForecastLedger.GENESIS_HASH,
                hashlib.sha256(b"sur").hexdigest(),
            ),
        )
        con.execute("UPDATE ledger_origin SET legacy_seq = 1")
    rc_sur, rep_sur = _run_ledger_audit(sur_db)
    assert rc_sur == 2
    assert rep_sur["cutover_safe"] is False
    assert rep_sur["lone_surrogates"]["count"] == 1
    assert rep_sur["verify_chain"] is None

    # 6. Ordering / horizon violation and tampered hash.
    bad_db = tmp_path / "ordering_and_tamper.sqlite"
    t0 = datetime(2025, 5, 1, tzinfo=UTC)
    bad_ledger = ForecastLedger(bad_db, clock=lambda: t0)
    bf1 = bad_ledger.submit_forecast(
        forecast_id="ord-1",
        pod_id="pod",
        entity_id="e",
        target_event="ev",
        horizon_end="2025-06-01T00:00:00Z",
        prob_estimate=0.4,
        rationale_citations=[],
    )
    with sqlite3.connect(bad_db) as con:
        con.execute(
            "INSERT INTO resolutions (forecast_id, resolved_at, outcome, evidence_hash) VALUES (?, ?, 1, ?)",
            (bf1.forecast_id, "2025-05-15T00:00:00+00:00", hashlib.sha256(b"early").hexdigest()),
        )
        con.execute("DROP TRIGGER forecasts_no_update")
        con.execute("UPDATE forecasts SET prob_estimate = 0.9 WHERE forecast_id = ?", (bf1.forecast_id,))
        con.execute(
            "CREATE TRIGGER forecasts_no_update BEFORE UPDATE ON forecasts BEGIN "
            "SELECT RAISE(ABORT, 'append-only ledger: UPDATE on forecasts forbidden'); END;"
        )
    rc_bad, rep_bad = _run_ledger_audit(bad_db)
    assert rc_bad == 2
    assert rep_bad["cutover_safe"] is False
    assert rep_bad["schema_valid"] is True
    assert rep_bad["ordering_violations"]["count"] == 1
    assert rep_bad["hash_mismatches"]["count"] == 1
    assert rep_bad["verify_chain"] is False

    # 7. IO and usage errors exit 1.
    missing_proc = subprocess.run(["ledger-audit", str(tmp_path / "missing.sqlite")], capture_output=True, text=True)
    assert missing_proc.returncode == 1
    usage_proc = subprocess.run(["ledger-audit", "--unknown-flag", str(clean_db)], capture_output=True, text=True)
    assert usage_proc.returncode == 1


def test_feed_health_datalayer_config() -> None:
    """Verify `feed-health` loads all 644 feeds from `venue/sources/datalayer.json` on synthetic polls."""
    config = Path("venue/sources/datalayer.json")
    t0 = 1_700_000_000_000
    hour = 3_600_000
    t1 = t0 + 24 * hour
    rows = [
        # Bank of Canada: one empty HTTP 200 (not a payload receipt) and one usable 200 receipt.
        {
            "feed": "boc-fx",
            "url": "https://example.invalid/boc",
            "sent": t0 + 1_000,
            "recv": t0 + 1_200,
            "status": 200,
            "sha256": "0" * 64,
            "bytes": 0,
        },
        {
            "feed": "boc-fx",
            "url": "https://example.invalid/boc",
            "sent": t0 + 12 * hour + 1_000,
            "recv": t0 + 12 * hour + 1_400,
            "status": 200,
            "sha256": "1" * 64,
            "bytes": 256,
        },
        # Brazil central bank: duplicate receipt + non-200 + transport failure.
        {
            "feed": "bcb-selic",
            "url": "https://example.invalid/bcb",
            "sent": t0 + 2_000,
            "recv": t0 + 2_300,
            "status": 200,
            "sha256": "2" * 64,
            "bytes": 128,
        },
        {
            "feed": "bcb-selic",
            "url": "https://example.invalid/bcb",
            "sent": t0 + 2_000,
            "recv": t0 + 2_300,
            "status": 200,
            "sha256": "2" * 64,
            "bytes": 128,
        },
        {
            "feed": "bcb-selic",
            "url": "https://example.invalid/bcb",
            "sent": t0 + 12 * hour + 2_000,
            "recv": t0 + 12 * hour + 2_500,
            "status": 503,
            "sha256": "3" * 64,
            "bytes": 42,
        },
        {
            "feed": "bcb-selic",
            "url": "https://example.invalid/bcb",
            "sent": t0 + 13 * hour,
            "recv": t0 + 13 * hour + 5_000,
            "status": None,
            "sha256": "4" * 64,
            "bytes": 19,
        },
        # Discover feed: index-only HTTP 200s must not count as payload coverage.
        {
            "feed": "gdelt-events/index",
            "url": "https://example.invalid/gdelt",
            "sent": t0 + 5_000,
            "recv": t0 + 5_100,
            "status": 200,
            "sha256": "5" * 64,
            "bytes": 90,
        },
    ]
    payload = "\n".join(json.dumps(r) for r in rows) + "\n"
    proc = subprocess.run(
        ["feed-health", "--config", str(config), "--from", str(t0), "--to", str(t1)],
        input=payload,
        capture_output=True,
        text=True,
        check=True,
    )
    report = json.loads(proc.stdout)
    feeds = report["feeds"]
    assert len(feeds) == 644
    assert feeds["boc-fx"]["rows"] == 2
    assert feeds["boc-fx"]["empty_200_rows"] == 1
    assert feeds["boc-fx"]["attempt_coverage"]["covered_slots"] == 2
    assert feeds["boc-fx"]["payload_200_coverage"]["covered_slots"] == 1
    assert feeds["boc-fx"]["last_payload_200_ms"] == t0 + 12 * hour + 1_400
    assert feeds["bcb-selic"]["rows"] == 3
    assert feeds["bcb-selic"]["duplicates"] == 1
    assert feeds["bcb-selic"]["http_errors"] == 1
    assert feeds["bcb-selic"]["transport_failures"] == 1
    assert feeds["bcb-selic"]["payload_200_coverage"]["covered_slots"] == 1
    assert feeds["gdelt-events"]["index_rows"] == 1
    assert feeds["gdelt-events"]["attempt_coverage"]["covered_slots"] == 1
    assert feeds["gdelt-events"]["payload_200_coverage"]["covered_slots"] == 0
    assert feeds["gdelt-events"]["last_payload_200_ms"] is None
    assert sum(1 for v in feeds.values() if v["missing"]) == 641
