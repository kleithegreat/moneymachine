# moneymachine

Start with the [current handoff](progress.md) for the next decision or the [research agenda](research/agenda.md) for the evidence behind each candidate.

| Task | Where to look |
|---|---|
| Investigate a hypothesis | [Research guide](research/index.md) · [Source readiness](research/sources.md) · [Papers](research/papers.md) |
| Trace a decision back to the data | [Architecture](architecture.md) · [System contracts](systems/index.md) |
| Run a check | [Commands](operations.md) · [Offline experiments](research/experiments.md) · [Pitfalls](quirks.md) |
| Maintain a service | [Cluster](cluster.md) · [Architecture decisions](adrs/index.md) |
| Assign or review work | [Shared rules](../AGENTS.md) · [Coordinator procedure](coordinator.md) |

## Code map

| Area | Where to change it |
|---|---|
| Data sources | [Source registry](../venue/sources.toml) and [poll configuration](../venue/sources/datalayer.json) |
| Capture | [Stream recorders](../recorder/) and [HTTP pollers](../ingest/) |
| Filing extraction | [OCaml readers](../ingest/ocaml/), including [tenders](../ingest/ocaml/tender_filings/) and [fund holdings](../ingest/ocaml/nport/) |
| Point-in-time data | [Storage and replay](../fabric/ocaml/) · [Catalog and search](../fabric/catalog/) · [Python adapters](../fabric/adapters/) |
| Evaluation | [Research probes](../pods/ocaml/) · [Forecast ledger and scoring](../fabric/transition/) · [Lean proofs](../fabric/lean/) |
| Papers and simulation | [Subprojects](../subprojects/) · [Confirmation Wall](research/confirmation-wall/index.md) · [Parked studies](../subprojects/parked/README.md) |
| Tooling | [Nix builds](../flake.nix) · [Workloads](../ops/) · [Guards and mirror](../ops/ocaml/) · [Wiki server](server/) |

## Where information belongs

- Edit the **wiki** in place for current research, contracts and procedures. Check the code and tests for behavior. The [library](research/library/) and dated handoffs are historical.
- Use **Git** for routine changes, rationale and checks. Keep scratch notes outside the repository.
- Cite **[audit](../audit/README.md)** when a result depends on what was decided, frozen or observed. Follow the study's link to its evidence, or look up [criteria](../audit/criteria.md) and [decisions](../audit/decisions.md). These records are append-only.

For [local search](operations.md), use `nix run .#mmwiki -- search --root . "buybacks"`. Add `--in audit` before the query to search only the evidence.
