"""Adapter ingesting Hyperliquid L2 Parquet archives and WS JSONL recordings into the fabric."""

from __future__ import annotations

import io
import json
import math
from collections.abc import Iterable
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any, NamedTuple

import pyarrow.parquet as pq
import zstandard as zstd

from fabric.cas import CASStore
from fabric.catalog import FabricCatalog, canonical_uuid


class _Book(NamedTuple):
    symbol: str
    event: datetime
    known: datetime
    mid: float
    bid_px: float | None
    bid_sz: float | None
    ask_px: float | None
    ask_sz: float | None


def _number(value: Any) -> float:
    if isinstance(value, bool) or not math.isfinite(n := float(value)):
        raise ValueError("Invalid book value")
    return n


def _top(row: dict[str, Any], field: str) -> float | None:
    values = row.get(field)
    if values is None:
        return None
    if not isinstance(values, list):
        raise ValueError("Expected level array")
    return _number(values[0])


def _timestamp(value: Any) -> datetime:
    if not isinstance(value, int) or isinstance(value, bool):
        raise ValueError("Expected epoch milliseconds")
    return datetime.fromtimestamp(value / 1000.0, tz=UTC)


def _parse_book(record: bytes | dict[str, Any], default_coin: str, lag: timedelta) -> _Book:
    obj = json.loads(record) if isinstance(record, bytes) else record
    if not isinstance(obj, dict):
        raise ValueError
    if "msg" in obj:
        # Both mmrec l2Book and l2Book-fast files contain l2Book frames.
        frame = obj["msg"]
        if frame["channel"] != "l2Book":
            raise ValueError
        row = frame["data"]
        symbol = row["coin"]
        received = _timestamp(obj["recv"])
    else:
        row = obj
        symbol = row.get("coin") or default_coin
        # Only archive snapshots may use modeled arrival at exchange time.
        received = _timestamp(row["recv"] if isinstance(record, bytes) else row.get("recv", row["time"]))
    if not isinstance(symbol, str) or not symbol.strip():
        raise ValueError
    event = _timestamp(row["time"])
    known = max(received, event) + lag
    if "levels" not in row and "msg" not in obj:
        bid_px, bid_sz = _top(row, "bid_px"), _top(row, "bid_sz")
        ask_px, ask_sz = _top(row, "ask_px"), _top(row, "ask_sz")
    else:
        bids, asks = row["levels"]
        bid_px, bid_sz = _number(bids[0]["px"]), _number(bids[0]["sz"])
        ask_px, ask_sz = _number(asks[0]["px"]), _number(asks[0]["sz"])
    if row.get("mid") is not None:
        mid = _number(row["mid"])
    elif bid_px is not None and ask_px is not None:
        mid = _number(0.5 * (bid_px + ask_px))
    else:
        raise ValueError
    return _Book(symbol.upper(), event, known, mid, bid_px, bid_sz, ask_px, ask_sz)


def _emit_tick_metrics(
    catalog: FabricCatalog,
    *,
    entity_id: str,
    source_id: str,
    license_class: str,
    raw_hash: str,
    book: _Book,
) -> int:
    metrics = [
        ("mid_px", book.mid, "USD"),
        ("best_bid_px", book.bid_px, "USD"),
        ("best_ask_px", book.ask_px, "USD"),
        ("top_bid_sz", book.bid_sz, "BASE"),
        ("top_ask_sz", book.ask_sz, "BASE"),
    ]
    if book.bid_px is not None and book.ask_px is not None and book.mid > 0.0:
        spread_bps = ((book.ask_px - book.bid_px) / book.mid) * 10_000.0
        if math.isfinite(spread_bps):
            metrics.append(("spread_bps", spread_bps, "BPS"))

    written = 0
    for metric_name, val, unit in metrics:
        if val is None:
            continue
        oid = canonical_uuid(
            "obs", entity_id, source_id, metric_name, book.event.isoformat(), book.known.isoformat(), "1"
        )
        prior = catalog.conn.execute(
            "SELECT raw_hash, license_class FROM core.fact_observations WHERE obs_id = CAST(? AS UUID)", [oid]
        ).fetchone()
        if prior is not None:
            if prior != (raw_hash, license_class):
                raise ValueError("Conflicting book evidence or legacy container citation; rebuild in a fresh catalog")
            continue
        catalog.add_observation(
            obs_id=oid,
            entity_id=entity_id,
            source_id=source_id,
            metric=metric_name,
            value_num=val,
            unit=unit,
            event_time=book.event,
            known_at=book.known,
            license_class=license_class,
            raw_hash=raw_hash,
        )
        written += 1
    return written


def ingest_archive_parquet(
    parquet_path: Path | str,
    *,
    cas: CASStore,
    catalog: FabricCatalog,
    coin: str | None = None,
    known_lag_ms: int = 0,
    stride: int = 1,
    source_id: str = "hyperliquid_l2_archive",
    license_class: str = "PERSONAL_RESEARCH",
) -> dict[str, int]:
    """Ingest a Hyperliquid `snapshots/<COIN>/<YYYYMMDD>.parquet` file into CAS + DuckDB."""
    path = Path(parquet_path)
    raw_bytes = path.read_bytes()
    batches = pq.ParquetFile(io.BytesIO(raw_bytes)).iter_batches(batch_size=4096)
    return _ingest_books(
        path,
        raw_bytes,
        (row for batch in batches for row in batch.to_pylist()),
        cas=cas,
        catalog=catalog,
        default_coin=coin or path.parent.name,
        known_lag_ms=known_lag_ms,
        stride=stride,
        source_id=source_id,
        license_class=license_class,
    )


def ingest_ws_jsonl(
    jsonl_path: Path | str,
    *,
    cas: CASStore,
    catalog: FabricCatalog,
    default_coin: str | None = None,
    known_lag_ms: int = 0,
    stride: int = 1,
    source_id: str = "hyperliquid_ws_l2",
    license_class: str = "PERSONAL_RESEARCH",
) -> dict[str, int]:
    """Ingest Hyperliquid WebSocket `.jsonl` / `.jsonl.zst` tick messages into CAS + DuckDB."""
    path = Path(jsonl_path)
    raw = payload_bytes = path.read_bytes()
    if path.suffix == ".zst":
        with zstd.ZstdDecompressor().stream_reader(io.BytesIO(raw)) as reader:
            payload_bytes = reader.read()
    return _ingest_books(
        path,
        payload_bytes,
        io.BytesIO(payload_bytes),
        original=raw,
        cas=cas,
        catalog=catalog,
        default_coin=default_coin or path.parent.name,
        known_lag_ms=known_lag_ms,
        stride=stride,
        source_id=source_id,
        license_class=license_class,
    )


def _ingest_books(
    path: Path,
    payload: bytes,
    records: Iterable[bytes | dict[str, Any]],
    *,
    original: bytes | None = None,
    cas: CASStore,
    catalog: FabricCatalog,
    default_coin: str,
    known_lag_ms: int,
    stride: int,
    source_id: str,
    license_class: str,
) -> dict[str, int]:
    if stride < 1 or known_lag_ms < 0:
        raise ValueError("Expected stride >= 1 and known_lag_ms >= 0")
    lag = timedelta(milliseconds=known_lag_ms)
    sampled = []
    valid = skipped = 0
    latest = datetime.min.replace(tzinfo=UTC)
    for number, record in enumerate(records, 1):
        try:
            book = _parse_book(record, default_coin, lag)
        except (KeyError, IndexError, TypeError, ValueError, OverflowError, OSError):
            skipped += 1
            continue
        latest = max(latest, book.known)
        if valid % stride == 0:
            # JSONL retains exact record bytes. Parquet has no standalone row bytes:
            # project only the typed fields used here, never file or batch metadata.
            evidence = (
                record
                if isinstance(record, bytes)
                else json.dumps(
                    {"book": book._asdict(), "recv": record.get("recv"), "lag_ms": known_lag_ms},
                    sort_keys=True,
                    default=datetime.isoformat,
                    allow_nan=False,
                ).encode()
            )
            sampled.append((number, book, evidence))
        valid += 1
    if not sampled:
        raise ValueError(f"No usable L2 books in {path} (skipped={skipped})")
    cas_rec = cas.put(payload)
    catalog.record_artifact(cas_rec, source_id=source_id, license_class=license_class, ingested_at=latest)
    file_rec = cas_rec
    if original is not None and original is not payload:
        file_rec = cas.put(original)
        catalog.record_artifact(file_rec, source_id=source_id, license_class=license_class, ingested_at=latest)
    entity_cache: dict[str, str] = {}
    earliest: dict[str, datetime] = {}
    for _, book, _ in sampled:
        earliest[book.symbol] = min(earliest.get(book.symbol, book.known), book.known)
    obs_count = 0
    receipts = cas.put_many(evidence for _, _, evidence in sampled)
    for (number, book, _), rec in zip(sampled, receipts, strict=True):
        catalog.record_artifact(rec, source_id=source_id, license_class=license_class, ingested_at=book.known)
        catalog.conn.execute(
            "INSERT OR IGNORE INTO core.book_lineage VALUES (?, ?, ?, ?, ?, ?)",
            [source_id, license_class, file_rec.sha256, cas_rec.sha256, number, rec.sha256],
        )
        symbol = book.symbol
        entity_id = entity_cache.get(symbol)
        if entity_id is None:
            entity_id = catalog.upsert_entity(
                entity_type="CRYPTO_ASSET",
                canonical_name=symbol,
                external_ids={"symbol": symbol, "venue": "hyperliquid"},
                updated_at=earliest[symbol],
                source_id=source_id,
                license_class=license_class,
            )
            entity_cache[symbol] = entity_id

        obs_count += _emit_tick_metrics(
            catalog,
            entity_id=entity_id,
            source_id=source_id,
            license_class=license_class,
            raw_hash=rec.sha256,
            book=book,
        )
    return {"rows": len(sampled), "observations": obs_count, "skipped": skipped}


def ingest_hyperliquid_path(
    input_path: Path | str,
    *,
    cas: CASStore,
    catalog: FabricCatalog,
    coin: str | None = None,
    known_lag_ms: int = 0,
    stride: int = 1,
) -> dict[str, int]:
    """Ingest a Hyperliquid Parquet/JSONL file or walk a directory tree of recordings."""
    root = Path(input_path)
    files = [root] if root.is_file() else sorted(p for p in root.rglob("*") if p.is_file())
    total = {"files": 0, "rows": 0, "observations": 0, "skipped": 0}
    for file_path in files:
        if file_path.suffix == ".parquet":
            res = ingest_archive_parquet(
                file_path, cas=cas, catalog=catalog, coin=coin, known_lag_ms=known_lag_ms, stride=stride
            )
        elif file_path.suffix == ".jsonl" or file_path.name.endswith(".jsonl.zst"):
            if file_path.parent.parent.name in {"trades", "events", "allDexsAssetCtxs", "listings"}:
                continue
            res = ingest_ws_jsonl(
                file_path, cas=cas, catalog=catalog, default_coin=coin, known_lag_ms=known_lag_ms, stride=stride
            )
        else:
            continue
        total["files"] += 1
        total["rows"] += res["rows"]
        total["observations"] += res["observations"]
        total["skipped"] += res["skipped"]
    if not total["files"]:
        raise ValueError(f"No L2 input files in {root}")
    return total
