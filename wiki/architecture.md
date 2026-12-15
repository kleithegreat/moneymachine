# Following one piece of evidence

How raw data enters the repository, becomes point-in-time facts, and feeds forecasts or strategy tests:

1. [HTTP polls](../ingest/datalayer.py) and [WebSocket frames](systems/recorder.md) record raw received bytes and receipt timestamps. [Book archives](systems/archive.md) are an offline historical source whose availability lag must be stated explicitly.
2. [Adapters](../fabric/adapters/) store raw bytes in the [OCaml Content-Addressed Store (CAS)](../fabric/ocaml/src/cas.ml) under their SHA-256 digest and record derived facts against those hashes in the [DuckDB catalog](../fabric/catalog.py). A raw JSON number is not a dated economic release until its knowledge time is recorded.
3. A [pod view](../fabric/views.py) scopes an [MCP service](../fabric/mcp_server.py) to a decision clock ($\text{known\_at} \le \text{as\_of}$). Selecting only versions available at the decision time (point-in-time, PIT) differs from joining on event time in a final snapshot.
4. [Forecasts](systems/ledger.md) are logged in an append-only SQLite ledger and scored against later outcomes. For executable trading strategies see the [Confirmation Wall subproject](research/confirmation-wall/index.md).

The [architecture blueprint](research/library/fabric-blueprint.md) and [source playbook](research/library/fabric-sources.pdf) are historical proposals. A manifest is not a deployed feed, a model theorem does not certify an adapter, and a content hash alone does not establish when a fact was known.

## Replaying one decision

- Start with a fresh catalog for each history, and re-import eligible originals for legacy catalogs (a merged alias list or single attribution per digest cannot reconstruct earlier states; keep original catalogs for audit).
- `core.raw_artifacts` identifies stored bytes; `core.artifact_receipts` records each distinct digest, source, license class, and ingest time. Audit checks matching attribution by each fact's `known_at`; container lineage is checked for attribution only. Passing an audit checks metadata consistency and does not certify real-world receipt on modeled archives.
- The service replays `core.entity_updates` by availability for entity resolution, redaction, and spatial coordinates. Supply `updated_at` as knowledge time with source and license tags. Updates append aliases and replace supplied fields; missing coordinates exclude a spatial point.
- Lexical search rebuilds a Tantivy corpus per cutoff and pod so future documents cannot influence scores or snippets. Search and diffs apply withdrawals by `(source, entity, type, event_time, polarity)`; never assign unrelated documents the same event key.
- Observations (`OBS`), forecasts (`FCST`), and schedules (`SCHED`) have independent revision chains. Within scope, point-in-time and as-of (ASOF) queries rank by receipt, revision, and ID, then filter quality and withdrawals **after** ranking so an unusable winner leaves a gap instead of resurrecting an older version. See the [Lean causal model](../fabric/lean/Fabric/Causal.lean) and [service tests](../fabric/tests/test_mcp_server.py).

Batch CAS imports use `mmfabric cas-put --framed` for up to 128 objects (at most 8 MiB of payload per batch; larger objects go individually). Each framed object has a 4-byte big-endian length prefix followed by exact bytes. Match each JSONL reply by position, digest, and size, and retry on failure (a complete prefix may already be persisted).

## Daily central-bank snapshots

Two 12-hour [polls](../venue/sources/datalayer.json) use [`mmfabric daily`](../fabric/ocaml/src/daily.ml):
- `datalayer.boc-fx`: Bank of Canada indicative daily `FXUSDCAD` and `FXEURCAD` (CAD per unit of foreign currency).
- `datalayer.bcb-selic`: Banco Central do Brasil `selic_effective` (SGS 11), **percent per business day**, not an annual rate.

Both are tagged [internal research only](../venue/sources.toml). Each date is stored at midnight UTC with `known_at` set to poll receipt. Query PIT at each decision for the latest eligible version per day; a missing date in the next five-point window does not retract it. Compare the latest event date and receipt against your own freshness bounds before using a quote.

The [datalayer bridge](../fabric/adapters/datalayer_bridge.py) excludes failed HTTP polls from research results and requires configured URLs, millisecond recorder timestamps, finite decimal strings, unique dates no later than receipt, and all expected series. Invalid snapshots stay in the recorder as skips.

Dated Wave 5 endpoint checks (2024-05-01 through 2024-05-07) returned HTTP 200 with 5 FX dates and 4 Selic dates ([BoC sample](https://www.bankofcanada.ca/valet/observations/FXUSDCAD,FXEURCAD/json?start_date=2024-05-01&end_date=2024-05-07) SHA-256 `41c7f2e20cbe98cbbc543f6d39075679c15cd501fa6d5b50821f7aa0153ee63a`, [BCB sample](https://api.bcb.gov.br/dados/serie/bcdata.sgs.11/dados?formato=json&dataInicial=01/05/2024&dataFinal=07/05/2024) SHA-256 `dfd13ed545349d6aecacd806a15f98e3d763a4550890cafa5f5a4c7266b593ea`). Configuration and historical endpoint checks do not prove live capture.

## Live-edge capture to scoring (Astra F1/F2)

Two of the three Astra Run 1 finalists share a 48-hour offline pipeline over recorded frames: [F1](../audit/context/2026-12-15-astra-run1-phase2-f1.md) (sell-program exhaustion) and [F2](../audit/context/2026-12-15-astra-run1-phase2-f2.md) (persistent options demand).

1. **Capture.** [`mmalpaca run`](systems/recorder.md#the-alpaca-collector-mmalpaca) records one Alpaca stream (SIP or the free `test` feed as JSON, OPRA as MsgPack) into `.jsonl.zst` envelopes holding each frame's exact bytes beside its UTC and monotonic receipt times, plus a plain `alpaca-health.jsonl` of starts, disconnects and server errors.
2. **Replay.** [`F1_f2_replay`](../fabric/ocaml/src/f1_f2_replay.mli) reads those envelopes in file order, decodes each frame with [`Alpaca_wire`](../fabric/ocaml/src/alpaca_wire.mli), and feeds every message to a per-session [`Receipt_gate`](../fabric/ocaml/src/alpaca_wire.mli) at its **receipt** time, so a late quote can never improve an earlier decision and a clock stepping back is counted, not sorted away. Only receipts inside a regular session feed the gate's gap clock (overnight silence is not a drop), but server errors, disconnects and regressions outside sessions still count. SIP corrections and cancels are counted, never applied retroactively.
3. **Gates.** `mmfabric f1-gate --plan P --sip FILE... [--health FILE...]` runs [`F1_exhaustion.run_gate`](../fabric/ocaml/src/f1_exhaustion.mli); `mmfabric f2-gate --plan P --sip FILE... --opra FILE... [--health FILE...]` runs [F2](../fabric/ocaml/src/f2_options.mli) Gates A-C on the frozen schedule (a window every 15 minutes from the open through 15:45 ET; session one calibrates, session two decides). Gate A's subscription count comes from the recorded OPRA acknowledgement, never from the plan. The plan is frozen JSON (sessions, F1 parameters or F2 contracts and pairs, and evidence); missing borrow or execution-capacity evidence is `unverified`.
4. **Report.** One deterministic JSON report (`schema` `f1_f2_replay/1`) with the replay tallies and merged feed health, every episode or window, the gate tests and an `outcome`: `pass` (exit 0), `kill` (exit 1) or `machinery_failed` (exit 3: a malformed envelope or undecodable frame, or for F1, whose frozen thresholds have no feed clause, an unhealthy feed). Bad input exits 2. Its `live_eval.sample` mirrors [`Live_eval.sample`](../fabric/transition/live_eval.mli) field for field (one observation per triggered F1 episode or scheduled F2 session-two window, with attestations); `live_eval` depends on `mmfabric`, not the reverse, so the report carries its input rather than calling it.
5. **Score.** [`Live_eval`](../fabric/transition/live_eval.mli) accepts the complete `f1_f2_replay/1` report or its `live_eval` section through `input_of_json`, `evaluate_json` and `score_json`. Read the replay `outcome` alongside the score: a `machinery_failed` report can score `Kill` because attestations failed. That is a recording failure, not evidence against the strategy.

The replay tests in [`replay_test.ml`](../fabric/ocaml/test/replay_test.ml) regenerate the synthetic F1 and F2 scenarios as envelopes and require identical observations and verdicts to the direct engines. They prove the plumbing, not the strategies: no live Alpaca data has been recorded or replayed.

## Current runtime boundaries

Per [ADR-0002](adrs/0002-polyglot-language-hierarchy.md), programs default to OCaml, builds/config to Nix, and critical invariants to Lean 4. Use `git ls-files '*.py' '*.sh' ':!audit/**'` to list remaining scripts.

- **OCaml (`recorder/`, `fabric/ocaml/`, `fabric/catalog/`, `fabric/transition/`, `ops/`, `pods/ocaml/`, `wiki/server/`):** WebSocket recorder, vault collector and Alpaca collector (`mmrec`, `mmvault`, `mmalpaca`), CAS/PIT/daily/Study-B capture/feed-health and the F1/F2 replay gates (`mmfabric` with `f1-gate` and `f2-gate`, `capture-b`, `feed-health`), the live-edge Confirmation Wall evaluator (`live_eval`, a library in `fabric/transition/`), forecast ledger writer, transitions & read-only verifier (`forecast-ledger`, `ledger-audit`), the DuckDB catalog, pod views and point-in-time search port (`mmcatalog`; see below), offline research probes (`mmpods`), live-recording mirror and verifier (`mirror`, in the cluster image), capacity guard (`diskguard`), repo guard (`guard`), cluster deployers (`apply`, `push`), and the wiki server (`mmwiki`).
- **Lean 4 (`fabric/lean/`, `subprojects/confirmation-wall/`):** causal & `PodView` monotonicity proofs, forecast ledger rules (`ledger-spec` replays the OCaml writer), Stage 6 reference kernel (`refmm`), and Kernel2 verification.
- **Retained Python (`fabric/`, `ingest/`):** DuckDB catalog and Tantivy search (still used by the adapters and the MCP server; the OCaml port in `fabric/catalog/` reads and writes the same files), FastMCP server, `fabric.cas` and `fabric.ledger` compatibility wrappers, and legacy HTTP pollers (`ingest/` — frozen while running on the cluster). The selector v1 RNG replay moved to OCaml (`pods/ocaml/selector_trial.ml`) and the cluster mirror moved to OCaml (`ops/ocaml/mirror.ml`). All non-frozen Python is checked with Ruff and Astral `ty`.

## OCaml catalog port (`fabric/catalog/`)

[`mmcatalog`](../fabric/catalog/src/catalog.mli) runs the Python catalog's schema, macros and queries verbatim through a small DuckDB C binding, so either implementation opens the other's database files and derives the same identifiers and stored JSON text. [Pod views and blinding](../fabric/catalog/src/views.mli), [document diffs](../fabric/catalog/src/pydiff.mli) (a port of `difflib`) and [search](../fabric/catalog/src/search.mli) (a pure-OCaml BM25 reproducing tantivy-py 0.26's scores, ranking and snippets) come with it. The differential test [`test_ocaml_catalog_parity.py`](../fabric/tests/test_ocaml_catalog_parity.py) drives both implementations through random synthetic scenarios and cross-reads their files; keep it passing until the Python callers move.

Its subcommands: `replay`, `audit` and `sql` over a catalog file, and three adapter ports, each into CAS and the catalog: `datalayer` ([the data layer recorder's poll logs and bodies](../fabric/catalog/src/datalayer_bridge.mli), known at poll receipt), `hyperliquid` ([L2 archive Parquet and recorder JSONL books](../fabric/catalog/src/hyperliquid_bridge.mli), known at `max(recv, time) + known_lag_ms`) and `kernel2-export` ([Kernel2's A18 price-only bars](../fabric/catalog/src/kernel2_pod.mli), each frozen at its bar's close).

Known differences: search accepts only bare terms, quoted phrases and `+`/`-` (field queries such as `title:x`, boolean operators, wildcards and ranges are rejected, not guessed); persisted indexes use their own file format, not a Tantivy directory; blinding never redacts less than Python, but on non-ASCII text it can redact more. See [quirks](quirks.md) for Tantivy scoring details.

