"""Python binding for the OCaml forecast ledger (`forecast-ledger`, wiki/systems/ledger.md)."""

from __future__ import annotations

import json
import sqlite3
import subprocess
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

# The OCaml writer reports these kinds; callers keep catching Python's exceptions.
_ERRORS: dict[str, type[Exception]] = {
    "value": ValueError,
    "integrity": sqlite3.IntegrityError,
    "sqlite": sqlite3.DatabaseError,
    "io": OSError,
}


def _to_utc_iso(ts: datetime | str) -> str:
    """Normalize every input Python accepts into the native writer's timestamp subset."""
    parsed = datetime.fromisoformat(ts.replace("Z", "+00:00")) if isinstance(ts, str) else ts
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=UTC)
    return parsed.astimezone(UTC).isoformat()


def _probability(value: float | None) -> float | None:
    # `bool` is an int; the old writer hashed float(value) for both.
    return None if value is None else float(value)


def _call(request: dict[str, Any]) -> Any:
    proc = subprocess.run(
        ["forecast-ledger"],
        input=json.dumps(request).encode(),
        capture_output=True,
        check=False,
    )
    if proc.returncode not in (0, 2):
        raise RuntimeError(f"forecast-ledger failed: {proc.stderr.decode(errors='replace').strip()}")
    reply = json.loads(proc.stdout)
    if "error" in reply:
        raise _ERRORS[reply["error"]["kind"]](reply["error"]["message"])
    return reply["ok"]


@dataclass(frozen=True)
class ForecastEntry:
    """A single immutable forecast registered in the hash-chained ledger."""

    seq: int
    forecast_id: str
    pod_id: str
    submitted_at: str
    entity_id: str
    target_event: str
    horizon_end: str
    prob_estimate: float
    crowd_baseline: float | None
    rationale_citations: list[dict[str, Any]]
    prev_hash: str
    entry_hash: str


class ForecastLedger:
    """Append-only SQLite ledger with UPDATE/DELETE triggers and SHA-256 hash chaining."""

    GENESIS_HASH = "0" * 64

    def __init__(self, db_path: Path | str, *, clock: Callable[[], datetime] | None = None) -> None:
        """Injecting a clock selects a simulation-only database, never a live ledger."""
        self.db_path = Path(db_path)
        self._clock = clock
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        # The cutoff is fixed here; every later call fails if ledger_origin changes.
        self._legacy_seq = int(self._request("open")["legacy_seq"])

    def _request(self, op: str, **fields: Any) -> Any:
        base = {"op": op, "path": str(self.db_path), "simulation": self._clock is not None}
        if op != "open":
            base["legacy_seq"] = self._legacy_seq
        return _call(base | fields)

    def _clock_reading(self) -> str | None:
        """Simulation writes pass one reading; live writes read the clock under the write lock."""
        if self._clock is None:
            return None
        now = self._clock()
        if now.utcoffset() is None:
            raise ValueError("ledger clock must be timezone-aware")
        return now.astimezone(UTC).isoformat()

    def submit_forecast(
        self,
        *,
        pod_id: str,
        entity_id: str,
        target_event: str,
        horizon_end: datetime | str,
        prob_estimate: float,
        rationale_citations: Sequence[dict[str, Any]],
        crowd_baseline: float | None = None,
        forecast_id: str | None = None,
    ) -> ForecastEntry:
        """Append a new forecast chained onto the previous entry hash."""
        citations_list = [dict(c) for c in rationale_citations]
        row = self._request(
            "submit",
            clock=self._clock_reading(),
            forecast_id=forecast_id,
            pod_id=pod_id,
            entity_id=entity_id,
            target_event=target_event,
            horizon_end=_to_utc_iso(horizon_end),
            prob_estimate=_probability(prob_estimate),
            crowd_baseline=_probability(crowd_baseline),
            rationale_citations=citations_list,
        )
        return ForecastEntry(**(row | {"rationale_citations": citations_list}))

    def resolve_forecast(
        self,
        forecast_id: str,
        outcome: int,
        evidence_hash: str,
    ) -> None:
        """Record an immutable binary outcome {0, 1} for an existing forecast."""
        # The old writer accepted True and 1.0 here; the native one takes integers.
        if outcome not in (0, 1):
            raise ValueError(f"outcome must be 0 or 1, got {outcome!r}")
        self._request(
            "resolve",
            clock=self._clock_reading(),
            forecast_id=forecast_id,
            outcome=int(outcome),
            evidence_hash=evidence_hash,
        )

    def verify_chain(self) -> bool:
        """Recompute every SHA-256 link in `forecasts` from genesis."""
        return bool(self._request("verify"))

    def count_forecasts(self, pod_id: str | None = None) -> int:
        return int(self._request("count", pod_id=pod_id))

    def score_summary(self, pod_id: str | None = None) -> dict[str, float | int]:
        """Score trusted settlements only. Counts retain unverified legacy forecasts."""
        return dict(self._request("score", pod_id=pod_id))
