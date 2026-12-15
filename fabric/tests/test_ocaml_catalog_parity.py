"""Differential tests: the OCaml catalog (`mmcatalog replay`) against `fabric.catalog`.

Python is kept here only to drive the existing Python interface (ADR-0002
exception). Every scenario is synthetic. Each operation runs through both
implementations and the JSON results must match exactly, including derived
identifiers, error kinds, and the catalog's own validation messages. Files
written by one implementation must read the same in the other.
"""

from __future__ import annotations

import json
import random
import shutil
import subprocess
from dataclasses import asdict
from datetime import datetime
from pathlib import Path
from types import SimpleNamespace
from typing import Any

import duckdb
import pytest

from fabric.catalog import _MACROS_SQL, _SCHEMA_SQL, FabricCatalog, canonical_uuid, ensure_utc
from fabric.search import PitSearchIndex
from fabric.views import EntityBlinder, PodView

MMCATALOG = "mmcatalog"

# Messages formatted by fabric.catalog itself; others (fromisoformat, pydantic, DuckDB) only match by kind.
_OWN_MESSAGES = (
    "causal violation",
    "future known_at",
    "quality_score must",
    "confidence must",
    "value_num must",
    "prob_or_value must",
    "valid_to ",
    "invalid revision_state",
    "invalid polarity",
    "choose a positive",
    "max_lag_ms",
    "doc_ids must",
    "t_prev and t_curr",
    "provide either",
    "document not visible",
    "no visible document",
    "search query cannot be empty",
)


def _jsonable(value: Any) -> Any:
    if isinstance(value, datetime):
        return value.isoformat()
    if isinstance(value, dict):
        return {k: _jsonable(v) for k, v in value.items()}
    if isinstance(value, list | tuple):
        return [_jsonable(v) for v in value]
    return value


def _py_call(cat: FabricCatalog, op: str, args: dict[str, Any]) -> Any:
    kwargs = dict(args)
    if "pod_view" in kwargs and kwargs["pod_view"] is not None:
        kwargs["pod_view"] = PodView(**kwargs["pod_view"])
    if "max_known_at" in kwargs and kwargs["max_known_at"] is not None:
        kwargs["max_known_at"] = ensure_utc(kwargs["max_known_at"])
    if op == "record_artifact":
        record = SimpleNamespace(**kwargs.pop("record"))
        return cat.record_artifact(record, **kwargs)  # ty: ignore[invalid-argument-type]
    if op == "pit_entities":
        return cat.pit_entities(ensure_utc(kwargs["as_of"]), kwargs["pod_view"])
    if op in {"pit_latest", "pit_edges", "pit_expectations"}:
        return getattr(cat, op)(kwargs.pop("as_of"), **kwargs)
    if op == "search":
        hits = PitSearchIndex().search(kwargs.pop("query"), catalog=cat, **kwargs)
        return [asdict(hit) for hit in hits]
    if op == "redact_text":
        blinder = EntityBlinder(kwargs.pop("salt"))
        aliases = dict(kwargs.pop("entity_aliases", []))
        return blinder.redact_text(kwargs.pop("text"), aliases, **kwargs)
    return getattr(cat, op)(**kwargs)


def _py_run(cat: FabricCatalog, line: dict[str, Any]) -> dict[str, Any]:
    try:
        return {"ok": _jsonable(_py_call(cat, line["op"], line.get("args", {})))}
    except KeyError as exc:
        return {"error": "KeyError", "message": str(exc.args[0])}
    except ValueError as exc:
        return {"error": "ValueError", "message": str(exc)}
    except duckdb.Error as exc:
        return {"error": "DuckDBError", "message": str(exc)}


def _ocaml_run(ops: list[dict[str, Any]], db: str = ":memory:") -> list[dict[str, Any]]:
    payload = "".join(json.dumps(op) + "\n" for op in ops)
    proc = subprocess.run([MMCATALOG, "replay", "--db", db], input=payload, capture_output=True, text=True, check=True)
    return [json.loads(line) for line in proc.stdout.splitlines()]


def _assert_same(ops: list[dict[str, Any]], ours: list[dict[str, Any]], theirs: list[dict[str, Any]]) -> None:
    assert len(ours) == len(theirs) == len(ops)
    for op, o, p in zip(ops, ours, theirs, strict=True):
        if "error" in p:
            assert o.get("error") == p["error"], (op, o, p)
            if p["message"].startswith(_OWN_MESSAGES):
                assert o["message"] == p["message"], (op, o, p)
        else:
            assert o == p, (op, o, p)


# --- synthetic scenario generator -------------------------------------------------------------

_WORDS = [
    "supply",
    "demand",
    "capacity",
    "CoWoS",
    "TSMC",
    "guidance",
    "revenue",
    "Ölpreis",
    "naïve",
    "risk",
    "phase",
    "trial",
    "enrollment",
    "AlphaBio",
    "yield",
    "U.S.",
    "Q3",
    "2026-04-12",
    "outlook",
    "strong",
    "softened",
    "19",
    "COVID-19.",
    "19.5%",
    "page 199",
]
_SOURCES = ["fred", "sec_edgar", "market", "clinicaltrials_v2"]
_LICENSES = ["PUBLIC_DOMAIN", "PERSONAL_RESEARCH", "RESTRICTED_INTERNAL"]


def _iso(rng: random.Random, day: int, hour: int = 0) -> str:
    minute = rng.choice([0, 0, 15, 30])
    stamp = f"2026-01-01T{hour % 24:02d}:{minute:02d}:00"
    base = datetime.fromisoformat(stamp).replace(day=1 + day % 28, month=1 + (day // 28) % 12)
    text = base.strftime("%Y-%m-%dT%H:%M:%S")
    style = rng.random()
    if style < 0.6:
        return text + "Z"
    if style < 0.75:
        return text + f".{rng.randrange(1, 999_999):06d}+00:00"
    if style < 0.9:
        return text + "+05:30"
    return text


def _pod(rng: random.Random) -> dict[str, Any] | None:
    if rng.random() < 0.4:
        return None
    return {
        "pod_id": f"pod{rng.randrange(5)}",
        "allowed_sources": rng.choice([None, rng.sample(_SOURCES, rng.randrange(0, 3))]),
        "allowed_licenses": rng.choice([None, None, rng.sample(_LICENSES, rng.randrange(0, 3))]),
        "min_quality": rng.choice([0.0, 0.0, 0.5, 0.9]),
        "min_confidence": rng.choice([0.0, 0.0, 0.8]),
    }


def _text(rng: random.Random, n: int) -> str:
    lines = []
    for _ in range(rng.randrange(1, 4)):
        lines.append(" ".join(rng.choice(_WORDS) for _ in range(rng.randrange(1, n))))
    return "\n".join(lines)


def _scenario(seed: int) -> list[dict[str, Any]]:
    rng = random.Random(seed)
    ops: list[dict[str, Any]] = []
    hashes = [f"{seed:04x}{i:060x}" for i in range(4)]
    for h in hashes[:3]:
        ops.append(
            {
                "op": "record_artifact",
                "args": {
                    "record": {"sha256": h, "uri": f"cas://{h}", "byte_size": 10, "compressed_size": 7},
                    "source_id": rng.choice(_SOURCES),
                    "license_class": rng.choice(_LICENSES),
                    "ingested_at": _iso(rng, rng.randrange(0, 3)),
                },
            }
        )
    names = ["ACME", 'Ünicorn "Labs"', "USA", "BTC"]
    entity_ids = []
    for name in names:
        eid_args: dict[str, Any] = {
            "entity_type": rng.choice(["COMPANY", "COUNTRY"]),
            "canonical_name": name,
            "aliases": rng.sample(["Acme Corp", "ACME", "", "Ac\\me", "日本"], rng.randrange(0, 4)),
            "external_ids": dict(rng.sample([("ticker", "ACM"), ("iso", "US"), ("cik", "0001")], rng.randrange(0, 3))),
            "updated_at": _iso(rng, rng.randrange(0, 10)),
            "source_id": rng.choice([None, *_SOURCES]),
            "license_class": rng.choice([None, *_LICENSES]),
        }
        ops.append({"op": "upsert_entity", "args": eid_args})
        entity_ids.append(canonical_uuid("entity", eid_args["entity_type"], name))
    doc_ids: list[str] = []
    for _ in range(rng.randrange(10, 30)):
        kind = rng.random()
        day = rng.randrange(0, 60)
        eid = rng.choice(entity_ids)
        common = {
            "source_id": rng.choice(_SOURCES),
            "raw_hash": rng.choice(hashes),
            "license_class": rng.choice(_LICENSES),
            "revision_id": rng.randrange(1, 4),
            "revision_state": rng.choice(["ORIGINAL", "ORIGINAL", "RESTATED", "RETRACTED"]),
        }
        if rng.random() < 0.05:
            common["revision_state"] = "BOGUS"
        if kind < 0.45:
            args: dict[str, Any] = {
                **common,
                "entity_id": eid,
                "metric": rng.choice(["px", "payems"]),
                "event_time": _iso(rng, day),
                "known_at": _iso(rng, day + rng.choice([-2, 0, 1, 5]), rng.randrange(24)),
                "value_num": rng.choice([None, 1.5, 100.0, rng.uniform(-5, 5)]),
                "polarity": rng.choice(["OBS", "OBS", "FCST", "SCHED"]),
                "quality_score": rng.choice([1.0, 0.95, 0.4, 1.5]),
            }
            ops.append({"op": "add_observation", "args": args})
        elif kind < 0.7:
            args: dict[str, Any] = {
                **common,
                "entity_id": rng.choice([None, eid]),
                "doc_type": rng.choice(["10K", "8k"]),
                "title": _text(rng, 4).replace("\n", " "),
                "body_text": _text(rng, 12),
                "sections": dict(rng.sample([("risk", "up"), ("mdna", "flat"), ("risk", "down")], 2)),
                "event_time": _iso(rng, day),
                "known_at": _iso(rng, day + rng.choice([0, 1, 3])),
                "quality_score": rng.choice([1.0, 0.6]),
            }
            ops.append({"op": "add_document", "args": args})
            doc_ids.append(
                canonical_uuid(
                    "doc",
                    args["source_id"],
                    args["entity_id"] or "*",
                    args["doc_type"],
                    ensure_utc(args["event_time"]).isoformat(),
                    ensure_utc(args["known_at"]).isoformat(),
                    args["raw_hash"],
                    str(args["revision_id"]),
                )
            )
        elif kind < 0.85:
            valid_from = _iso(rng, day)
            args: dict[str, Any] = {
                **common,
                "src_entity_id": eid,
                "dst_entity_id": rng.choice(entity_ids),
                "rel_type": rng.choice(["SUPPLIER", "PEER"]),
                "valid_from": valid_from,
                "valid_to": rng.choice([None, _iso(rng, day + rng.choice([-1, 10]))]),
                "known_at": _iso(rng, day + 1),
                "confidence": rng.choice([1.0, 0.85, 0.5, -0.1]),
            }
            ops.append({"op": "add_edge", "args": args})
        else:
            args: dict[str, Any] = {
                **common,
                "entity_id": eid,
                "target_event": rng.choice(["approval", "beat"]),
                "horizon_end": _iso(rng, day + 30),
                "prob_or_value": rng.choice([0.2, 0.7, 3.5]),
                "known_at": _iso(rng, day),
                "polarity": rng.choice(["FCST", "SCHED"]),
                "max_known_at": rng.choice([None, _iso(rng, 30)]),
            }
            ops.append({"op": "add_expectation", "args": args})
    for _ in range(rng.randrange(15, 30)):
        as_of = _iso(rng, rng.randrange(0, 70))
        pod = _pod(rng)
        q = rng.random()
        eid = rng.choice(entity_ids)
        if q < 0.2:
            args = {"as_of": as_of, "pod_view": pod, "entity_id": rng.choice([None, eid])}
            choice = rng.random()
            if choice < 0.2:
                args["include_fcst"] = True
            elif choice < 0.3:
                args["polarity"] = None
            elif choice < 0.4:
                args["bar_span_ms"] = rng.choice([3_600_000, 86_400_000, 0])
            elif choice < 0.5:
                args["max_lag_ms"] = rng.choice([0, 3_600_000, -1])
            ops.append({"op": "pit_latest", "args": args})
        elif q < 0.3:
            ops.append(
                {"op": "pit_edges", "args": {"as_of": as_of, "pod_view": pod, "valid_at": rng.choice([None, as_of])}}
            )
        elif q < 0.37:
            ops.append({"op": "pit_expectations", "args": {"as_of": as_of, "pod_view": pod}})
        elif q < 0.45:
            ops.append(
                {
                    "op": "revision_diff_observations",
                    "args": {"entity_id": eid, "metric": "px", "as_of": rng.choice([None, as_of]), "pod_view": pod},
                }
            )
        elif q < 0.52:
            ops.append({"op": "pit_entities", "args": {"as_of": as_of, "pod_view": pod or {"pod_id": "all"}}})
        elif q < 0.56:
            ops.append({"op": "resolve_entity_aliases", "args": {"entity_ids": rng.choice([None, [], [eid]])}})
        elif q < 0.64:
            if doc_ids and rng.random() < 0.6:
                pair = [rng.choice(doc_ids), rng.choice(doc_ids)]
                ops.append(
                    {"op": "diff_document_versions", "args": {"doc_ids": pair, "as_of": rng.choice([None, as_of])}}
                )
            else:
                ops.append(
                    {
                        "op": "diff_document_versions",
                        "args": {
                            "source_id": rng.choice(_SOURCES),
                            "t_prev": _iso(rng, rng.randrange(0, 30)),
                            "t_curr": _iso(rng, rng.randrange(30, 70)),
                            "pod_view": pod,
                        },
                    }
                )
        elif q < 0.72:
            ops.append(
                {
                    "op": "bitemporal_asof_join",
                    "args": {
                        "left_entity_id": eid,
                        "left_source_id": rng.choice(_SOURCES),
                        "left_metric": "px",
                        "right_entity_id": rng.choice(entity_ids),
                        "right_source_id": rng.choice(_SOURCES),
                        "right_metric": rng.choice(["px", "payems"]),
                        "as_of": as_of,
                        "tolerance_seconds": rng.choice([None, 3600.0, 86400.0 * 3]),
                        "pod_view": pod,
                    },
                }
            )
        elif q < 0.8:
            ops.append({"op": "audit_invariants", "args": {"now": as_of}})
        elif q < 0.92:
            query = rng.choice([" ".join(rng.sample(_WORDS, rng.randrange(1, 4))), "   ", '"supply demand"'])
            ops.append(
                {
                    "op": "search",
                    "args": {
                        "query": query,
                        "as_of": as_of,
                        "top_k": rng.choice([10, 3, 0]),
                        "pod_view": pod,
                        "doc_types": rng.choice([None, ["10K"]]),
                    },
                }
            )
        else:
            ops.append(
                {
                    "op": "redact_text",
                    "args": {
                        "salt": f"salt{seed}",
                        "text": _text(rng, 10) + " On 2026-04-12T08:00:00Z, ACME (acme) 1999.",
                        "entity_aliases": [["ACME", "ENT_x"], ["Ölpreis", "ENT_y"], ["U.S.", "ENT_z"]],
                        "extra_terms": rng.sample(_WORDS, 2),
                        "mask_dates": rng.random() < 0.8,
                    },
                }
            )
    return ops


# --- tests -------------------------------------------------------------------------------------


def test_schema_and_macros_match_python() -> None:
    sql = json.loads(subprocess.check_output([MMCATALOG, "sql"]))
    assert sql == {"schema": _SCHEMA_SQL, "macros": _MACROS_SQL}


@pytest.mark.parametrize("seed", range(40))
def test_random_scenarios_match(seed: int) -> None:
    ops = _scenario(seed)
    with FabricCatalog() as cat:
        theirs = [_py_run(cat, op) for op in ops]
    ours = _ocaml_run(ops)
    _assert_same(ops, ours, theirs)


def test_scenarios_exercise_every_operation() -> None:
    # Guards against vacuous agreement: every op must return nonempty results
    # somewhere, and both kinds of rejection must occur.
    nonempty: set[str] = set()
    errors: set[str] = set()
    for seed in range(40):
        ops = _scenario(seed)
        with FabricCatalog() as cat:
            for op in ops:
                result = _py_run(cat, op)
                if "error" in result:
                    errors.add(result["error"])
                elif result["ok"] not in (None, [], {}, ""):
                    nonempty.add(op["op"])
    assert nonempty >= {
        "upsert_entity",
        "add_observation",
        "add_document",
        "add_edge",
        "add_expectation",
        "pit_latest",
        "pit_edges",
        "pit_expectations",
        "revision_diff_observations",
        "pit_entities",
        "resolve_entity_aliases",
        "diff_document_versions",
        "bitemporal_asof_join",
        "audit_invariants",
        "search",
        "redact_text",
    }
    assert errors >= {"ValueError", "KeyError"}


@pytest.mark.parametrize("seed", [101, 102, 103])
def test_files_written_by_either_side_read_the_same(tmp_path: Path, seed: int) -> None:
    ops = _scenario(seed)
    writes = [op for op in ops if op["op"].startswith(("record_", "upsert_", "add_"))]
    reads = [op for op in ops if op not in writes]

    py_db = tmp_path / "py" / "catalog.duckdb"
    with FabricCatalog(py_db) as cat:
        for op in writes:
            _py_run(cat, op)
    ml_db = tmp_path / "ml" / "catalog.duckdb"
    _ocaml_run(writes, str(ml_db))

    for written in (py_db, ml_db):
        copy = tmp_path / f"copy-{written.parent.name}.duckdb"
        shutil.copy(written, copy)
        with FabricCatalog(written) as cat:
            theirs = [_py_run(cat, op) for op in reads]
        _assert_same(reads, _ocaml_run(reads, str(copy)), theirs)

    # Both implementations stored identical rows.
    def dump(path: Path) -> dict[str, list[str]]:
        con = duckdb.connect(str(path), read_only=True)
        tables = [
            r[0] for r in con.execute("SELECT table_name FROM duckdb_tables() WHERE schema_name = 'core'").fetchall()
        ]
        out = {t: sorted(map(repr, con.execute(f"SELECT * FROM core.{t}").fetchall())) for t in sorted(tables)}
        con.close()
        return out

    assert dump(py_db) == dump(ml_db)
