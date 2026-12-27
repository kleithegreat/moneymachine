# Architectural Decision Records (ADRs)

ADRs capture architectural choices. For implementation status see the
[architecture](../architecture.md); for the dated decision log see
[`audit/decisions.md`](../../audit/decisions.md), and for how `audit/` is laid out see
its [README](../../audit/README.md).

## Active Index

| ID | Title | Status | Scope |
| --- | --- | --- | --- |
| [0001](0001-unified-data-fabric-pivot.md) | Pivot to Unified Multi-Modal Quantitative Data Fabric | Accepted | Project scope, open hypothesis generation, causal guardrails |
| [0002](0002-polyglot-language-hierarchy.md) | Functional defaults: OCaml, Nix, Lean; Python and shell by exception | Revised | Project-wide |
| [0003](0003-pragmatic-licensing-metadata.md) | Pragmatic `license_class` Metadata Tagging over Runtime Blocks | Accepted | `ingest/terms.py`, `ingest/datalayer.py`, `PodView` |
| [0004](0004-subproject-confirmation-wall.md) | Confirmation Wall (`kernel2`, `reference`, `kernel-v1`) as Plug-In Subproject | Accepted | `subprojects/confirmation-wall/`, `kernel2_pod.py` |
| [0005](0005-ocaml-first-live-ingestion.md) | OCaml-first live ingestion and cluster cutover (`mmrec`, `mmvault`, `mirror`, `mmingest`) | Accepted, partly deployed | `services/capture/`, `services/ingestion/`, `ops/maintenance/mirror.ml`, cluster images |
| [0006](0006-kernel2-mpfr-reference-and-lean-invariants.md) | Kernel2 with a pinned-MPFR reference and Lean invariants | Accepted; implementation partial | `subprojects/confirmation-wall/{kernel2,reference}`, `engine-proofs`, `refreplay` |
| [0007](0007-live-edge-pivot-and-parking.md) | Live edge as goal 1; parking unpursued subprojects | Accepted | Research priorities, `subprojects/` |
| [0008](0008-price-blind-kill-tests-and-embargo.md) | Price-blind, `$0`, pre-registered kill tests; embargo protection | Accepted | Empirical gates, `audit/context/`, forward window `[2026-11-01, 2027-01-31)` |
| [0009](0009-flag-not-kill-terms-and-zero-budget.md) | Flag, don't kill, on terms; `$0` data budget | Accepted | Source and venue audits, spending |
| [0010](0010-three-layer-knowledge-layout.md) | Three-layer knowledge layout (`wiki/`, `audit/` + `audit/archive/`, local `ctx`); model policy | Accepted | `wiki/`, `audit/`, `ops/maintenance/guard.ml`, `mmwiki` |
| [0011](0011-project-layout.md) | Organize research by study | Accepted | Code ownership, build boundaries and historical paths |

## Adding a New ADR

Create `wiki/adrs/NNNN-short-slug.md` with four short sections:
1. **Status & Date** (use `YYYY-MM-DD HH:MM UTC (HH:MM EST/EDT)`)
2. **Context** (what concrete problem or bottleneck motivated the change)
3. **Decision** (exact modules/contracts affected)
4. **Consequences** (what is enabled, what is retired, how to reverse)

Register the new row in this table and log major irreversible/study decisions in [`../../audit/decisions.md`](../../audit/decisions.md).
