"""Compare the native pipeline with the retained Python adapter, catalog and ledger."""

from __future__ import annotations

import json
import subprocess
from datetime import UTC, datetime, timedelta
from pathlib import Path
from tempfile import TemporaryDirectory

from fabric import CASStore, CausalFabricService, FabricCatalog, ForecastLedger, PodView
from fabric.adapters import ingest_ws_jsonl


def _frame(event: datetime, mid: int, bid_size: int, ask_size: int) -> bytes:
    ts = int(event.timestamp()) * 1000
    data = {
        "coin": "SYN",
        "time": ts,
        "levels": [[{"px": str(mid - 1), "sz": str(bid_size)}], [{"px": str(mid + 1), "sz": str(ask_size)}]],
    }
    return json.dumps({"recv": ts + 100, "conn": 0, "msg": {"channel": "l2Book", "data": data}}).encode() + b"\n"


def test_synthetic_capture_to_settlement() -> None:
    with TemporaryDirectory() as directory, FabricCatalog() as cat:
        root = Path(directory)
        cas = CASStore(root)
        decision = datetime(2026, 1, 1, 12, tzinfo=UTC)
        horizon = decision + timedelta(minutes=1)
        now = decision
        ledger = ForecastLedger(root / "simulation.sqlite", clock=lambda: now)
        view = PodView(pod_id="imbalance-smoke", allowed_sources=("synthetic",))
        capture = root / "sample.jsonl"
        capture.write_bytes(_frame(decision - timedelta(seconds=1), 100, 3, 1))
        ingest_ws_jsonl(capture, cas=cas, catalog=cat, source_id="synthetic")
        service = CausalFabricService(cat, pod_view=view, ledger=ledger, pinned_as_of=decision)
        entity = service.resolve_entity("SYN", as_of_utc=decision)["entities"][0]["entity_id"]
        rows = service.query_pit_series(entity, ["mid_px", "top_bid_sz", "top_ask_sz"], as_of_utc=decision)[
            "observations"
        ]
        values = {r["metric"]: r["value_num"] for r in rows}
        bid, ask = values["top_bid_sz"], values["top_ask_sz"]
        forecast = service.register_prospective_forecast(
            entity, "mid higher in 60s", horizon, bid / (bid + ask), [{"raw_hash": rows[0]["raw_hash"]}]
        )
        capture = root / "settlement.jsonl"
        capture.write_bytes(_frame(horizon, 102, 1, 3))
        ingest_ws_jsonl(capture, cas=cas, catalog=cat, source_id="synthetic")
        now = horizon + timedelta(milliseconds=100)
        settlement = cat.pit_latest(now, pod_view=view, entity_id=entity, metric="mid_px")[-1]
        if settlement["event_time"] != horizon or cas.get(settlement["raw_hash"]) != capture.read_bytes():
            raise ValueError("missing or mismatched settlement evidence")
        outcome = int(settlement["value_num"] > values["mid_px"])
        ledger.resolve_forecast(forecast["forecast_id"], outcome, settlement["raw_hash"])
        if not ledger.verify_chain() or not cat.audit_invariants(now=now)["passed"]:
            raise ValueError("ledger or catalog failed integrity checks")
        report = {
            "fixture": "synthetic",
            "p_up": forecast["prob_estimate"],
            "outcome": outcome,
            "constant_half_brier": (0.5 - outcome) ** 2,
            **ledger.score_summary(view.pod_id),
        }
        assert report["simulation"] and report["resolved_count"] == 1 and report["excluded_count"] == 0
        assert report["mean_brier"] == 0.0625
        assert report["constant_half_brier"] == 0.25
        assert json.loads(subprocess.check_output(["fabric-smoke"])) == report
