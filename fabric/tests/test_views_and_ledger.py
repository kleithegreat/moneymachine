"""Unit tests for `fabric.views` entity blinding and `fabric.ledger` append-only SQLite store."""

from __future__ import annotations

import hashlib
import inspect
import json
import sqlite3
import subprocess
from datetime import UTC, datetime, timedelta
from pathlib import Path

import pytest

from fabric.ledger import ForecastLedger
from fabric.views import EntityBlinder, PodView


def test_native_ledger_replay(tmp_path: Path) -> None:
    """Replay original inputs, not the OCaml-normalized timestamps or citation strings."""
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
