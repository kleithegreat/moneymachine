# System contracts

Follow a fact from [capture to decision](../architecture.md).

| Component | Specification |
|---|---|
| Live data | [WebSocket recorder](recorder.md) · [Vault collector](vault.md) · [Polls and coverage](../operations.md#poll-coverage) |
| Historical data | [Book archive](archive.md) · [Derived events (archived v1)](derived.md) |
| Source contracts | [Source manifests](manifests.md) |
| Ingest in OCaml | [Port of the data layer, terms and archive reader](ingest-ocaml.md) |
| Forecasts | [Ledger, clocks, and cross-runtime hashes](ledger.md) |
| Confirmation Wall v1 (archived) | [DSL](DSL.md) · [Canonical form](CANONICAL.md) · [Invariants](INVARIANTS.md) |
| Reference and Kernel2 | [Reference semantics](SEMANTICS.md) · [Kernel2 contract](KERNEL.md) · [Implementation status](../research/confirmation-wall/index.md) |

Old source comments refer to specifications by filename. Use the revision cited by a study when checking a historical claim.
