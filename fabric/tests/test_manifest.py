"""Unit tests for `fabric.manifest` YAML contracts, shipped manifests and the OCaml validator.

`mmfabric validate-manifests` replaced `python -m fabric validate-manifests`. The parity
tests here hold it to the Pydantic loader: same report on the shipped manifests, and
never accepting a manifest that Pydantic rejects.
"""

from __future__ import annotations

import json
import subprocess
from pathlib import Path
from typing import Any

import pytest
import yaml
from pydantic import ValidationError

from fabric.manifest import SourceManifest, load_all_manifests, load_manifest

_MANIFEST_DIR = Path(__file__).resolve().parents[1] / "manifests"

_BASE = """source_id: src
domain: macro
modality: tabular
storage_tier: local_hot_ducklake
temporal_semantics: append_only
"""


def _python_report(manifests: dict[str, SourceManifest]) -> dict[str, Any]:
    return {
        "count": len(manifests),
        "sources": {
            sid: {
                "domain": m.domain,
                "modality": m.modality,
                "storage_tier": m.storage_tier,
                "temporal_semantics": m.temporal_semantics,
                "license_class": m.license_class,
            }
            for sid, m in manifests.items()
        },
    }


def _ocaml_validate(directory: Path) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["mmfabric", "validate-manifests", "--manifests", str(directory)],
        capture_output=True,
        text=True,
        check=False,
    )


def test_shipped_manifests_load_and_validate() -> None:
    manifests = load_all_manifests(_MANIFEST_DIR)
    assert {
        "hyperliquid_ws",
        "macro_datalayer",
        "clinicaltrials_gov_v2",
        "sec_edgar",
        "polymarket_clob",
    }.issubset(manifests)
    assert manifests["polymarket_clob"].temporal_polarity == "FCST"
    assert manifests["macro_datalayer"].temporal_semantics == "restatable_vintage"


def test_manifest_rejects_extra_fields_and_duplicates(tmp_path: Path) -> None:
    bad = tmp_path / "bad.yaml"
    bad.write_text(_BASE + "cadence: hourly\nunexpected_flag: true\n")
    with pytest.raises(ValidationError):
        load_manifest(bad)
    proc = _ocaml_validate(tmp_path)
    assert proc.returncode == 1
    assert "unexpected_flag (line 7): extra inputs are not permitted" in proc.stderr

    bad.unlink()
    for idx in (1, 2):
        (tmp_path / f"dup{idx}.yaml").write_text(_BASE + "cadence: hourly\n")
    with pytest.raises(ValueError, match="duplicate source_id"):
        load_all_manifests(tmp_path)
    proc = _ocaml_validate(tmp_path)
    assert proc.returncode == 1
    assert 'duplicate source_id "src"' in proc.stderr


def test_ocaml_report_matches_python_on_shipped_manifests() -> None:
    proc = _ocaml_validate(_MANIFEST_DIR)
    assert proc.returncode == 0, proc.stderr
    report = json.loads(proc.stdout)
    expected = _python_report(load_all_manifests(_MANIFEST_DIR))
    assert report == expected
    assert list(report["sources"]) == list(expected["sources"])


# Lines appended to `_BASE`. Each is either rejected by both validators or accepted by
# both with the same report; `stricter` marks the ones only Pydantic accepts.
_CASES = [
    ("cadence: hourly", "both"),
    ("cadence: '60'", "both"),
    ("cadence: 60", "neither"),
    ("cadence: 1:30", "neither"),
    ("cadence: yes", "neither"),
    ("cadence: 2026-01-01", "neither"),
    ("cadence:", "neither"),
    ("cadence: ''", "neither"),
    ("cadence: hourly\nmodality: event_log", "stricter"),
    ("cadence: hourly\ntemporal_polarity: obs", "neither"),
    ("cadence: hourly\ntemporal_polarity: null", "neither"),
    ("cadence: hourly\nlicense_class: CC_BY", "both"),
    ("cadence: hourly\nlive_collection_start: 2026-10-28T05:30:00+05:30", "both"),
    ("cadence: hourly\nlive_collection_start: '2026-10-28T00:00:00'", "stricter"),
    ("cadence: hourly\nlive_collection_start: 1700000000", "stricter"),
    ("cadence: hourly\nlive_collection_start: not-a-time", "neither"),
    ("cadence: hourly\nquality_sla:\n  max_freshness_lag_hours: 0", "neither"),
    ("cadence: hourly\nquality_sla:\n  max_freshness_lag_hours: 1_000", "both"),
    ("cadence: hourly\nquality_sla:\n  max_freshness_lag_hours: '48'", "stricter"),
    ("cadence: hourly\nquality_sla:\n  require_raw_cas_hash: off", "both"),
    ("cadence: hourly\nquality_sla:\n  require_raw_cas_hash: 1", "stricter"),
    ("cadence: hourly\nquality_sla:", "neither"),
    ("cadence: hourly\nentity_resolvers:\n  - local_key: k\n    target_node_type: T", "neither"),
    (
        "cadence: hourly\nentity_resolvers:\n  - local_key: 7\n    target_node_type: T\n    resolver_pipeline: p",
        "neither",
    ),
    ("cadence: &c hourly", "stricter"),
    ("cadence: hourly\n---\nsource_id: other", "neither"),
]


@pytest.mark.parametrize(("extra", "verdict"), _CASES)
def test_ocaml_never_accepts_what_pydantic_rejects(tmp_path: Path, extra: str, verdict: str) -> None:
    (tmp_path / "m.yaml").write_text(_BASE + extra + "\n")
    try:
        manifests = load_all_manifests(tmp_path)
    except (ValidationError, ValueError, yaml.YAMLError):
        manifests = None
    proc = _ocaml_validate(tmp_path)
    assert (manifests is not None) == (verdict in ("both", "stricter"))
    assert (proc.returncode == 0) == (verdict == "both"), proc.stderr
    if manifests is not None and proc.returncode == 0:
        assert json.loads(proc.stdout) == _python_report(manifests)
