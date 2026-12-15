# ADR-0006: Kernel2 with a Pinned-MPFR Reference and Lean Invariants

- **Status:** Accepted at the Project Reset, 2026-11-25 18:18 UTC (13:18 EST). The specification is frozen. The implementation is partial (steps 0–5a built).

## Context

Stage 6's evaluator used glibc `exp`/`log`, which mis-round 57,262 stream items against MPFR. Its running-subtraction window sums drift (decision log, 2026-11-20). A second engine needs a contract that an independent implementer can reproduce to the bit, and a reference that does not share its code.

## Decision

1. **Specification:** [Kernel2 contract](../systems/kernel2.md) (A17 program, A18 market, A19 rows), continuing A1–A16 in part A of [`audit/program/kernel-v2.md`](../../audit/program/kernel-v2.md). Frozen under Kernel Round 20 and the honest-but-buggy threat model. Changes go in as dated appends to [`audit/program/`](../../audit/program/).
2. **Engine:** `subprojects/confirmation-wall/kernel2/` is its own Nix sub-flake. It pins Lean 4.34.0, OCaml 5.4.1 and `pkgs.mpfr`. Windowed `sum`/`mean`/`std` use SWAG with Chan's variance formula.
3. **Invariants in Lean:** the 16 law statements in `Engine/Laws.lean` are frozen. `engine-proofs` must prove them with only `propext`, `Classical.choice` and `Quot.sound`.
4. **Independent reference:** [B4's v2 reference](../research/confirmation-wall/b4-v2-reference.md) is stage 6 plus MPFR `exp`/`log` plus a SWAG/Chan window written from A17 alone (`Ref/SwagV2.lean`, `.#refmm-mpfr`, `.#refreplay`). `b4-local` judges Kernel2 against it stream by stream.

## Consequences

- Desktop status, 2026-12-15: `engine-proofs` 16/16. `b4-local` part 1 matched 1,425/1,425 non-window streams bit for bit. `refreplay run` for the 1,695 window streams is still generating; [`audit/stage6/`](../../audit/stage6/) stays in place until `refreplay verify` finishes ([audit README](../../audit/README.md)).
- Study 2 has no reported result. Do not cite Kernel2 as verified execution until the step 5a test 1 corpus replay passes.
- **Reverse:** supersede with a new ADR. The frozen specification and laws change only through dated appends.
