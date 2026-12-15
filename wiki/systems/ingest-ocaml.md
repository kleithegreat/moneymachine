# Ingest in OCaml (`ingest/ocaml/`, `mmingest`)

An OCaml port of `ingest/terms.py`, `live.py`, `datalayer.py`, `archive.py` and `compute.py`, built beside them. The Python stays deployed: the cluster's `datalayer` StatefulSet runs `python -m ingest datalayer-record` until the image cutover (below), and Kernel2's `archive_local.ml` still imports `ingest.archive.parse`.

| Python | OCaml | Command |
|---|---|---|
| `terms.py` | `terms.ml` | `mmingest license-class SOURCE`, `mmingest allowlist [--source S] [--retrieval] [--license L]...` |
| `live.py` (day files, writer lock, stop) | `live.ml`, `pyjson.ml` | |
| `datalayer.py` | `datalayer.ml`, `httpq.ml` | `mmingest datalayer-record OUT_DIR [--feeds F] [--keys F]` |
| `archive.py`, `compute.py` | `archive.ml`, `s3.ml`, `sigv4.ml`, `lz4.ml`, `compute.ml` | `mmingest archive-fetch START END COIN... [--hours H...] [--max-dollars X] [--root DIR]` |

`nix build .#mmingest` runs the tests (check `ingest-ocaml`); `nix run .#mmingest -- ...` runs the command. Paths default to the repository layout relative to the working directory, as the image runs in `/app/repo`. The archive finds DuckDB as `$MM_DUCKDB` or `duckdb` on `PATH`; the flake's app puts it there, and the package itself references no DuckDB, so an image that only records does not carry it.

## What stays identical

- **Poll rows and repairs** are byte-identical to the Python's (`json.dumps` with `ensure_ascii` and compact separators), bodies are stored under the same names, and each implementation reads the other's bodies and logs.
- **Requests** go to the target httpx 0.28.1 sends: it re-encodes every query (five declared feeds' targets differ from their declared bytes: CFTC's three, openFDA, EIA's storage series) and appends the credential. Headers: the file's `User-Agent` unless the credential is one, `Accept` as declared or `*/*`, `Accept-Encoding: gzip, deflate`, decoded. HTTP/1.1, no redirects, 120 s connect and read timeouts.
- **The writer lock** is `flock(2)`, so the OCaml and Python recorders exclude each other in one directory.
- **Archive parsing** gives the same float bits as `archive.parse`, including its quirks: only the first LZ4 frame of a file is read, and equal times keep the first. Snapshot tables have polars' schema and column order and the same `source_hours` metadata.

## Deliberate differences

- `Live.read` skips a line with a cut UTF-8 sequence; `live.read` raises (`test_recorder_spec.py`'s strict xfail).
- A request that gets no response stores `CurlException(...)` as its body, where the Python stored `repr` of the httpx exception. The status is null in both.
- An empty credential value is not redacted (Python's `bytes.replace(b"", ...)` would insert the marker between every byte).
- Snapshot tables are written by the DuckDB CLI with zstd; their Parquet bytes differ from polars', not their contents.
- S3 requests are signed in OCaml (Signature Version 4, checked against botocore's signatures). Credentials come from the environment or the shared credentials file's profile; SSO, assumed roles and instance metadata are not read. Five attempts on throttling, a 5xx or a transport error, as botocore's legacy retries.
- A raw archive file whose first frame decodes past 1 GiB is refused (an hour of one coin's books is tens of MB); a coin named twice in one fetch is fetched and built once.
- A discovery pattern's `\d` matches ASCII digits only (Python's matches any Unicode digit). The one declared pattern, GDELT's, reads ASCII.

## Not yet covered

- The Python tests marked `local` that kill a recorder mid-write (`test_crash_recovery.py`, the SIGKILL tests of `test_datalayer.py` and `test_recorder_spec.py`) are not restated. The OCaml keeps the same order (body durable before its row; a repair on the record before the move), which those tests check in the Python.
- `sources_record.py` is not ported: the [Python extinction plan](../../audit/program/python-extinction.md) section 2.1 retires it.

## Cutover

A production change, the human's to schedule: add `mmingest` to the image, set the `datalayer` workload's command to `mmingest datalayer-record data/datalayer` in `ops/workloads.nix`, and follow the plan's step 5e (rehearsal, then a round trip back to the Python on the live store). The plan proposed this recorder as `mmdata` inside `recorder/`; this port is self-contained under `ingest/ocaml/` and could move there.
