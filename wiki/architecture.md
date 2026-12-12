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

## Functional migration: independent work packets

Use [ADR 0002](adrs/0002-polyglot-language-hierarchy.md) for language choices.
`git ls-files '*.py' '*.sh' ':!audit/**' ':!docs/**'` locates remaining
scripts; also inspect embedded launch commands in the flakes. The coordinator
owns common Nix wiring and the final switch. Workers can proceed concurrently:

| Owner / boundary | Deliverable | Cutover evidence |
|---|---|---|
| Research · `pods/ocaml` | Separate ranking from abstention after [calibration](../docs/future-work.md) | New seeds, matched null, identical entry rule |
| Operations · `ops/ocaml` | Retire the old capacity alarm after [activation](../CLUSTER.md#capacity-guard) | Check the installed service and visible alarm; the mirror still imports Python counters |
| Deployment · `ops/` | Retire shell deployer and test harness; [Nix validation](../ops/validate-workloads.nix) now guards manifest construction | Preserve all 74 mutation cases, stubbed apply/push and refusal on dirty revisions |
| Data · `fabric/ocaml` | Measure process cost of the [compatibility binding](../fabric/cas.py); `nix develop` supplies `mmfabric` | Check throughput on generated objects before adopting in a hot loop |
| Forecasting · `fabric/transition` | Broaden OCaml ledger parity before switching Python callers | One simple ASCII fixture matches exactly. Expand float, timestamp, Unicode and citation coverage; reject unsupported inputs |

Leave the deployed recorder, CLI and mirror together until a crash-recovery
and image transition is ready. Port the kernel's shell test drivers against
the independent subflake, preserving frozen fixtures. Keep Python at real
boundaries while needed: the v1 RNG replay, Python library adapters and tests
exercising those interfaces. Delete obsolete helpers rather than translating
them line for line. Git needs a bootstrap before Nix can read the staged tree.
