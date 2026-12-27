# ADR 0011: Organize research by study

**Accepted · 2026-12-27 04:32 UTC (2026-12-26 23:32 EST).** Updates the directory conventions of [0004](0004-subproject-confirmation-wall.md) and [0007](0007-live-edge-pivot-and-parking.md).

## Context

The Python-to-OCaml migration left unrelated studies together in `pods/ocaml/` and split individual studies across packages. The tender reader and payoff tests maintained separate copies of identical expected results.

## Decision

Keep each study's implementation, tests, fixtures and any paper under `subprojects/<slug>/`. Track status in the [agenda](../research/agenda.md) and [paper index](../research/papers.md). The four parked proposals stay parked.

Shared readers and evaluation tools live in `services/`. A test spanning several studies belongs in `tests/`. The [root Dune project](../../dune-project) covers research; [Nix](../../nix/research.nix) selects inputs separately for `mmingest` and `mmpods`. Their public commands and the independent Confirmation Wall toolchains stay in place.

## Consequences

For an exact historical path, use the revision cited in the evidence. For the current implementation, follow the [code map](../index.md#code-map) or this guide from `32f6fe5f`:

| Earlier path | Current location |
|---|---|
| `pods/ocaml/{ibit_*,h1_*,hl_flow_shock*}` | `subprojects/bitcoin-ibit/` with registered relative paths intact |
| `pods/ocaml/f3_*` | `subprojects/leveraged-etf/` |
| `ingest/ocaml/thirteenf_*` | `subprojects/institutional-holdings/` |
| `ingest/ocaml/{thirteenf,nport}` | `services/filings/` |
| `ingest/ocaml/tender_filings`, `pods/ocaml/tender_payoff` | `subprojects/tender-offers/{filings,payoff}` with shared `fixtures/` |
| `subprojects/parked/<slug>` | `subprojects/<slug>` |
| `recorder`, HTTP and archive code in `ingest/ocaml` | `services/{capture,ingestion}` |
| `fabric/{ocaml,catalog,transition,lean}` | `services/{storage,catalog,ledger,proofs}` |
| `ops/ocaml`, `wiki/server` | `ops/maintenance`, `tools/wiki` |

`ingest/`, `fabric/` and `venue/` retain their runtime paths for Python imports, recorder rollback and source configuration. Changing these requires a separate compatibility check. Revert the layout together with its build definitions if those contracts break.
