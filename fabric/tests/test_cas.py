"""Unit tests for `fabric.cas` content-addressable storage and quarantine."""

from __future__ import annotations

import hashlib
import subprocess
from pathlib import Path

import pytest
import zstandard as zstd

from fabric.cas import CASStore


def test_cas_round_trip_and_deduplication(tmp_path: Path) -> None:
    store = CASStore(tmp_path, uri_prefix="cas://local")
    payload = b'{"feed":"gdelt-events","ok":true}\n' * 8

    first = store.put(payload)
    assert not first.existed
    assert first.sha256 == hashlib.sha256(payload).hexdigest()
    assert first.byte_size == len(payload)
    assert first.uri.startswith("cas://local/")
    assert store.exists(first.sha256)
    assert store.get(first.sha256) == payload

    second = store.put(payload)
    assert second.existed
    assert second.sha256 == first.sha256


def test_frame_boundaries_retry_and_order(tmp_path: Path) -> None:
    store = CASStore(tmp_path, uri_prefix="cas://test")
    payloads = [b"", b"\x00\xff\n", *(i.to_bytes(2, "big") for i in range(128)), b"\x00\xff\n"]
    records = list(store.put_many(payloads))
    assert [r.sha256 for r in records] == [hashlib.sha256(raw).hexdigest() for raw in payloads]
    assert all(r.uri.startswith("cas://test/") for r in records)
    assert not any(r.existed for r in records[:-1]) and records[-1].existed
    assert store.get(records[1].sha256) == payloads[1]

    for suffix in (b"\0", b"\0\0\0\2x", b"\xff" * 4):
        result = subprocess.run(
            ["mmfabric", "cas-put", "--root", str(tmp_path), "--framed"],
            input=b"\0\0\0\3abc" + suffix,
            capture_output=True,
        )
        assert result.returncode != 0 and b"CAS frame" in result.stderr
    # The complete prefix is independently durable, not a partial second object.
    first, second = store.put_many([b"abc", b"xy"])
    assert first.existed and not second.existed
    assert store.get(first.sha256) == b"abc"


def test_cas_quarantines_corrupt_blob_and_recovers(tmp_path: Path) -> None:
    store = CASStore(tmp_path)
    payload = b"canonical raw payload bytes"
    rec = store.put(payload)
    path = store.path_for(rec.sha256)

    # Corrupt stored bytes on disk so SHA-256 verification fails on next get/put.
    corrupt_zst = zstd.ZstdCompressor().compress(b"tampered bytes")
    path.write_bytes(corrupt_zst)

    with pytest.raises(ValueError, match="integrity mismatch"):
        store.get(rec.sha256)

    healed = store.put(payload)
    assert not healed.existed
    assert store.get(rec.sha256) == payload
    damaged = list(path.parent.glob(f"{path.name}.damaged-*"))
    assert len(damaged) == 1


def test_cas_quarantines_invalid_zstd_stream(tmp_path: Path) -> None:
    store = CASStore(tmp_path)
    payload = b"valid source bytes"
    rec = store.put(payload)
    path = store.path_for(rec.sha256)
    path.write_bytes(b"not-a-valid-zstd-frame")

    healed = store.put(payload)
    assert not healed.existed
    assert store.get(rec.sha256) == payload
    assert list(path.parent.glob(f"{path.name}.damaged-*"))


def test_cas_rejects_invalid_digest(tmp_path: Path) -> None:
    store = CASStore(tmp_path)
    with pytest.raises(ValueError, match="invalid SHA-256"):
        store.path_for("deadbeef")


def test_legacy_frame_and_interrupted_repair(tmp_path: Path) -> None:
    store = CASStore(tmp_path / "space #")
    raw = bytes(range(256)) * 2048
    digest = hashlib.sha256(raw).hexdigest()
    dest = store.path_for(digest)
    dest.parent.mkdir(parents=True)
    dest.write_bytes(zstd.compress(raw[:123]) + zstd.compress(raw[123:]))
    assert store.get(digest.upper()) == raw
    assert store.put(raw).uri == dest.as_uri()

    # Crash after quarantine link creation, before publication.
    torn = dest.read_bytes()[:-1]
    dest.write_bytes(torn)
    damaged = dest.with_name(dest.name + ".damaged-" + hashlib.sha256(torn).hexdigest()[:16])
    damaged.hardlink_to(dest)
    (dest.parent / ".cas-orphan.tmp").write_bytes(b"unfinished")
    with pytest.raises(ValueError, match="truncated"):
        store.get(digest)
    assert not store.put(raw).existed
    assert store.get(digest) == raw and damaged.read_bytes() == torn
