import hashlib

import pytest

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
