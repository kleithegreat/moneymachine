"""Compatibility binding for Python callers of the OCaml mmfabric store."""

from __future__ import annotations

import json
import re
import subprocess
from dataclasses import dataclass
from pathlib import Path

_HEX64 = re.compile(r"^[0-9a-f]{64}$")


def _validate_digest(digest: str) -> str:
    norm = digest.lower()
    if not _HEX64.fullmatch(norm):
        raise ValueError(f"invalid SHA-256 digest: {digest!r}")
    return norm


def _run(args: list[str], raw: bytes = b"") -> bytes:
    proc = subprocess.run(["mmfabric", *args], input=raw, capture_output=True)
    if proc.returncode:
        raise ValueError(proc.stderr.decode(errors="replace").strip())
    return proc.stdout


@dataclass(frozen=True)
class CASRecord:
    """Metadata returned when storing an immutable payload into CAS."""

    sha256: str
    uri: str
    byte_size: int
    compressed_size: int
    existed: bool


class CASStore:
    """Content-addressable Zstd blob store keyed by uncompressed SHA-256 digest."""

    def __init__(self, root: Path | str, *, uri_prefix: str | None = None, level: int = 9) -> None:
        self.root = Path(root)
        self.base_dir = self.root / "cas" / "sha256"
        self.uri_prefix = uri_prefix.rstrip("/") if uri_prefix else None
        self.level = level

    def path_for(self, digest: str) -> Path:
        norm = _validate_digest(digest)
        return self.base_dir / norm[:2] / norm[2:4] / f"{norm}.zst"

    def uri_for(self, digest: str) -> str:
        norm = _validate_digest(digest)
        if self.uri_prefix is not None:
            return f"{self.uri_prefix}/{norm[:2]}/{norm[2:4]}/{norm}.zst"
        return self.path_for(norm).resolve().as_uri()

    def exists(self, digest: str) -> bool:
        return self.path_for(digest).is_file()

    def put(self, raw: bytes) -> CASRecord:
        """Persist `raw` once under its SHA-256 digest, verifying any pre-existing object."""
        args = ["cas-put", "--root", str(self.root.absolute()), "--level", str(self.level)]
        if self.uri_prefix is not None:
            args.extend(["--uri-prefix", self.uri_prefix])
        return CASRecord(**json.loads(_run(args, raw)))

    def get(self, digest: str) -> bytes:
        """Read and verify the decompressed bytes for `digest`."""
        norm = _validate_digest(digest)
        dest = self.path_for(norm)
        if not dest.is_file():
            raise FileNotFoundError(f"CAS object not found: {norm}")
        return _run(["cas-get", "--root", str(self.root.absolute()), norm])
