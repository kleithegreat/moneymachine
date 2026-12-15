"""Differential tests: the OCaml adapters (`mmcatalog datalayer | hyperliquid | kernel2-export`) against
`fabric.adapters`.

Python is kept here only to drive the existing Python adapters (ADR-0002 exception). Every fixture is
synthetic and dated before the forward window. Each scenario runs the Python adapter on one catalog and the
OCaml subcommand on another, both writing one CAS root (content-addressed, so the objects and their URIs are
shared), then requires the same results or error kinds and messages, the same rows in every catalog table,
and the same exported files. It mirrors `test_adapters.py` and adds randomized malformed records.
"""

from __future__ import annotations

import gzip
import hashlib
import json
import random
import shutil
import subprocess
from collections.abc import Callable
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

import duckdb
import httpx
import pyarrow as pa
import pyarrow.parquet as pq
import pytest
import zstandard as zstd

from fabric.adapters import (
    Kernel2CoinSpec,
    export_kernel2_bar_market,
    ingest_archive_parquet,
    ingest_datalayer,
    ingest_hyperliquid_path,
    ingest_ws_jsonl,
)
from fabric.cas import CASStore
from fabric.catalog import FabricCatalog
from fabric.tests.test_smoke import _frame
from fabric.views import PodView
from ingest import datalayer, live, terms

MMCATALOG = "mmcatalog"

pytestmark = pytest.mark.skipif(shutil.which(MMCATALOG) is None, reason="mmcatalog is not on PATH")


# --- harness ----------------------------------------------------------------------------------


def _ocaml(*args: str, stdin: str = "") -> dict[str, Any]:
    proc = subprocess.run([MMCATALOG, *args], input=stdin, capture_output=True, text=True, check=False)
    lines = proc.stdout.splitlines()
    assert len(lines) == 1, (args, proc.stdout, proc.stderr)
    result: dict[str, Any] = json.loads(lines[0])
    assert (proc.returncode == 0) == ("ok" in result), (args, proc.returncode, result)
    return result


def _py(call: Callable[[], Any]) -> dict[str, Any]:
    try:
        return {"ok": call()}
    except ValueError as exc:
        return {"error": "ValueError", "message": str(exc)}


def _tables(conn: duckdb.DuckDBPyConnection) -> dict[str, list[tuple[Any, ...]]]:
    names = [
        row[0]
        for row in conn.execute(
            "SELECT table_name FROM information_schema.tables "
            "WHERE table_schema = 'core' AND table_type = 'BASE TABLE' ORDER BY table_name"
        ).fetchall()
    ]
    return {name: conn.execute(f"SELECT * FROM core.{name} ORDER BY ALL").fetchall() for name in names}


def _ocaml_tables(db: Path) -> dict[str, list[tuple[Any, ...]]]:
    with duckdb.connect(str(db), read_only=True) as conn:
        return _tables(conn)


def _assert_same_catalogs(cat: FabricCatalog, db: Path) -> None:
    ours, theirs = _ocaml_tables(db), _tables(cat.conn)
    assert ours.keys() == theirs.keys()
    for name in theirs:
        assert ours[name] == theirs[name], name


def _assert_same(ours: dict[str, Any], theirs: dict[str, Any]) -> None:
    if "error" in theirs:
        assert ours.get("error") == theirs["error"], (ours, theirs)
        assert ours["message"] == theirs["message"], (ours, theirs)
    else:
        assert ours == theirs


class Pair:
    """One Python catalog and one OCaml catalog file sharing a CAS root."""

    def __init__(self, tmp: Path) -> None:
        self.tmp = tmp
        tmp.mkdir(parents=True, exist_ok=True)
        self.cas_root = tmp / "fabric"
        self.cas = CASStore(self.cas_root)
        self.db = tmp / "ocaml.duckdb"
        self.cat = FabricCatalog()

    def close(self) -> None:
        self.cat.close()

    def cas_args(self) -> list[str]:
        return ["--db", str(self.db), "--cas-root", str(self.cas_root)]

    def check(self) -> None:
        _assert_same_catalogs(self.cat, self.db)

    def replay(self, op: str, **args: Any) -> Any:
        proc = subprocess.run(
            [MMCATALOG, "replay", "--db", str(self.db)],
            input=json.dumps({"op": op, "args": args}) + "\n",
            capture_output=True,
            text=True,
            check=True,
        )
        return json.loads(proc.stdout)["ok"]


@pytest.fixture
def pair(tmp_path: Path) -> Any:
    p = Pair(tmp_path)
    yield p
    p.close()


# --- datalayer ----------------------------------------------------------------------------------


def _licenses(tmp: Path, feeds: list[str]) -> Path:
    """`terms.license_class` for every source the bridge can ask about, as the `--licenses` table."""
    sources = {f["source"] for f in datalayer.feeds()["feeds"]} | set(feeds)
    path = tmp / "licenses.json"
    path.write_text(json.dumps({s: terms.license_class(s) for s in sorted(sources)}))
    return path


def _datalayer_both(
    pair: Pair, live_dir: Path, feeds_seen: list[str], **kwargs: Any
) -> tuple[dict[str, Any], dict[str, Any]]:
    args = ["datalayer", str(live_dir), *pair.cas_args(), "--feeds-file", str(datalayer.FEEDS)]
    args += ["--licenses", str(_licenses(pair.tmp, feeds_seen))]
    if "prefix" in kwargs:
        args += ["--prefix", kwargs["prefix"]]
    for feed in kwargs.get("feeds") or []:
        args += ["--feed", feed]
    if kwargs.get("limit") is not None:
        args += ["--limit", str(kwargs["limit"])]
    theirs = _py(lambda: ingest_datalayer(live_dir, cas=pair.cas, catalog=pair.cat, **kwargs))
    ours = _ocaml(*args)
    _assert_same(ours, theirs)
    return ours, theirs


def test_datalayer_generic_payload_and_idempotence(pair: Pair, tmp_path: Path) -> None:
    live_dir = tmp_path / "live"
    raw_dir = live_dir / "raw"
    raw_dir.mkdir(parents=True)
    payload = json.dumps({"gdp": 2.4, "nested": {"cpi": 3.1}, "flag": True}).encode()
    digest = hashlib.sha256(payload).hexdigest()
    (raw_dir / f"{digest}.gz").write_bytes(gzip.compress(payload))
    entry = {
        "feed": "bls-cpi",
        "url": "https://api.bls.gov/publicAPI/v2/timeseries/data/",
        "sent": 1777636800000,
        "recv": 1777636802000,
        "status": 200,
        "sha256": digest,
        "bytes": len(payload),
    }
    live.append(live_dir, "datalayer", 1777636800000, {**entry, "recv": None})
    live.append(live_dir, "datalayer", 1777636800000, entry)
    with (live_dir / "datalayer-20260501.jsonl").open("a") as f:
        f.write('{"feed": "torn\n')

    ours, _ = _datalayer_both(pair, live_dir, ["bls-cpi"])
    assert ours["ok"] == {"records": 1, "skipped": 1, "observations": 3, "documents": 1}
    pair.check()
    again, _ = _datalayer_both(pair, live_dir, ["bls-cpi"])
    assert again["ok"]["observations"] == again["ok"]["documents"] == 0
    pair.check()
    failed, _ = _datalayer_both(pair, live_dir, ["bls-cpi"], prefix="fetch")
    assert failed["message"].startswith("No usable polls")
    audit = subprocess.run(
        [MMCATALOG, "audit", "--db", str(pair.db), "--now", "2026-05-01T12:05:00Z"], capture_output=True, check=True
    )
    assert json.loads(audit.stdout)["passed"] is True


def test_datalayer_filters_and_limits(pair: Pair, tmp_path: Path) -> None:
    live_dir = tmp_path / "live"
    (live_dir / "raw").mkdir(parents=True)
    t = live.ms("2025-03-04T05:06:07Z")
    for i, feed in enumerate(["bls-cpi-u", "bea-gdp", "bls-cpi-u", "nws-alerts"]):
        payload = json.dumps({"v": i, "w": [i, i + 0.5]}).encode()
        digest = hashlib.sha256(payload).hexdigest()
        (live_dir / "raw" / f"{digest}.gz").write_bytes(gzip.compress(payload))
        live.append(live_dir, "datalayer", t, {"feed": feed, "status": 200, "sha256": digest, "recv": t + i})
    feeds = ["bls-cpi-u", "bea-gdp", "nws-alerts"]
    _datalayer_both(pair, live_dir, feeds, feeds=["bls-cpi-u"], limit=1)
    pair.check()
    _datalayer_both(pair, live_dir, feeds, feeds=["nws-alerts", "missing"])
    pair.check()
    _datalayer_both(pair, live_dir, feeds, feeds=["missing"])
    _datalayer_both(pair, live_dir, feeds)
    pair.check()


def test_bank_polls_cross_midnight(pair: Pair, tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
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

    live_dir = tmp_path / "live"
    with httpx.Client(transport=httpx.MockTransport(reply)) as http:
        for name in ("boc-fx", "bcb-selic", "boc-fx"):
            datalayer.poll(http, feeds[name], live_dir, keys={})
    ours, _ = _datalayer_both(pair, live_dir, [])
    assert ours["ok"] == {"records": 2, "observations": 7, "documents": 2, "skipped": 1}
    pair.check()


def test_daily_snapshots_receipt_gated_and_revision_safe(pair: Pair, tmp_path: Path) -> None:
    live_dir = tmp_path / "live"
    raw = live_dir / "raw"
    raw.mkdir(parents=True)
    spec = {f["name"]: f for f in datalayer.feeds()["feeds"]}
    t = live.ms("2024-05-10T13:00:00Z")

    def poll(feed: str, payload: bytes, delay: int, status: int = 200, url: str | None = None) -> None:
        digest = hashlib.sha256(payload).hexdigest()
        (raw / f"{digest}.gz").write_bytes(gzip.compress(payload))
        item = {
            "feed": feed,
            "url": url or spec[feed]["url"],
            "sha256": digest,
            "status": status,
            "sent": t,
            "recv": t + delay,
        }
        live.append(live_dir, "datalayer", t, item)

    fx = b'{"observations":[{"d":"2024-05-09","FXUSDCAD":{"v":"1.2"},"FXEURCAD":{"v":"1.4"}}]}'
    poll("boc-fx", fx.replace(b"1.2", b"1.3"), 3000)
    poll("boc-fx", fx, 1000)
    poll("bcb-selic", b'[{"data":"09/05/2024","valor":"0.04"}]', 2000)
    poll("boc-fx", fx, -1000)
    poll("boc-fx", fx, 4000, 429)
    poll("boc-fx", fx.replace(b"1.4", b"NaN"), 5000)
    poll("boc-fx", fx.replace(b"05-09", b"05-11"), 6000)
    poll("bcb-selic", b'[{"data":"09/05/2024","valor":"1","valor":"2"}]', 7000)
    poll("bcb-selic", b'[{"data":"31/04/2024","valor":"0.05"}]', 8000)
    poll("boc-fx", fx.replace(b"1.2", b"1.25"), 9000, url="https://example.org/other")
    ours, _ = _datalayer_both(pair, live_dir, [])
    assert ours["ok"] == {"records": 3, "observations": 8, "documents": 3, "skipped": 7}
    pair.check()
    again, _ = _datalayer_both(pair, live_dir, [])
    assert again["ok"]["observations"] == 0
    pair.check()


def test_datalayer_search_index_gets_new_documents(pair: Pair, tmp_path: Path) -> None:
    live_dir = tmp_path / "live"
    (live_dir / "raw").mkdir(parents=True)
    payload = b'{"headline": 1.5}'
    digest = hashlib.sha256(payload).hexdigest()
    (live_dir / "raw" / f"{digest}.gz").write_bytes(gzip.compress(payload))
    t = live.ms("2025-01-02T03:04:05Z")
    live.append(live_dir, "datalayer", t, {"feed": "bea-gdp", "status": 200, "sha256": digest, "recv": t})
    index = tmp_path / "search.jsonl"
    args = ["datalayer", str(live_dir), *pair.cas_args(), "--feeds-file", str(datalayer.FEEDS)]
    args += ["--licenses", str(_licenses(tmp_path, [])), "--search-index", str(index)]
    assert _ocaml(*args)["ok"]["documents"] == 1
    assert _ocaml(*args)["ok"]["documents"] == 0
    docs = [json.loads(line) for line in index.read_text().splitlines()]
    assert sum(1 for d in docs if d.get("raw_hash") == digest) >= 1


def _random_json(rng: random.Random, depth: int = 0) -> Any:
    kind = rng.randrange(9 if depth < 3 else 6)
    if kind == 0:
        return rng.choice([True, False, None])
    if kind == 1:
        return rng.randint(-(10**6), 10**6)
    if kind == 2:
        return rng.choice([10**20, -(10**19), 2**63, 0, -0])
    if kind == 3:
        return rng.choice([0.1, -2.5, 1e300, 1e-310, 3.0, float("nan"), float("inf")])
    if kind == 4:
        return rng.choice(["x", "", "1.5", "naïve"])
    if kind == 5:
        return rng.uniform(-1e6, 1e6)
    if kind in (6, 7):
        keys = ["a", "b", "", "Z", "é", "a.b", "10", "2"]
        return {rng.choice(keys): _random_json(rng, depth + 1) for _ in range(rng.randrange(6))}
    return [_random_json(rng, depth + 1) for _ in range(rng.choice([0, 1, 3, 8, 9, 12]))]


def _random_body(rng: random.Random) -> bytes:
    kind = rng.randrange(8)
    if kind == 0:
        return b"not json \xff\xfe"
    if kind == 1:
        return json.dumps({"many": list(range(40)), "deep": {str(i): i for i in range(40)}}).encode()
    if kind == 2:
        return b'{"a": 1, "a": 2.5, "\xc3\xa9": [1, 2]}'
    if kind == 3:
        return ("é" * 25_000).encode() + b"\xe2\x82"
    return json.dumps(_random_json(rng)).encode()


def _pick(rng: random.Random, valid: list[Any], invalid: list[Any], p: float = 0.85) -> Any:
    """One of `valid` with probability `p`, else one of `invalid`: most records stay usable."""
    return rng.choice(valid if rng.random() < p else invalid)


def _random_poll(rng: random.Random, live_dir: Path, base: int) -> dict[str, Any] | str:
    body = _random_body(rng)
    digest = hashlib.sha256(body).hexdigest()
    stored = _pick(rng, [gzip.compress(body)], [gzip.compress(body)[:-3], None, gzip.compress(body) + b"x"])
    if stored is not None:
        (live_dir / "raw" / f"{digest}.gz").write_bytes(stored)
    recv = base + rng.randrange(10**7)
    stamp = _pick(
        rng,
        [recv, recv / 1000, float(recv), datetime.fromtimestamp(recv / 1000, UTC).isoformat(), recv // 1000 + 5e-7],
        ["2025-13-01", True, None, [recv]],
    )
    item: dict[str, Any] = {
        "feed": _pick(rng, ["bls-cpi-u", "bea-gdp", "custom/index", "nws-alerts"], ["", 5, None]),
        "url": rng.choice(["https://example.org/x", "", None, 7, ["u"]]),
        "status": _pick(rng, [200, 200, 200.0, True], ["200", 503, None]),
        "sha256": _pick(rng, [digest], [digest.upper(), "0" * 64, 12]),
        "recv": stamp,
    }
    if rng.random() < 0.6:
        item["sent"] = _pick(rng, [recv - rng.randrange(5000), recv], [recv + 1000, None, "x"])
    if rng.random() < 0.5:
        item["bytes"] = _pick(rng, [len(body), float(len(body))], [len(body) + 1, None])
    for key in [k for k in item if rng.random() < 0.02]:
        del item[key]
    if rng.random() < 0.03:
        return rng.choice(['["list"]', "42", "{broken"])
    return item


@pytest.mark.parametrize("seed", range(6))
def test_datalayer_randomized_records(pair: Pair, tmp_path: Path, seed: int) -> None:
    rng = random.Random(seed)
    live_dir = tmp_path / "live"
    (live_dir / "raw").mkdir(parents=True)
    base = live.ms("2025-06-01T00:00:00Z")
    for day in range(2):
        with (live_dir / f"datalayer-2025060{day + 1}.jsonl").open("w") as f:
            for _ in range(30):
                poll = _random_poll(rng, live_dir, base)
                f.write((poll if isinstance(poll, str) else json.dumps(poll)) + "\n")
    _datalayer_both(pair, live_dir, ["bls-cpi-u", "bea-gdp", "custom", "custom/index", "nws-alerts"])
    pair.check()


# --- hyperliquid --------------------------------------------------------------------------------


def _hyperliquid_both(pair: Pair, path: Path, **kwargs: Any) -> tuple[dict[str, Any], dict[str, Any]]:
    args = ["hyperliquid", str(path), *pair.cas_args()]
    if kwargs.get("coin") is not None:
        args += ["--coin", kwargs["coin"]]
    for key in ("known_lag_ms", "stride"):
        if key in kwargs:
            args += ["--" + key.replace("_", "-"), str(kwargs[key])]
    theirs = _py(lambda: ingest_hyperliquid_path(path, cas=pair.cas, catalog=pair.cat, **kwargs))
    ours = _ocaml(*args)
    _assert_same(ours, theirs)
    return ours, theirs


@pytest.mark.parametrize(("channel", "delay_ms"), [("l2Book", 500), ("l2Book-fast", -100)])
def test_hyperliquid_mmrec(pair: Pair, tmp_path: Path, channel: str, delay_ms: int) -> None:
    root = tmp_path / "ws"
    path = root / channel / "20260501" / "10.1777629600000.jsonl.zst"
    path.parent.mkdir(parents=True)
    trades = root / "trades" / "20260501" / path.name
    trades.parent.mkdir(parents=True)
    trades.write_bytes(zstd.compress(b'{"recv":1777629600000,"conn":1,"msg":{"channel":"trades","data":[]}}\n'))
    t = int(datetime(2026, 5, 1, 10, tzinfo=UTC).timestamp() * 1000)
    book = {"coin": "ETH", "time": t, "levels": [[{"px": "3000", "sz": "4", "n": 1}], [{"px": "3002", "sz": "5"}]]}
    frame = {"channel": "l2Book", "data": book}
    line = json.dumps({"recv": t + delay_ms, "conn": 1, "msg": frame}).encode() + b"\n"
    bad = b"{\n" + json.dumps({"conn": 1, "msg": frame}).encode() + b"\n" + line.replace(b'"3000"', b'"NaN"')
    path.write_bytes(zstd.compress(bad) + zstd.compress(line))
    ours, _ = _hyperliquid_both(pair, root, known_lag_ms=50, stride=3)
    assert ours["ok"] == {"files": 1, "rows": 1, "observations": 6, "skipped": 3}
    pair.check()
    again, _ = _hyperliquid_both(pair, root, known_lag_ms=50)
    assert again["ok"]["observations"] == 0
    pair.check()
    path.write_bytes(zstd.compress(bad))
    failed, _ = _hyperliquid_both(pair, root)
    assert failed["message"].startswith("No usable L2 books")
    _hyperliquid_both(pair, tmp_path / "missing")


def test_future_frames_cannot_change_decision_packet(tmp_path: Path) -> None:
    t = datetime(2020, 1, 1, 12, tzinfo=UTC)
    for i, (mid, future) in enumerate([(100, 102), (100, 98), (100, None), (101, 102)]):
        pair = Pair(tmp_path / str(i))
        path = pair.tmp / "quote.jsonl"
        first = _frame(t - timedelta(seconds=1), mid, 3, 1)
        path.write_bytes(first + (_frame(t + timedelta(seconds=60), future, 1, 3) if future else b""))
        _hyperliquid_both(pair, path)
        pair.check()
        path.write_bytes(_frame(t - timedelta(seconds=1), 105, 3, 1))
        failed, _ = _hyperliquid_both(pair, path)
        assert failed["message"].startswith("Conflicting book evidence")
        pair.check()
        pair.close()


def test_hyperliquid_single_file_kinds_and_bad_arguments(pair: Pair, tmp_path: Path) -> None:
    path = tmp_path / "BTC" / "book.jsonl"
    path.parent.mkdir()
    path.write_bytes(_frame(datetime(2021, 2, 3, tzinfo=UTC), 50, 1, 2))
    theirs = _py(
        lambda: ingest_ws_jsonl(
            path, cas=pair.cas, catalog=pair.cat, source_id="custom_ws", license_class="RESTRICTED_INTERNAL"
        )
    )
    ours = _ocaml(
        "hyperliquid", str(path), *pair.cas_args(), "--as", "ws", "--source-id", "custom_ws",
        "--license-class", "RESTRICTED_INTERNAL",
    )  # fmt: skip
    _assert_same(ours, theirs)
    pair.check()
    _hyperliquid_both(pair, path, stride=0)
    _hyperliquid_both(pair, path, known_lag_ms=-1)


def test_ocaml_fails_closed_on_non_ascii_symbols(pair: Pair, tmp_path: Path) -> None:
    path = tmp_path / "book.jsonl"
    path.write_bytes(_frame(datetime(2021, 2, 3, tzinfo=UTC), 50, 1, 2).replace(b'"SYN"', b'"\\u00e9th"'))
    result = _ocaml("hyperliquid", str(path), *pair.cas_args())
    assert result["error"] == "ValueError" and "non-ASCII" in result["message"]


def _level(rng: random.Random) -> Any:
    return _pick(
        rng,
        ["3000", "1_000.5", " 12 ", "1e3", ".5", "5.", 7, 2.5, -1.0, "-0", "+4E-2"],
        ["nan", "inf", "1__0", "", "_1", "1_", "0x10", True, None, 10**400, [1]],
        p=0.95,
    )


def _random_book_line(rng: random.Random, t: int) -> bytes:
    time = _pick(rng, [t], [float(t), str(t), True, None, 10**20, -(10**15)], p=0.9)
    bids, asks = [{"px": _level(rng), "sz": _level(rng)}], [{"px": _level(rng), "sz": _level(rng), "n": 1}]
    levels = _pick(rng, [[bids, asks]], [[bids], [[], asks], "ab", {"a": 1, "b": 2}, None, [bids, asks, asks]], p=0.9)
    row: dict[str, Any] = {
        "coin": _pick(rng, ["eth", "BTC", "sol-perp"], ["", "  ", "\x1f", None, 3], p=0.9),
        "time": time,
        "levels": levels,
    }
    if rng.random() < 0.3:
        row["mid"] = rng.choice([None, 100.5, "101", float("nan"), False])
    for key in [k for k in row if rng.random() < 0.03]:
        del row[key]
    if rng.random() < 0.5:
        frame = {"channel": _pick(rng, ["l2Book"], ["trades", None], p=0.95), "data": row}
        recv = _pick(rng, [t + rng.randrange(-500, 2000)], [None, "x", float(t)], p=0.95)
        obj: Any = {"recv": recv, "conn": 0, "msg": frame}
    else:
        obj = {**row, "recv": t + rng.randrange(0, 2000)} if rng.random() < 0.9 else row
    kind = rng.randrange(40)
    if kind == 0:
        return b"\xef\xbb\xbf" + json.dumps(obj).encode() + b"\n"
    if kind == 1:
        return b"\xff" + json.dumps(obj).encode() + b"\n"
    if kind == 2:
        return b"\n"
    if kind == 3:
        return b"[1, 2]\n"
    return json.dumps(obj).encode() + b"\n"


@pytest.mark.parametrize("seed", range(6))
def test_hyperliquid_randomized_lines(pair: Pair, tmp_path: Path, seed: int) -> None:
    rng = random.Random(seed)
    root = tmp_path / "rec"
    t0 = int(datetime(2025, 7, 1, tzinfo=UTC).timestamp() * 1000)
    for n in range(3):
        coin_dir = root / rng.choice(["l2Book", "l2Book-fast", "events"]) / f"2025070{n}"
        coin_dir.mkdir(parents=True, exist_ok=True)
        lines = b"".join(_random_book_line(rng, t0 + 100_000 * n + 1000 * i) for i in range(25))
        lines += _frame(datetime(2025, 7, 1, n, tzinfo=UTC), 100 + n, 1, 2)
        name = f"{n}.jsonl.zst" if rng.random() < 0.5 else f"{n}.jsonl"
        (coin_dir / name).write_bytes(zstd.compress(lines) if name.endswith(".zst") else lines[:-1])
    _hyperliquid_both(pair, root, known_lag_ms=rng.choice([0, 7]), stride=rng.choice([1, 2]), coin="dflt")
    pair.check()


def _random_parquet_rows(rng: random.Random, t0: int) -> list[dict[str, Any]]:
    rows = []
    for i in range(20):
        bid = rng.choice([[99.0], [], None, [99.5, 98.0], [float("nan")]])
        ask = rng.choice([[101.0], [101.25], None])
        rows.append(
            {
                "time": t0 + 1000 * i if rng.random() < 0.9 else None,
                "bid_px": bid,
                "bid_sz": rng.choice([[1.0], None]),
                "ask_px": ask,
                "ask_sz": rng.choice([[2.0], [0.0]]),
                "mid": rng.choice([None, None, 100.0, float("nan"), -1.0]),
                "coin": rng.choice([None, "eth", ""]),
            }
        )
    return rows


@pytest.mark.parametrize("seed", range(3))
def test_hyperliquid_randomized_parquet(pair: Pair, tmp_path: Path, seed: int) -> None:
    rng = random.Random(seed)
    t0 = int(datetime(2025, 8, 1, tzinfo=UTC).timestamp() * 1000)
    path = tmp_path / "snapshots" / "BTC" / "20250801.parquet"
    path.parent.mkdir(parents=True)
    rows = _random_parquet_rows(rng, t0)
    if seed == 1:
        for r in rows:
            r["recv"] = r["time"] + 5 if r["time"] is not None and rng.random() < 0.7 else None
    pq.write_table(pa.Table.from_pylist(rows), path)
    _hyperliquid_both(pair, path, known_lag_ms=rng.choice([0, 50]), stride=rng.choice([1, 3]))
    pair.check()


# --- kernel2 --------------------------------------------------------------------------------------


def _export_both(
    tmp: Path, cat: FabricCatalog, db: Path, name: str, request: dict[str, Any], pod_view: PodView | None = None
) -> tuple[dict[str, Any], dict[str, Any]]:
    py_out, oc_out = tmp / f"py_{name}", tmp / f"oc_{name}"
    coins = [Kernel2CoinSpec(**c) for c in request["coins"]]
    kwargs = {k: v for k, v in request.items() if k != "coins"}
    theirs = _py(lambda: export_kernel2_bar_market(cat, py_out, coins=coins, pod_view=pod_view, **kwargs))
    payload = {**request, "pod_view": pod_view.model_dump(mode="json") if pod_view is not None else None}
    ours = _ocaml("kernel2-export", str(oc_out), "--db", str(db), stdin=json.dumps(payload))
    if "error" in theirs:
        _assert_same(ours, theirs)
        return ours, theirs
    result = theirs["ok"]
    got = ours["ok"]
    assert got["output_dir"] == str(oc_out)
    assert got["header_path"] == str(oc_out / "header.json")
    assert (got["coin_bar_counts"], got["as_of_utc"], got["pod_id"], got["observation_sources"]) == (
        result.coin_bar_counts,
        result.as_of_utc,
        result.pod_id,
        result.observation_sources,
    )
    assert got["parquet_paths"] == {k: str(oc_out / p.name) for k, p in result.parquet_paths.items()}
    assert (oc_out / "header.json").read_bytes() == result.header_path.read_bytes()
    for key, py_path in result.parquet_paths.items():
        mine, ref = pq.read_table(got["parquet_paths"][key]), pq.read_table(py_path)
        assert [(f.name, f.type) for f in mine.schema] == [(f.name, f.type) for f in ref.schema]
        assert mine.to_pylist() == ref.to_pylist()
    return ours, theirs


def test_hyperliquid_archive_then_kernel2_export(pair: Pair, tmp_path: Path) -> None:
    hl_dir = tmp_path / "snapshots" / "BTC"
    hl_dir.mkdir(parents=True)
    pq_file = hl_dir / "20260501.parquet"
    t0 = int(datetime(2026, 5, 1, 10, tzinfo=UTC).timestamp() * 1000)
    rows = [
        {
            "time": t0 + 30_000 * i,
            "bid_px": [m - 10.0],
            "bid_sz": [1.5],
            "ask_px": [m + 10.0],
            "ask_sz": [2.0],
            "mid": m,
        }
        for i, m in enumerate([100000.0, 100100.0, 100200.0])
    ]
    pq.write_table(pa.Table.from_pylist(rows), pq_file)
    theirs = _py(lambda: ingest_archive_parquet(pq_file, cas=pair.cas, catalog=pair.cat, known_lag_ms=50))
    ours = _ocaml("hyperliquid", str(pq_file), *pair.cas_args(), "--as", "parquet", "--known-lag-ms", "50")
    _assert_same(ours, theirs)
    pair.check()
    ws = tmp_path / "eth_ws.jsonl"
    ws.write_text(json.dumps({"coin": "ETH", "time": t0, "recv": t0, "levels": [[{"px": "3000.0", "sz": "4"}], []]}))
    _hyperliquid_both(pair, ws, known_lag_ms=50)
    ws.write_text(json.dumps({"coin": "ETH", "time": t0, "recv": t0, "levels": [[{"px": "3000", "sz": "4"}]] * 2}))
    _hyperliquid_both(pair, ws, known_lag_ms=50)
    pair.check()

    named = {"entity_type": "CRYPTO_ASSET", "canonical_name": "BTC", "updated_at": "2026-05-01T09:00:00Z"}
    btc = pair.cat.upsert_entity(entity_type="CRYPTO_ASSET", canonical_name="BTC", updated_at=named["updated_at"])
    assert pair.replay("upsert_entity", **named) == btc
    pair.check()
    request: dict[str, Any] = {
        "coins": [{"name": "BTC", "entity_id": btc}],
        "start_utc": "2026-05-01T10:00:00Z",
        "end_utc": "2026-05-01T10:02:00Z",
        "as_of_utc": "2026-05-01T10:03:00Z",
        "bar_span_ms": 60_000,
    }
    _export_both(tmp_path, pair.cat, pair.db, "ok", request)
    _export_both(tmp_path, pair.cat, pair.db, "leaky", {**request, "end_utc": "2026-05-01T10:05:00Z"})
    _export_both(tmp_path, pair.cat, pair.db, "empty", {**request, "start_utc": request["end_utc"]})
    _export_both(tmp_path, pair.cat, pair.db, "grid", {**request, "start_utc": "2026-05-01T10:00:00.5Z"})
    _export_both(tmp_path, pair.cat, pair.db, "stale", {**request, "stale_ms": 60_000})
    _export_both(tmp_path, pair.cat, pair.db, "span", {**request, "bar_span_ms": 0})
    bad_coin = {**request, "coins": [{"name": "BTC", "entity_id": btc, "sz_decimals": 7}]}
    _export_both(tmp_path, pair.cat, pair.db, "precision", bad_coin)


def test_bar_replay_freezes_each_close_before_ranking_revisions(tmp_path: Path) -> None:
    start = datetime(2026, 3, 1, tzinfo=UTC)
    end = start + timedelta(minutes=2)
    db = tmp_path / "catalog.duckdb"
    cas = CASStore(tmp_path)
    with FabricCatalog(db) as cat:
        entity = cat.upsert_entity(entity_type="CRYPTO_ASSET", canonical_name="TEST")
        other = cat.upsert_entity(entity_type="CRYPTO_ASSET", canonical_name="MIXED")
        for event, known, price, state, source, who in [
            (0, 0, 100, "ORIGINAL", "test", entity),
            (0, 61, 999, "RESTATED", "test", entity),
            (10, 11, 250, "ORIGINAL", "test", entity),
            (10, 60, 0, "RETRACTED", "test", entity),
            (20, 60, 105, "ORIGINAL", "test", entity),
            (30, 61, 150, "ORIGINAL", "test", entity),
            (60.0005, 62, 104, "ORIGINAL", "test", entity),
            (120, 120, 200, "ORIGINAL", "test", entity),
            (5, 6, 1, "ORIGINAL", "a", other),
            (7, 8, 2, "ORIGINAL", "b", other),
        ]:
            raw = cas.put(f"{event}:{known}:{price}:{source}".encode())
            cat.record_artifact(raw, source_id=source, ingested_at=start + timedelta(seconds=known))
            cat.add_observation(
                entity_id=who,
                source_id=source,
                metric="mid_px",
                event_time=start + timedelta(seconds=event),
                known_at=start + timedelta(seconds=known),
                value_num=price,
                revision_state=state,
                revision_id=1 if state == "ORIGINAL" else 2,
                raw_hash=raw.sha256,
            )
    copy = tmp_path / "ocaml.duckdb"
    shutil.copyfile(db, copy)
    request: dict[str, Any] = {
        "coins": [{"name": "TEST", "entity_id": entity}],
        "start_utc": start.isoformat(),
        "end_utc": end.isoformat(),
        "as_of_utc": end.isoformat(),
        "extra_observation_metrics": [[entity, "mid_px", "USD", 2000]],
    }
    with FabricCatalog(db, read_only=True) as cat:
        _export_both(tmp_path, cat, copy, "bars", request)
        _export_both(tmp_path, cat, copy, "stale", {**request, "stale_ms": 90_000, "cash": "5", "fill_mode": "x"})
        view = PodView(pod_id="only_a", allowed_sources=("a",))
        mixed = {**request, "coins": [{"name": "M", "entity_id": other, "figures": 2}]}
        _export_both(tmp_path, cat, copy, "mixed", mixed)
        _export_both(tmp_path, cat, copy, "view", mixed, pod_view=view)
