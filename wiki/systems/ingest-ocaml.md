# Ingest in OCaml (`services/ingestion/`, `mmingest`)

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

## Crash tests

[`crash_test.ml`](../../services/ingestion/crash_test.ml) (added 2026-12-14) restates the Python's `local` SIGKILL tests (`test_crash_recovery.py`, and those of `test_datalayer.py` and `test_recorder_spec.py`) on real spawned and killed processes, as part of the `ingest-ocaml` check:

- **Body before row.** After every SIGKILL each poll row names a body on disk that decompresses to its SHA-256 and length; a cut body write stays a `.tmp`, never a damaged file under its final name; logs stay append-only. Random kills land inside large body writes of [`datalayer_crash_child`](../../services/ingestion/datalayer_crash_child.ml) (the same recorder over a synthetic transport, never installed), plus kills of the real `mmingest datalayer-record`, whose only transport is HTTPS and so here records refused connections.
- **Torn lines.** A cut log line, mid-file or at the end, is skipped on restart and named on stderr, kept byte for byte; the next row starts on its own line and rows after the cut are still read.
- **The writer lock.** A second recorder on a held directory exits 1 ("has a running writer") without recording while the first runs on; a SIGKILL passes the `flock` to the next recorder; SIGTERM stops one with status 0.

A kill is not a power cut: the page cache survives it, so these tests show the order of the writes, not that `fsync` reached the disk. Kill times are random and the seed is printed.

## Handoff rehearsal

[`handoff/handoff_test.ml`](../../services/ingestion/handoff/handoff_test.ml) (added 2026-12-15) rehearses the cutover's store handoff offline, in one disposable directory: the deployed Python recorder (`datalayer.main` itself, over synthetic feeds and `httpx.MockTransport`), then `mmingest datalayer-record` and `datalayer_crash_child`, then the Python again, as the cut and its way back would. Each side is killed with SIGKILL inside its body writes and leaves a torn tail. After every phase:

- every log byte and stored body either side wrote is kept;
- every row names a body both readers decompress to its sha256 and length;
- both readers skip and name the same torn lines, and the other side's next row starts on its own line;
- each side schedules from the other's rows (a feed polled within its period is not polled again);
- the writer lock refuses the other language's recorder, and a SIGKILL releases it;
- both readers give the same rows and last polls.

It runs in the `ingest-ocaml` check, which carries the image's Python (`pythonFor`) and `ingest/{__init__,live,datalayer}.py` for it. Locally it needs `python3` with httpx, or `$MM_PYTHON`. The kill schedule's seed is printed; `HANDOFF_SEED=<seed>` reruns it (the schedule, not the processes' exact timing). It shows the store crossing the cut, not the cut itself: no image, StatefulSet, mirror or live endpoint is involved, so the plan's rehearsal Job and `accept` remain.

## Form 4 (`form4.ml`)

[`form4.mli`](../../subprojects/insider-trading/form4.mli) parses previously fetched EDGAR full submissions and daily `form.*.idx` bodies offline. The [buying test](../../audit/context/2026-12-15-rank5-form4-blind-audit.md) compares gross non-plan open-market purchases and reporting-person counts with a structural rule that collapses duplicates, offerings, financing, bundled clusters, same-group sales and derivative hedges. Both use the same entry threshold.

[`form4_sell.mli`](../../subprojects/insider-trading/form4_sell.mli) adds holdings and issuer-week selling rules. It compares gross sales, V1 (exclude plans and paired exercises), V2 (also exclude automatic tax sales) and an economic-exposure rule that links filings and plan dates. Both modules are price-blind. The [selling follow-up](../../audit/context/2026-12-15-form4-item408-form144-audit.md) found prior disclosure and insufficient breadth despite the parser fixes.

## Not yet covered

- `sources_record.py` is not ported: the [Python extinction plan](../../audit/program/python-extinction.md) section 2.1 retires it.

## Cutover

A production change, the human's to schedule: add `mmingest` to the image, set the `datalayer` workload's command to `mmingest datalayer-record data/datalayer` in `ops/workloads.nix`, and follow the plan's step 5e (rehearsal, then a round trip back to the Python on the live store). The plan proposed this recorder as `mmdata` inside `services/capture/`; this port is self-contained under `services/ingestion/` and could move there.
