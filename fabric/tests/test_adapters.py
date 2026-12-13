"""Round-trip tests for `datalayer`, `hyperliquid`, and `kernel2` fabric adapters."""

from __future__ import annotations

import gzip
import hashlib
import json
from datetime import UTC, datetime, timedelta
from pathlib import Path

import httpx
import pyarrow as pa
import pyarrow.parquet as pq
import pytest
import zstandard as zstd

from fabric import CausalFabricService, PodView
from fabric.adapters import (
    Kernel2CoinSpec,
    export_kernel2_bar_market,
    ingest_archive_parquet,
    ingest_datalayer,
    ingest_hyperliquid_path,
)
from fabric.cas import CASStore
from fabric.catalog import FabricCatalog
from fabric.manifest import load_all_manifests
from fabric.tests.test_smoke import _frame
from ingest import datalayer, live, terms


def test_datalayer_bridge_ingests_raw_gzip_and_tags_license(tmp_path: Path) -> None:
    live_dir = tmp_path / "live"
    raw_dir = live_dir / "raw"
    raw_dir.mkdir(parents=True)

    payload = json.dumps({"gdp": 2.4, "nested": {"cpi": 3.1}, "flag": True}).encode("utf-8")
    digest = hashlib.sha256(payload).hexdigest()
    (raw_dir / f"{digest}.gz").write_bytes(gzip.compress(payload))

    log_entry = {
        "feed": "bls-cpi",
        "url": "https://api.bls.gov/publicAPI/v2/timeseries/data/",
        "sent": 1777636800000,
        "recv": 1777636802000,
        "status": 200,
        "sha256": digest,
        "bytes": len(payload),
    }
    live.append(live_dir, "datalayer", 1777636800000, {**log_entry, "recv": None})
    live.append(live_dir, "datalayer", 1777636800000, log_entry)

    cas = CASStore(tmp_path / "fabric")
    with FabricCatalog() as cat:
        stats = ingest_datalayer(live_dir, cas=cas, catalog=cat)
        assert stats["records"] == 1
        assert stats["skipped"] == 1
        assert stats["documents"] == 1
        assert stats["observations"] >= 3

        assert not cat.pit_latest("2026-05-01T12:00:01Z")
        rows = cat.pit_latest("2026-05-01T12:00:02Z")
        assert {r["raw_hash"] for r in rows} == {digest}
        assert cas.get(digest) == payload
        by_metric = {r["metric"]: r["value_num"] for r in rows}
        assert by_metric["http_status"] == 200.0
        assert by_metric["gdp"] == pytest.approx(2.4)
        assert by_metric["nested.cpi"] == pytest.approx(3.1)
        assert rows[0]["license_class"] == "PUBLIC_DOMAIN"

        # Idempotent re-run skips duplicates cleanly
        stats2 = ingest_datalayer(live_dir, cas=cas, catalog=cat)
        assert stats2["documents"] == 0
        assert stats2["observations"] == 0
        assert cat.audit_invariants(now="2026-05-01T12:05:00Z")["passed"] is True
        with pytest.raises(ValueError, match="No usable polls"):
            ingest_datalayer(live_dir, cas=cas, catalog=cat, prefix="fetch")


def test_bank_polls_cross_midnight_and_reach_only_eligible_views(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    steps = iter(live.ms("2024-05-07T23:59:59Z") + ms for ms in (0, 1100, 1200, 1700, 2000, 2100))
    monkeypatch.setattr(datalayer, "now_ms", lambda: next(steps))
    feeds = {f["name"]: f for f in datalayer.feeds()["feeds"]}
    fx = (
        b'{"observations":[{"d":"2024-05-01","FXUSDCAD":{"v":"1.1"},"FXEURCAD":{"v":"1.4"}},'
        b'{"d":"2024-05-02","FXUSDCAD":{"v":"1.2"},"FXEURCAD":{"v":"1.5"}}]}'
    )
    rate = b'[{"data":"02/05/2024","valor":"0.04"}]'
    calls = iter(
        [
            ("https://www.bankofcanada.ca/valet/observations/FXUSDCAD,FXEURCAD/json?recent=5", 200, fx),
            ("https://api.bcb.gov.br/dados/serie/bcdata.sgs.11/dados/ultimos/5?formato=json", 200, rate),
            ("https://www.bankofcanada.ca/valet/observations/FXUSDCAD,FXEURCAD/json?recent=5", 503, b"unavailable"),
        ]
    )

    def reply(request: httpx.Request) -> httpx.Response:
        url, status, content = next(calls)
        assert request.method == "GET" and str(request.url) == url
        return httpx.Response(status, content=content)

    with httpx.Client(transport=httpx.MockTransport(reply)) as http:
        records = [datalayer.poll(http, feeds[name], tmp_path, keys={}) for name in ("boc-fx", "bcb-selic", "boc-fx")]
    assert list(live.read(tmp_path, "datalayer")) == records
    assert datalayer.body(tmp_path, records[2]["sha256"]) == b"unavailable"
    cas = CASStore(tmp_path / "store")
    with FabricCatalog() as cat:
        assert ingest_datalayer(tmp_path, cas=cas, catalog=cat) == {
            "records": 2,
            "observations": 7,
            "documents": 2,
            "skipped": 1,
        }
        assert not cat.pit_latest("2024-05-08T00:00:00Z")
        assert len(cat.pit_latest("2024-05-08T00:00:00.100Z")) == 5
        end = "2024-05-08T00:00:02Z"
        [selic] = cat.pit_latest(end, metric="selic_effective")
        assert selic["event_time"].day == 2 and cas.get(selic["raw_hash"]) == rate
        assert {r["event_time"].day for r in cat.pit_latest(end, metric="FXUSDCAD")} == {1, 2}
        public = CausalFabricService(cat, pod_view=PodView(pod_id="public", allowed_licenses=("PUBLIC_DOMAIN",)))
        assert not public.resolve_entity("boc-fx", as_of_utc=end)["entities"]
        assert not public.search_documents("FXUSDCAD", as_of_utc=end)["hits"]
        internal = CausalFabricService(cat, pod_view=PodView(pod_id="internal"))
        [hit] = internal.search_documents("FXUSDCAD", as_of_utc=end)["hits"]
        assert cas.get(hit["raw_hash"]) == fx
        assert not internal.search_documents("unavailable", as_of_utc=end)["hits"]
        assert cat.audit_invariants(now=end)["passed"]


def test_daily_snapshots_are_receipt_gated_and_revision_safe(tmp_path: Path) -> None:
    raw = tmp_path / "raw"
    raw.mkdir()
    spec = {f["name"]: f for f in datalayer.feeds()["feeds"]}
    manifests = load_all_manifests(Path(__file__).parents[1] / "manifests")
    t = live.ms("2024-05-10T13:00:00Z")

    def poll(feed: str, payload: bytes, delay: int, status: int = 200) -> str:
        digest = hashlib.sha256(payload).hexdigest()
        (raw / f"{digest}.gz").write_bytes(gzip.compress(payload))
        source = spec[feed]["source"]
        assert manifests[f"datalayer.{feed}"].license_class == terms.license_class(source) == "RESTRICTED_INTERNAL"
        item = {
            "feed": feed,
            "url": spec[feed]["url"],
            "sha256": digest,
            "status": status,
            "sent": t,
            "recv": t + delay,
        }
        live.append(tmp_path, "datalayer", t, item)
        return digest

    fx = b'{"observations":[{"d":"2024-05-09","FXUSDCAD":{"v":"1.2"},"FXEURCAD":{"v":"1.4"}}]}'
    # Newer vintage first, to catch order-dependent restatement handling.
    second = poll("boc-fx", fx.replace(b"1.2", b"1.3"), 3000)
    first = poll("boc-fx", fx, 1000)
    poll("bcb-selic", b'[{"data":"09/05/2024","valor":"0.04"}]', 2000)
    poll("boc-fx", fx, -1000)
    poll("boc-fx", fx, 4000, 429)
    poll("boc-fx", fx.replace(b"1.4", b"NaN"), 5000)
    poll("boc-fx", fx.replace(b"05-09", b"05-11"), 6000)
    poll("bcb-selic", b'[{"data":"09/05/2024","valor":"1","valor":"2"}]', 7000)
    poll("bcb-selic", b'[{"data":"31/04/2024","valor":"0.05"}]', 8000)
    cas = CASStore(tmp_path)
    with FabricCatalog() as cat:
        stats = ingest_datalayer(tmp_path, cas=cas, catalog=cat)
        assert stats == {"records": 3, "observations": 8, "documents": 3, "skipped": 6}
        assert not cat.pit_latest("2024-05-10T13:00:00Z")
        for sec, value, digest in [(1, 1.2, first), (3, 1.3, second)]:
            [row] = cat.pit_latest(f"2024-05-10T13:00:0{sec}Z", metric="FXUSDCAD")
            assert row["event_time"] == datetime(2024, 5, 9, tzinfo=UTC)
            assert (row["value_num"], row["unit"], row["raw_hash"]) == (value, "CAD/USD", digest)
            assert row["license_class"] == "RESTRICTED_INTERNAL"
        [rate] = cat.pit_latest("2024-05-10T13:00:02Z", metric="selic_effective")
        assert (rate["value_num"], rate["unit"]) == (0.04, "PERCENT_PER_BUSINESS_DAY")
        view = PodView(pod_id="public", allowed_licenses=("PUBLIC_DOMAIN",))
        assert not cat.pit_latest("2024-05-10T13:01:00Z", pod_view=view)
        assert ingest_datalayer(tmp_path, cas=cas, catalog=cat)["observations"] == 0
        assert cat.audit_invariants(now="2024-05-10T13:01:00Z")["passed"]


@pytest.mark.parametrize(("channel", "delay_ms"), [("l2Book", 500), ("l2Book-fast", -100)])
def test_hyperliquid_mmrec(tmp_path: Path, channel: str, delay_ms: int) -> None:
    root = tmp_path / "ws"
    path = root / channel / "20260501" / "10.1777629600000.jsonl.zst"
    path.parent.mkdir(parents=True)
    trades = root / "trades" / "20260501" / path.name
    trades.parent.mkdir(parents=True)
    trades.write_bytes(zstd.compress(b'{"recv":1777629600000,"conn":1,"msg":{"channel":"trades","data":[]}}\n'))
    event = datetime(2026, 5, 1, 10, tzinfo=UTC)
    t = int(event.timestamp() * 1000)
    book = {
        "coin": "ETH",
        "time": t,
        "levels": [[{"px": "3000", "sz": "4", "n": 1}], [{"px": "3002", "sz": "5", "n": 2}]],
    }
    frame = {"channel": "l2Book", "data": book}
    line = json.dumps({"recv": t + delay_ms, "conn": 1, "msg": frame}).encode() + b"\n"
    bad = b"{\n" + json.dumps({"conn": 1, "msg": frame}).encode() + b"\n" + line.replace(b'"3000"', b'"NaN"')
    path.write_bytes(zstd.compress(bad) + zstd.compress(line))
    cas = CASStore(tmp_path / "fabric")
    with FabricCatalog() as cat:
        stats = ingest_hyperliquid_path(root, cas=cas, catalog=cat, known_lag_ms=50, stride=3)
        assert stats == {"files": 1, "rows": 1, "observations": 6, "skipped": 3}
        known = event + timedelta(milliseconds=max(0, delay_ms) + 50)
        assert not cat.pit_latest(known - timedelta(milliseconds=1))
        rows = cat.pit_latest(known)
        digest = hashlib.sha256(line).hexdigest()
        assert {(r["event_time"], r["known_at"], r["raw_hash"]) for r in rows} == {(event, known, digest)}
        assert cas.get(digest) == line
        [(file_hash, payload_hash, number)] = cat.conn.execute(
            "SELECT file_hash, payload_hash, record_number FROM core.book_lineage WHERE evidence_hash = ?", [digest]
        ).fetchall()
        assert number == 4
        assert cas.get(file_hash) == path.read_bytes()
        assert cas.get(payload_hash) == bad + line
        assert {r["metric"]: r["value_num"] for r in rows}["mid_px"] == 3001
        assert ingest_hyperliquid_path(root, cas=cas, catalog=cat, known_lag_ms=50)["observations"] == 0
        assert cat.audit_invariants(now="2026-05-01T10:05:00Z")["passed"]
        cat.conn.execute("DELETE FROM core.raw_artifacts WHERE raw_hash = ?", [file_hash])
        assert cat.audit_invariants(now="2026-05-01T10:05:00Z")["orphan_raw_hash_violations"] == 1
        path.write_bytes(zstd.compress(bad))
        with pytest.raises(ValueError, match="No usable L2 books"):
            ingest_hyperliquid_path(root, cas=cas, catalog=cat)


def test_future_frames_cannot_change_decision_packet(tmp_path: Path) -> None:
    t = datetime(2020, 1, 1, 12, tzinfo=UTC)
    path = tmp_path / "quote.jsonl"
    cas = CASStore(tmp_path)
    packets = []
    for mid, future in [(100, 102), (100, 98), (100, None), (101, 102)]:
        first = _frame(t - timedelta(seconds=1), mid, 3, 1)
        path.write_bytes(first + (_frame(t + timedelta(seconds=60), future, 1, 3) if future else b""))
        with FabricCatalog() as cat:
            ingest_hyperliquid_path(path, cas=cas, catalog=cat)
            service = CausalFabricService(cat, pod_view=PodView(pod_id="synthetic"), pinned_as_of=t)
            entity = service.resolve_entity("SYN", as_of_utc=t)["entities"][0]["entity_id"]
            packet = service.query_pit_series(entity, ["mid_px", "top_bid_sz", "top_ask_sz"], as_of_utc=t)
            assert packet["count"] == 3
            assert {cas.get(r["raw_hash"]) for r in packet["observations"]} == {first}
            packets.append(packet)
            path.write_bytes(_frame(t - timedelta(seconds=1), 105, 3, 1))
            with pytest.raises(ValueError, match="Conflicting book evidence"):
                ingest_hyperliquid_path(path, cas=cas, catalog=cat)
    assert packets[0] == packets[1] == packets[2]
    assert packets[0]["observations"][0]["raw_hash"] != packets[3]["observations"][0]["raw_hash"]


def test_hyperliquid_bridge_and_kernel2_a18_export(tmp_path: Path) -> None:
    hl_dir = tmp_path / "snapshots" / "BTC"
    hl_dir.mkdir(parents=True)
    pq_file = hl_dir / "20260501.parquet"

    t0 = int(datetime(2026, 5, 1, 10, 0, tzinfo=UTC).timestamp() * 1000)
    rows = [
        {"time": t0, "bid_px": [99990.0], "bid_sz": [1.5], "ask_px": [100010.0], "ask_sz": [2.0], "mid": 100000.0},
        {
            "time": t0 + 30_000,
            "bid_px": [100090.0],
            "bid_sz": [1.0],
            "ask_px": [100110.0],
            "ask_sz": [1.5],
            "mid": 100100.0,
        },
        {
            "time": t0 + 60_000,
            "bid_px": [100190.0],
            "bid_sz": [1.2],
            "ask_px": [100210.0],
            "ask_sz": [1.8],
            "mid": 100200.0,
        },
    ]
    pq.write_table(pa.Table.from_pylist(rows), pq_file)

    ws_jsonl = tmp_path / "eth_ws.jsonl"
    ws_jsonl.write_text(
        json.dumps(
            {
                "coin": "ETH",
                "time": t0,
                "recv": t0,
                "levels": [[{"px": "3000.0", "sz": "4.0"}], [{"px": "3002.0", "sz": "5.0"}]],
            }
        )
        + "\n"
    )

    cas = CASStore(tmp_path / "fabric")
    with FabricCatalog() as cat:
        res_btc = ingest_archive_parquet(pq_file, cas=cas, catalog=cat, known_lag_ms=50)
        assert res_btc["rows"] == 3
        assert not cat.pit_latest("2026-05-01T10:00:00.049Z")
        archive_rows = cat.pit_latest("2026-05-01T10:00:00.050Z")
        assert len(archive_rows) == 6
        evidence = json.loads(cas.get(archive_rows[0]["raw_hash"]))
        assert evidence["book"]["mid"] == 100000 and evidence["recv"] is None
        assert cas.get(hashlib.sha256(pq_file.read_bytes()).hexdigest()) == pq_file.read_bytes()
        assert ingest_archive_parquet(pq_file, cas=cas, catalog=cat, known_lag_ms=50)["observations"] == 0
        res_walk = ingest_hyperliquid_path(tmp_path / "eth_ws.jsonl", cas=cas, catalog=cat, known_lag_ms=50)
        assert res_walk["files"] == 1
        assert res_walk["rows"] == 1

        btc_id = cat.upsert_entity(entity_type="CRYPTO_ASSET", canonical_name="BTC")
        k2_out = tmp_path / "k2_market"
        exported = export_kernel2_bar_market(
            cat,
            k2_out,
            coins=[Kernel2CoinSpec(name="BTC", entity_id=btc_id)],
            start_utc="2026-05-01T10:00:00Z",
            end_utc="2026-05-01T10:02:00Z",
            as_of_utc="2026-05-01T10:03:00Z",
            bar_span_ms=60_000,
        )
        assert exported.coin_bar_counts["BTC"] == 2
        header = json.loads(exported.header_path.read_text())
        assert header["venue"]["stale"] == 120_000
        assert header["sources"]["bars"]["span"] == 60_000
        btc_bars = pq.read_table(exported.parquet_paths["BTC"]).to_pylist()
        assert [bar["time"] for bar in btc_bars] == [t0 + 60_000, t0 + 120_000]
        assert btc_bars[1]["open"] == 100200.0
        assert btc_bars[0]["open"] == pytest.approx(100000.0)
        assert btc_bars[0]["close"] == pytest.approx(100100.0)

        with pytest.raises(ValueError, match="exceeds as_of_utc"):
            export_kernel2_bar_market(
                cat,
                k2_out / "leaky",
                coins=[Kernel2CoinSpec(name="BTC", entity_id=btc_id)],
                start_utc="2026-05-01T10:00:00Z",
                end_utc="2026-05-01T10:05:00Z",
                as_of_utc="2026-05-01T10:03:00Z",
            )


def test_bar_replay_freezes_each_close_before_ranking_revisions(tmp_path: Path) -> None:
    start = datetime(2026, 3, 1, tzinfo=UTC)
    end = start + timedelta(minutes=2)
    cas = CASStore(tmp_path)
    with FabricCatalog() as cat:
        entity = cat.upsert_entity(entity_type="CRYPTO_ASSET", canonical_name="TEST")
        for event, known, price, state in [
            (0, 0, 100, "ORIGINAL"),
            (0, 61, 999, "RESTATED"),
            (10, 11, 250, "ORIGINAL"),
            (10, 60, 0, "RETRACTED"),
            (20, 60, 105, "ORIGINAL"),
            (30, 61, 150, "ORIGINAL"),
            (60, 62, 104, "ORIGINAL"),
            (120, 120, 200, "ORIGINAL"),
        ]:
            raw = cas.put(f"{event}:{known}:{price}".encode())
            cat.record_artifact(raw, source_id="test", ingested_at=start + timedelta(seconds=known))
            cat.add_observation(
                entity_id=entity,
                source_id="test",
                metric="mid_px",
                event_time=start + timedelta(seconds=event),
                known_at=start + timedelta(seconds=known),
                value_num=price,
                revision_state=state,
                revision_id=1 if state == "ORIGINAL" else 2,
                raw_hash=raw.sha256,
            )
        export = export_kernel2_bar_market(
            cat,
            tmp_path / "bars",
            coins=[Kernel2CoinSpec("TEST", entity)],
            start_utc=start,
            end_utc=end,
            as_of_utc=end,
            extra_observation_metrics=[(entity, "mid_px", "USD", 2000)],
        )
        bars = pq.read_table(export.parquet_paths["TEST"]).to_pylist()
        assert [(b["open"], b["high"], b["low"], b["close"]) for b in bars] == [
            (100, 105, 100, 105),
            (104, 104, 104, 104),
        ]
        observations = pq.read_table(export.parquet_paths["obs:mid_px"]).to_pylist()
        assert [r["value"] for r in observations] == [100, 250, 104]
