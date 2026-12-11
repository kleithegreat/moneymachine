import hashlib
import json
from pathlib import Path

import pytest

from pods.selection import summarize
from pods.selector_trial import grade, packet
from pods.smoke import run


def test_synthetic_capture_to_settlement() -> None:
    report = run()
    assert report["simulation"] and report["resolved_count"] == 1 and report["excluded_count"] == 0
    assert report["mean_brier"] == 0.0625
    assert report["constant_half_brier"] == 0.25


def test_replay_locked_selector_packet() -> None:
    # A change in signal labels, RNG or formatting would invalidate the recorded picks.
    assert (
        hashlib.sha256(packet(1).encode()).hexdigest()
        == "60053d19b1e24b518dcaf3442070fd039a715ab1e63abd1357367f069f4c583c"
    )
    result = grade(1, {"opus": "D", "neon": "D"})
    assert result["plant"] == "D"
    metrics = result["fresh_and_null_means"]
    assert isinstance(metrics, dict)
    assert metrics["D"] == [0.28785, -0.01635]
    with pytest.raises(ValueError, match="valid pick"):
        grade(1, {"leader": "A", "neon": "D"})


def test_stopped_trial_excludes_unpaired_search_and_preserves_a_miss(tmp_path: Path) -> None:
    (tmp_path / "manifest.json").write_text('{"markets":["first","unused"]}')
    result = {"id": "first", "ended": "killed", "searcher_earns": False, "agent_earns": False}
    (tmp_path / "results.jsonl").write_text(json.dumps(result))
    trial = {
        "id": "first",
        "earns": False,
        "pick": "b",
        "evaluations": 100,
        "earlier": [{"evaluation": 1, "pick": "a", "earns": True}, {"evaluation": 3, "pick": "b", "earns": False}],
    }
    (tmp_path / "searcher.jsonl").write_text(json.dumps(trial) + '\n{"id":"unused","earns":true}')
    report = summarize(tmp_path)
    assert report["completed"] == 0 and report["judged"] == 1
    assert report["g100_displaced"] == ["first"]
    assert report["g100_final_earned"] == 0
    assert report["g100_best_fixed_budgets"] == [1, 2]
    (tmp_path / "searcher.jsonl").write_text(json.dumps({**trial, "id": "wrong"}))
    with pytest.raises(ValueError, match="unpaired"):
        summarize(tmp_path)
