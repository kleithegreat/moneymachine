"""Post hoc Study 1 diagnostics. Only the judged prefix of the paired arms counts."""

from __future__ import annotations

import json
from collections import Counter
from itertools import islice
from pathlib import Path
from statistics import median
from typing import Any


def summarize(root: Path) -> dict[str, Any]:
    manifest = json.loads((root / "manifest.json").read_text())
    results = [json.loads(line) for line in (root / "results.jsonl").read_text().splitlines()]
    with (root / "searcher.jsonl").open() as lines:
        search = [json.loads(line) for line in islice(lines, len(results))]
    ids = [r["id"] for r in results]
    if not ids or len(set(ids)) != len(ids) or ids != manifest["markets"][: len(ids)]:
        raise ValueError("judged rows must form the manifest prefix")
    counts: Counter[str] = Counter()
    earned: Counter[str] = Counter()
    spent: list[int] = []
    displaced: list[str] = []
    retained = 0
    fixed_budget = [0] * 100
    for result, trial in zip(results, search, strict=True):
        history = trial["earlier"]
        changes = [step["evaluation"] for step in history] + [101]
        if (
            trial["id"] != result["id"]
            or trial["earns"] != result["searcher_earns"]
            or trial["evaluations"] != 100
            or changes[0] != 1
            or changes != sorted(set(changes))
            or history[-1]["pick"] != trial["pick"]
            or history[-1]["earns"] != trial["earns"]
        ):
            raise ValueError(f"unpaired or inconsistent G100 trajectory: {result['id']}")
        # An incumbent remains the pick until the next change. Apply the same
        # budget to every market, unlike the per-market hindsight oracle below.
        for step, stop in zip(history, changes[1:], strict=True):
            if step["earns"]:
                for budget in range(step["evaluation"], stop):
                    fixed_budget[budget - 1] += 1
        if trial["earns"]:
            retained += 1
        elif any(step["earns"] for step in history):
            displaced.append(result["id"])
        if result["ended"] == "finished":
            spent.append(result["evaluations"])
            reads = set(result["reads"])
            group = "funding_only" if reads == {"funding"} else "mixed" if "funding" in reads else "no_funding"
            counts[group] += 1
            earned[group] += int(result["agent_earns"])
    return {
        "judged": len(results),
        "completed": len(spent),
        "median_evaluations": median(spent) if spent else None,
        "agent_earned": sum(r["agent_earns"] for r in results),
        "completed_by_input": {k: {"earned": earned[k], "total": counts[k]} for k in counts},
        "g100_ever_earning_leader": retained + len(displaced),
        "g100_final_earned": retained,
        "g100_best_fixed_count": max(fixed_budget),
        "g100_best_fixed_budgets": [i for i, n in enumerate(fixed_budget, 1) if n == max(fixed_budget)],
        "g100_displaced": displaced,
    }


if __name__ == "__main__":
    print(json.dumps(summarize(Path(__file__).resolve().parents[1] / "audit/control-1"), indent=2))
