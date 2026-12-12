# Following one piece of evidence

1. [HTTP polls](../ingest/datalayer.py) and [WebSocket frames](../recorder/RECORDER.md)
   record received bytes and time. [Archives](../ingest/ARCHIVE.md) are a
   different source: availability assumptions must be stated.
2. [Adapters](../fabric/adapters/) put bytes into the [OCaml CAS](../fabric/ocaml/src/cas.ml)
   and associate derived facts with hashes in the [catalog](../fabric/catalog.py).
   A generic JSON number is not yet a correctly dated economic release.
3. A [pod view](../fabric/views.py) scopes a [service](../fabric/mcp_server.py).
   Select versions at the decision clock. A join on event time in a final
   snapshot answers a different question from replaying historical decisions.
4. [Forecasts](../fabric/ledger.py) are scored against later outcomes.
   For executable strategies see the [confirmation-wall subproject](../subprojects/confirmation-wall/README.md).

The [blueprint](../docs/quantitative_multi_modal_data_fabric_architecture.md)
and [source playbook](../docs/Data%20Fabric%20Source%20Implementation.pdf)
are proposals. A manifest is not a deployed feed, a theorem about a model
does not certify an adapter, and a hash does not establish when a fact was known.

## Replaying one decision

- Start with a fresh catalog for each history. Reimport eligible originals
  for legacy catalogs: a merged alias list or a single attribution per digest
  cannot reconstruct earlier states. Keep the original catalogs for audit.
- `core.raw_artifacts` identifies stored bytes. `core.artifact_receipts`
  records each distinct digest, source, license and ingest time. Audit
  requires matching attribution by the fact's `known_at`; container lineage
  is checked for attribution only. The timestamps are adapter inputs, which
  can be modeled for archives. A passing audit does not certify real receipt.
- The service replays `core.entity_updates` by availability for resolution,
  redaction and spatial coordinates. Supply `updated_at` as knowledge time
  and tag the source and license. Updates add aliases and replace supplied
  fields; alias revocation is not modeled. Missing coordinates exclude a point.
- Service search rebuilds a Tantivy corpus for that cutoff and pod so future
  documents cannot affect scores or snippets. A standalone index with only
  hit filters is unsuitable for causal ranking. Search and diffs apply
  withdrawals by source, entity, type, event time and polarity; do not
  assign unrelated documents the same event key.
- Observations, forecasts and schedules have independent revision chains.
  Within scope, rank by receipt, revision and ID, then check withdrawal
  and quality. An unusable winner leaves a gap. See the [Lean model](../fabric/lean/Fabric/Causal.lean)
  and [service regressions](../fabric/tests/test_mcp_server.py).

Book imports use `mmfabric cas-put --framed` for batches of up to 128
objects (8 MiB of payload, otherwise individual puts). Each object has a
four-byte big-endian length followed by its exact bytes. Match each JSONL
reply by position, digest and size. Retry the batch on failure: a complete
prefix can already be stored. Each object retains its own verification,
sync and citation. Benchmark catalog and filesystem cost before scaling.

## Daily central-bank snapshots

Two 12-hour [polls](../venue/sources/datalayer.json) use
[`mmfabric daily`](../fabric/ocaml/src/daily.ml). `datalayer.boc-fx` is
Bank of Canada's indicative daily `FXUSDCAD` and `FXEURCAD`, CAD per unit
of foreign currency. `datalayer.bcb-selic` is Banco Central do Brasil's
`selic_effective` (SGS 11), **percent per business day**, not an annual
rate. Both are [internal research only](../venue/sources.toml).

Each date is a label stored at midnight UTC; `known_at` is the poll receipt,
even for older observations. Each receipt is a new original snapshot, not a
publisher revision number. Query PIT at each decision to select the last
eligible version per day. A missing date in the next five-point window
does not retract it. This detects changes seen between polls, not intermediate
versions or historical first publications. Compare the most recent event
date and receipt to your own freshness limits before using a quote.

The [bridge](../fabric/adapters/datalayer_bridge.py) keeps failed HTTP polls
out of research results. Daily snapshots additionally require the configured
URL, recorder millisecond timestamps, valid finite decimal strings, unique
dates no later than receipt and all expected series. Invalid snapshots stay
in the recorder, counted as skips. Tests exercise reverse import order and
license filtering. To check a new deployment, compare logged status, body
schema, lag and PIT coverage on **released inputs only**; configuration and
historical endpoint checks do not prove capture.

**Wave 5 checks.** Dated queries for 2024-05-01 through 2024-05-07
returned HTTP 200. Each FX series decoded five dates; Selic decoded four.
Response SHA-256s (identities of these samples, not guarantees across revisions):

- [BoC](https://www.bankofcanada.ca/valet/observations/FXUSDCAD,FXEURCAD/json?start_date=2024-05-01&end_date=2024-05-07)
  `41c7f2e20cbe98cbbc543f6d39075679c15cd501fa6d5b50821f7aa0153ee63a`
- [BCB](https://api.bcb.gov.br/dados/serie/bcdata.sgs.11/dados?formato=json&dataInicial=01/05/2024&dataFinal=07/05/2024)
  `dfd13ed545349d6aecacd806a15f98e3d763a4550890cafa5f5a4c7266b593ea`

The [mock polls](../fabric/tests/test_adapters.py) use the configured
rolling endpoints. They cross midnight between send and receipt and check
CAS, point-in-time selection, scoped search and exclusion of HTTP 503.

## Functional migration: independent work packets

Use [ADR 0002](adrs/0002-polyglot-language-hierarchy.md) for language choices.
`git ls-files '*.py' '*.sh' ':!audit/**' ':!docs/**'` locates remaining
scripts; also inspect embedded launch commands in the flakes. The coordinator
owns common Nix wiring and the final switch. Workers can proceed concurrently:

| Owner / boundary | Deliverable | Cutover evidence |
|---|---|---|
| Research · `pods/ocaml` | [Factorial and order-book controls](../docs/future-work.md) | Freeze the next comparison before new evidence |
| Operations · `ops/ocaml` | Retire the old capacity alarm after [activation](../CLUSTER.md#capacity-guard) | Check the installed service and visible alarm; the mirror still imports Python counters |
| Deployment · `ops/` | [OCaml deployers](../ops/deploy/) consume [Nix-validated manifests](../ops/validate-workloads.nix) | `nix run .#workload-tests` exercises all 74 mutations, stubbed apply/push and dirty revision refusal |
| Data · `fabric/ocaml` | [Compatibility binding](../fabric/cas.py) batches per-frame writes; `nix develop` supplies `mmfabric` | Measure end-to-end ingest and per-query index rebuild cost on a representative eligible workload |
| Forecasting · `fabric/transition` | [Cross-runtime replay](../fabric/tests/test_views_and_ledger.py) compares rows, hashes and scores; [fixtures](../fabric/transition/ledger_test.ml) cover large integer literals and all 2,098 positive binary64 powers of two against a CPython digest | Keep Python callers pending negative zero, unsupported timestamp forms and migration checks |

Leave the deployed recorder, CLI and mirror together until a crash-recovery
and image transition is ready. Port the kernel's shell test drivers against
the independent subflake, preserving frozen fixtures. Keep Python at real
boundaries while needed: the v1 RNG replay, Python library adapters and tests
exercising those interfaces. Delete obsolete helpers rather than translating
them line for line. Git needs a bootstrap before Nix can read the staged tree.
