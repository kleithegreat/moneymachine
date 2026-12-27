# System contracts

Follow a fact from [capture to decision](../architecture.md). For what to work on, see the [research agenda](../research/agenda.md). Commands here describe software behavior; check the [current scope](../progress.md) before using real inputs.

## Capture and storage

| Component | Specification |
|---|---|
| Live data | [WebSocket recorder](recorder.md) · [Vault collector](vault.md) · [Polls and coverage](../operations.md#poll-coverage) |
| Historical data | [Book archive](archive.md) |
| Source contracts | [Source manifests](manifests.md) |
| Ingest in OCaml | [Data layer, terms and archive reader](ingest-ocaml.md) |
| Forecasts | [Ledger, clocks, and cross-runtime hashes](ledger.md) |

## Research tools

| Question | Specification |
|---|---|
| Tender offers | [Filing reader, offer counter and payoff model](tender-feasibility.md) |
| Leveraged-ETF reset | [Selectors and synthetic market](f3-selectors.md) · [Does ETF turnover measure creations?](f3-flow-proxy.md) |
| Fund holdings | [N-PORT ledger as of any date](nport-ledger.md) |
| 13F disclosures | [Ingest at scale](thirteenf-scale.md) · [Acceptance and receipt clocks](thirteenf-clocks.md) · [Reconciliation and harness](thirteenf-harness.md) |
| 13F replication | [Summer 2025 gap](thirteenf-summer-gap.md) · [Rebuilt recipe](thirteenf-rebuild.md) · [Effective sample size](../research/thirteenf-effective-sample.md) |
| Other studies | [Preferred stock eligibility](preferred-eligibility.md) · [Dividend plan share sources](dividend-plans.md) · [Wikimedia attention](wiki-attention.md) |
| Study design | [Feasibility and power across families](feasibility.md) |
| Adversarial tests | [Generated pod fixtures](adversarial-fixtures.md) |
| Historical IBIT source | [Source-only handoff](ibit-handoff.md) · [Witness memory](ibit-witness-memory.md) · [Rehearsal and verdict precedence](ibit-rehearsal.md) |
| Historical IBIT quotes | [SIP adapter](ibit-sip.md) · [Timestamp evidence](ibit-sip-evidence.md) · [Freeze and target join](ibit-target-join.md) |
| Historical IBIT diagnostics | [Matching bias and sensitivity](h1-diagnostics.md) · [Behaviour across dates](ibit-multi-day.md) |

## Simulation

| Version | Specification |
|---|---|
| Kernel2 | [Kernel2 contract (A17–A19)](kernel2.md) · A1–A16 in part A of [`audit/program/kernel-v2.md`](../../audit/program/kernel-v2.md) · [Implementation status](../research/confirmation-wall/index.md) · [ADR 0006](../adrs/0006-kernel2-mpfr-reference-and-lean-invariants.md) |
| Confirmation Wall v1 (archived) | Moved to the [Confirmation Wall project](../research/confirmation-wall/index.md): [DSL](../research/confirmation-wall/dsl.md) · [Canonical form](../research/confirmation-wall/canonical.md) · [Invariants](../research/confirmation-wall/invariants.md) · [Reference semantics](../research/confirmation-wall/semantics.md) · [Derived events](../research/confirmation-wall/derived.md) |

## Earlier reviews

[Leakage, calibration and performance tests](red-team-w23.md) · [Waves 23–25](w25-handoff.md) · [Waves 26–27](w27-handoff.md). To check a historical claim, use the revision the study cites.

Old source comments cite `KERNEL.md` for [kernel2.md](kernel2.md). Earlier uppercase v1 filenames, including `reference/SEMANTICS.md` and `kernel/CANONICAL.md`, now have lowercase counterparts in the [Confirmation Wall project](../research/confirmation-wall/index.md).
