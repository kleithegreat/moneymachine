"""Adapter ingesting `ingest.datalayer` / `ingest.live` JSONL + gzip blobs into the data fabric."""

from __future__ import annotations

import hashlib
import json
import math
import re
import subprocess
import zlib
from collections.abc import Sequence
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from fabric.cas import CASStore
from fabric.catalog import FabricCatalog, canonical_uuid, ensure_utc
from fabric.search import PitSearchIndex
from ingest import datalayer, live, terms


def _parse_timestamp(raw: Any) -> datetime:
    if isinstance(raw, (int, float)) and not isinstance(raw, bool):
        secs = float(raw) / 1000.0 if abs(float(raw)) > 1e11 else float(raw)
        return datetime.fromtimestamp(secs, tz=UTC)
    if isinstance(raw, str):
        timestamp: datetime = ensure_utc(raw)
        return timestamp
    raise ValueError(f"unsupported timestamp value: {raw!r}")


def _extract_numeric_metrics(payload: Any, *, prefix: str = "", max_metrics: int = 32) -> list[tuple[str, float]]:
    found: list[tuple[str, float]] = []

    def _walk(node: Any, path: str) -> None:
        if len(found) >= max_metrics:
            return
        if isinstance(node, bool):
            return
        if isinstance(node, (int, float)):
            val = float(node)
            if math.isfinite(val):
                found.append((path or "value", val))
            return
        if isinstance(node, dict):
            for key in sorted(node):
                sub = f"{path}.{key}" if path else str(key)
                _walk(node[key], sub)
        elif isinstance(node, list) and len(node) <= 8:
            for idx, item in enumerate(node):
                _walk(item, f"{path}[{idx}]")

    _walk(payload, prefix)
    return found


def _exists_pk(catalog: FabricCatalog, table: str, pk_col: str, pk_val: str) -> bool:
    row = catalog.conn.execute(f"SELECT 1 FROM {table} WHERE {pk_col} = CAST(? AS UUID)", [pk_val]).fetchone()
    return row is not None


def _extract_body_bytes(live_dir: Path, digest: str) -> bytes | None:
    try:
        return bytes(datalayer.body(live_dir, digest))
    except (FileNotFoundError, OSError, zlib.error, EOFError):
        return None


def ingest_datalayer(
    live_dir: Path | str,
    *,
    cas: CASStore,
    catalog: FabricCatalog,
    prefix: str = "datalayer",
    feeds: Sequence[str] | None = None,
    limit: int | None = None,
    search_index: PitSearchIndex | None = None,
) -> dict[str, int]:
    """Bridge historical `datalayer` live JSONL logs and gzipped bodies into CAS and DuckDB."""
    root = Path(live_dir)
    feed_filter = set(feeds) if feeds is not None else None
    stats = {"records": 0, "skipped": 0, "observations": 0, "documents": 0}
    entity_cache: dict[str, str] = {}
    configured = {f["name"]: f for f in datalayer.feeds()["feeds"]}

    for item in live.read(root, prefix):
        if limit is not None and stats["records"] >= limit:
            break
        if not isinstance(item, dict) or not isinstance(item.get("feed"), str) or not item["feed"]:
            stats["skipped"] += 1
            continue
        feed = item["feed"]
        if feed_filter is not None and feed not in feed_filter:
            continue
        digest = str(item.get("sha256") or "")
        url = str(item.get("url") or "")
        status_code = item.get("status")
        # Failed polls (including error bodies and partial responses) stay in
        # the recorder log, never in the pod's evidence or document search.
        if status_code != 200 or not re.fullmatch("[0-9a-f]{64}", digest):
            stats["skipped"] += 1
            continue

        body_bytes = _extract_body_bytes(root, digest)
        if body_bytes is None:
            stats["skipped"] += 1
            continue

        actual_hash = hashlib.sha256(body_bytes).hexdigest()
        if actual_hash != digest or item.get("bytes", len(body_bytes)) != len(body_bytes):
            stats["skipped"] += 1
            continue

        try:
            recv_ts = _parse_timestamp(item["recv"])
            event_ts = _parse_timestamp(item.get("sent", item["recv"]))
        except (KeyError, ValueError, OSError, OverflowError):
            stats["skipped"] += 1
            continue
        if recv_ts < event_ts:
            stats["skipped"] += 1
            continue
        known_ts = recv_ts
        spec = configured.get(feed.removesuffix("/index"))
        license_tag = terms.license_class(spec["source"] if spec else feed)
        source_id = f"datalayer.{feed}"

        points: list[dict[str, Any]] = []
        text_body = body_bytes.decode("utf-8", errors="replace")
        if feed in {"boc-fx", "bcb-selic"}:
            if (
                not spec
                or url != spec["url"]
                or not all(type(item.get(k)) is int and item[k] > 10**11 for k in ("sent", "recv"))
            ):
                stats["skipped"] += 1
                continue
            decoded = subprocess.run(
                ["mmfabric", "daily", feed, known_ts.date().isoformat()], input=body_bytes, capture_output=True
            )
            if decoded.returncode == 2:
                stats["skipped"] += 1
                continue
            decoded.check_returncode()
            points = json.loads(decoded.stdout)
        else:
            try:
                parsed_json = json.loads(text_body)
            except json.JSONDecodeError:
                parsed_json = None
            points = [
                {"metric": name, "value_num": value, "event_time": event_ts}
                for name, value in _extract_numeric_metrics(parsed_json)
            ]

        cas_rec = cas.put(body_bytes)
        catalog.record_artifact(cas_rec, source_id=source_id, license_class=license_tag, ingested_at=known_ts)

        entity_id = entity_cache.get(feed)
        if entity_id is None:
            entity_id = catalog.upsert_entity(
                entity_type="DATA_FEED",
                canonical_name=feed,
                external_ids={"url": url} if url else None,
                updated_at=known_ts,
            )
            entity_cache[feed] = entity_id

        points.insert(0, {"metric": "http_status", "value_num": 200.0, "unit": "CODE", "event_time": event_ts})
        for point in points:
            observed = ensure_utc(point["event_time"])
            oid = canonical_uuid(
                "obs", entity_id, source_id, point["metric"], observed.isoformat(), known_ts.isoformat(), "1"
            )
            prior = catalog.conn.execute(
                "SELECT raw_hash FROM core.fact_observations WHERE obs_id = CAST(? AS UUID)", [oid]
            ).fetchone()
            if prior is not None:
                if prior[0] != digest:
                    raise ValueError(f"Conflicting poll evidence for {feed} at {known_ts}")
                continue
            catalog.add_observation(
                obs_id=oid,
                entity_id=entity_id,
                source_id=source_id,
                metric=point["metric"],
                value_num=point["value_num"],
                unit=point.get("unit"),
                event_time=observed,
                known_at=known_ts,
                license_class=license_tag,
                raw_hash=cas_rec.sha256,
            )
            stats["observations"] += 1

        doc_id = canonical_uuid(
            "doc",
            source_id,
            entity_id,
            "datalayer_payload",
            event_ts.isoformat(),
            known_ts.isoformat(),
            cas_rec.sha256,
            "1",
        )
        if not _exists_pk(catalog, "core.fact_documents", "doc_id", doc_id):
            body_excerpt = text_body[:20_000]
            catalog.add_document(
                doc_id=doc_id,
                entity_id=entity_id,
                source_id=source_id,
                doc_type="datalayer_payload",
                title=f"{feed} snapshot @ {event_ts.isoformat()}",
                body_text=body_excerpt,
                sections={"url": url} if url else None,
                event_time=event_ts,
                known_at=known_ts,
                license_class=license_tag,
                raw_hash=cas_rec.sha256,
            )
            if search_index is not None:
                search_index.index_document(
                    doc_id=doc_id,
                    title=f"{feed} snapshot @ {event_ts.isoformat()}",
                    body=body_excerpt,
                    source_id=source_id,
                    doc_type="datalayer_payload",
                    known_at=known_ts,
                    raw_hash=cas_rec.sha256,
                    entity_id=entity_id,
                    license_class=license_tag,
                )
            stats["documents"] += 1

        stats["records"] += 1

    if not stats["records"]:
        raise ValueError(f"No usable polls in {root}/{prefix}-*.jsonl (feeds={feeds}, skipped={stats['skipped']})")
    return stats
