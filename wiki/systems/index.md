# System contracts

Follow a fact from [capture to decision](../architecture.md). File names here are lowercase kebab-case.

| Component | Specification |
|---|---|
| Live data | [WebSocket recorder](recorder.md) · [Vault collector](vault.md) · [Polls and coverage](../operations.md#poll-coverage) |
| Historical data | [Book archive](archive.md) |
| Research reserves | [Wikimedia attention density falsifier (22E)](wiki-attention.md) |
| Closed-end fund tenders (24C) | [Offer counter, payoff model and desktop commands](tender-feasibility.md) |
| Research reserves | [Dividend plan share sources (27G)](dividend-plans.md) |
| Leveraged-ETF reset (F3) | [Selectors, synthetic market and feasibility](f3-selectors.md) |
| Leveraged-ETF reset (F3) | [Does ETF turnover measure creations?](f3-flow-proxy.md) |
| Preferred stock (24B) | [Dated ledger and eligibility count](preferred-eligibility.md) |
| Source contracts | [Source manifests](manifests.md) |
| Ingest in OCaml | [Port of the data layer, terms and archive reader](ingest-ocaml.md) · [13F ingest at scale](thirteenf-scale.md) · [13F reconciliation and harness](thirteenf-harness.md) · [The summer 2025 13F gap](thirteenf-summer-gap.md) · [13F recipe rebuilt](thirteenf-rebuild.md) · [13F acceptance and receipt clocks](thirteenf-clocks.md) · [13F effective sample size](../research/thirteenf-effective-sample.md) |
| Fund holdings | [N-PORT ledger as of any date](nport-ledger.md) |
| Adversarial tests | [Generated pod fixtures](adversarial-fixtures.md) |
| Red team | [Wave 23 leakage, calibration and performance attacks](red-team-w23.md) |
| Waves 23–25 | [Handoff: merge order, desktop commands, ranked decisions](w25-handoff.md) |
| Waves 26–27 | [Handoff: revisions, desktop commands, decisions](w27-handoff.md) · [Feasibility and power across families](feasibility.md) |
| Forecasts | [Ledger, clocks, and cross-runtime hashes](ledger.md) |
| Historical IBIT (H-1) | [Desktop source-only handoff](ibit-handoff.md) |
| Historical IBIT (H-1) | [Offline rehearsal and verdict precedence](ibit-rehearsal.md) |
| Historical IBIT (H-1) | [Offline SIP quote adapter](ibit-sip.md) |
| Historical IBIT (H-1) | [What a historical quote can prove about time](ibit-sip-evidence.md) |
| Historical IBIT (H-1) | [Freeze, target join and verdict](ibit-target-join.md) |
| Historical IBIT (H-1) | [Matching bias and sensitivity of a finished study](h1-diagnostics.md) |
| Historical IBIT (H-1) | [Behaviour across dates and open questions](ibit-multi-day.md) |
| Historical IBIT (H-1) | [Witness memory](ibit-witness-memory.md) |
| Kernel2 | [Kernel2 contract (A17–A19)](kernel2.md) · A1–A16 in part A of [`audit/program/kernel-v2.md`](../../audit/program/kernel-v2.md) · [Implementation status](../research/confirmation-wall/index.md) · [ADR 0006](../adrs/0006-kernel2-mpfr-reference-and-lean-invariants.md) |
| Confirmation Wall v1 (archived) | Moved to the [Confirmation Wall project](../research/confirmation-wall/index.md): [DSL](../research/confirmation-wall/dsl.md) · [Canonical form](../research/confirmation-wall/canonical.md) · [Invariants](../research/confirmation-wall/invariants.md) · [Reference semantics](../research/confirmation-wall/semantics.md) · [Derived events](../research/confirmation-wall/derived.md) |

Old source comments cite specifications by their former filenames: `KERNEL.md` is [kernel2.md](kernel2.md); `DSL.md`, `CANONICAL.md`, `INVARIANTS.md`, `SEMANTICS.md` (also `reference/SEMANTICS.md`, `kernel/CANONICAL.md`) and `derived.md` are the lowercase files under [`research/confirmation-wall/`](../research/confirmation-wall/index.md). The moves on 2026-12-15 changed no text. To check a historical claim, use the revision the study cites.
