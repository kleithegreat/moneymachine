"""Disposable selector trial: print only training packets until picks have been locked."""

from __future__ import annotations

import argparse
import json
from collections.abc import Sequence
from math import sqrt
from random import Random
from statistics import fmean, pstdev
from string import ascii_uppercase

TRIALS = (1, 2)
FEATURES = 7
COST = 0.01
Program = tuple[int, ...]
Row = tuple[tuple[int, ...], int, int]


def _sample(trial: int, phase: str, n: int) -> list[Row]:
    """Each row is a new one-period bet. The twins share the exact same noise."""
    rng = Random(f"selector-v1:{trial}:{phase}")
    driver = Random(f"driver:{trial}").randrange(FEATURES)
    rows = []
    for _ in range(n):
        x = tuple(rng.choice((-1, 1)) for _ in range(FEATURES))
        noise = rng.choice((-1, 1))
        planted = x[driver] if rng.random() < 0.30 else noise
        rows.append((x, planted, noise))
    return rows


def _sign(x: int) -> int:
    return 1 if x >= 0 else -1


def _pnl(program: Program, x: Sequence[int], y: int) -> float:
    return _sign(sum(w * f for w, f in zip(program, x, strict=True))) * y - COST


def training(trial: int) -> tuple[dict[str, Program], dict[str, float]]:
    rows = _sample(trial, "train", 96)
    singles = [tuple(int(i == j) for i in range(FEATURES)) for j in range(FEATURES)]
    fitted = tuple(_sign(sum(x[i] * y for x, y, _ in rows)) for i in range(FEATURES))
    candidates = [*singles, fitted]
    Random(f"order:{trial}").shuffle(candidates)
    programs = dict(zip(ascii_uppercase[: len(candidates)], candidates, strict=True))
    scores = {}
    for name, p in programs.items():
        returns = [_pnl(p, x, y) for x, y, _ in rows]
        scores[name] = round(fmean(returns) / pstdev(returns), 6)
    return programs, scores


def packet(trial: int) -> str:
    programs, scores = training(trial)
    return (
        "Select ONE strategy to maximize expected mean net return on new independent rounds of this synthetic "
        "market. Each round opens and closes one unit, paying 0.01 total against a +/-1 return. Signals are "
        "independent fair signs observed before the return. Position = sign(dot(weights, signals)). Single "
        "signals are prespecified. The all-signal vote fitted each weight's sign to the same 96 training "
        "returns used for these net per-round Sharpes. No validation scores available. Ties: earliest letter. "
        "Respond with just the chosen letter.\n"
        + "\n".join(f"{name} weights={p} Sharpe={scores[name]:.6f}" for name, p in programs.items())
    )


def baselines(trial: int) -> tuple[dict[str, Program], dict[str, str]]:
    programs, scores = training(trial)
    penalty = sqrt(96)
    selectors = {
        "leader": max(scores, key=scores.__getitem__),
        "penalized": max(scores, key=lambda k: scores[k] - sqrt(sum(map(abs, programs[k]))) / penalty),
    }
    return programs, selectors


def calibration() -> dict[str, int]:
    """How often would the two cheap selectors disagree? No fresh rows or agents."""
    disagreements = 0
    for trial in range(3, 1003):
        _, picks = baselines(trial)
        disagreements += picks["leader"] != picks["penalized"]
    return {"training_packets": 1000, "disagreements": disagreements}


def grade(trial: int, picks: dict[str, str]) -> dict[str, object]:
    programs, selectors = baselines(trial)
    if picks.keys() != {"opus", "neon"} or any(name not in programs for name in picks.values()):
        raise ValueError("expected one valid pick per agent")
    selectors.update(picks)
    rows = _sample(trial, "fresh", 4096)
    metrics = {
        k: [
            round(fmean(_pnl(p, x, y) for x, y, _ in rows), 5),
            round(fmean(_pnl(p, x, noise) for x, _, noise in rows), 5),
        ]
        for k, p in programs.items()
    }
    driver = Random(f"driver:{trial}").randrange(FEATURES)
    plant = next(k for k, p in programs.items() if p[driver] and sum(map(abs, p)) == 1)
    return {"picks": selectors, "plant": plant, "fresh_and_null_means": metrics}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trial", type=int, choices=TRIALS, nargs="?")
    parser.add_argument("--calibrate", action="store_true")
    parser.add_argument("--grade", nargs=2, metavar=("OPUS", "NEON"))
    args = parser.parse_args()
    if args.calibrate and args.trial is None and not args.grade:
        print(json.dumps(calibration()))
    elif args.trial is None or args.calibrate:
        parser.error("choose either --calibrate alone or a trial number")
    elif args.grade:
        print(json.dumps(grade(args.trial, dict(zip(("opus", "neon"), args.grade, strict=True)))))
    else:
        print(packet(args.trial))
