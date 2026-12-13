# Confirmation Wall & Verified Kernel Subproject (`subprojects/confirmation-wall/`)

This project contains the pilot rules, reference proofs and work toward a
second execution engine. The specification is frozen; the implementation is
partial. Study 2 has no reported result.

## Contents

- [`kernel2/`](../../../subprojects/confirmation-wall/kernel2/): Independent Nix sub-flake (`kernel2/flake.nix`) implementing A18 Bar Market verification in Lean 4.34.0 + OCaml 5.4.1 with pinned MPFR transcendental arithmetic (`exp`/`log`). Run its checks via:
  ```bash
  nix flake check -L ./subprojects/confirmation-wall/kernel2
  ```
  `Ledger.step` and `Ledger.replay` now check fill and funding times against
  the compiled half-open windows before invoking the ledger. The shared
  attempt/result row half of step 2 test 5 still awaits step 9 persistence.
- [`reference/`](../../../subprojects/confirmation-wall/reference/): Stage 6 Lean 4 reference kernel (`refmm` executable & `Ref` library) and Study 1 formalized theorems ([`Ref/Study1.lean`](../../../subprojects/confirmation-wall/reference/lean/Ref/Study1.lean)), built by the root flake check `lean-proofs`.
- [`kernel-v1/`](../../../subprojects/confirmation-wall/kernel-v1/): Archived pilot fixtures. [DSL](../../systems/DSL.md) · [Canonical semantics](../../systems/CANONICAL.md) · [Invariants](../../systems/INVARIANTS.md).

## Plugging Into the Data Fabric

[`export_kernel2_bar_market`](../../../fabric/adapters/kernel2_pod.py) stages
Parquet and a candidate header. A16 uses `[open, close)` with prices known
by close. Zero volume is a placeholder for unavailable trade quantities.
An A18 event encoder, engine round trip, funding, listings and venue fidelity
checks are needed before claiming executable replay. See the
[specification](../../systems/KERNEL.md) and [adapter tests](../../../fabric/tests/test_adapters.py).

## Research Record

- [The Confirmation Wall in Agentic Trading Research](../../../subprojects/confirmation-wall/whitepaper.pdf) ([LaTeX](../../../subprojects/confirmation-wall/whitepaper.tex)).
  Build from the repository root with `nix build .#whitepaper-confirmation-wall`.
- [Study index](../findings.md) · [System contracts](../../systems/index.md)
- Append-only audit trail: [decisions](../../../audit/decisions.md) · [criteria](../../../audit/criteria.md)
