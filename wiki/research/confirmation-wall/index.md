# Confirmation Wall & Verified Kernel Subproject (`subprojects/confirmation-wall/`)

This subproject holds the pilot rules, Stage 6 reference proofs, and work toward a second, formally verified execution engine (`Kernel2`). The specification is frozen, the implementation is partial, and Study 2 has no reported result.

## Contents

- [`kernel2/`](../../../subprojects/confirmation-wall/kernel2/): Independent Nix sub-flake (`kernel2/flake.nix`) implementing the second-version trading simulator (discrete-bar and order-book markets) in Lean 4.34.0 + OCaml 5.4.1 with pinned MPFR transcendental math (`exp`/`log`). Run all sub-flake checks via:
  ```bash
  nix flake check --builders '' --cores 6 --max-jobs 2 -L ./subprojects/confirmation-wall/kernel2
  ```
  - **Implemented:** `Ledger.step` and `Ledger.replay` enforce compiled half-open protected-window checks; DSL identifier validation (`[a-z][a-z0-9_]{0,31}` across all 5 sections) passes `identifier_test`; streaming `mm2 finish` uses private spools (40.86 / 40.82 MiB peak resident memory on 245 / 257 MiB state files in 24.15 / 25.46 s); `tickBody` reuses `marksArr` without changing the frozen Lean law statements; and proof/runtime builds are parallelized (`mm2-policy-tests` verifies compiled policy decisions).
  - **Step 5a (items 1–5 built):** `Eval.lean` SWAG+Chan windows and linear `Mach.step`, `MachineCore.lean` `quotes` FIFO and `pending` min-heap. [One-core benchmarks](../../../audit/context/2026-12-14-kernel2-step5a-bench.md) (`b4-local`'s `bin/step5a-bench`): windows 215× faster at 20,000 ticks, pending heap 12×, streaming finish 783 MB → 32 MB. Moving fed states into Lean in `stubs.c` (`finish_last` on `mm2 finish`) cut the 1,048,576-tick max-window peak from 802 MB to **452 MB** (< 600 MB limit; [binding-move note](../../../audit/context/2026-12-14-kernel2-binding-move.md)), and `b4-local` now accepts B4's v2 reference manifest (`mm2-local-tools`). Test 2's first bullet was narrowed by an appended [correction](../../../audit/program/briefs/3-kernel-v2.md#corrections-appended-the-text-above-stands-as-frozen).
  - **Desktop checks (2026-12-15):** [Forced `engine-proofs` rebuild and B4 Part 1 passed](../../../audit/context/2026-12-15-kernel2-desktop-checks.md) (16 laws; 1,425/1,425 non-window streams). Still open: [v2 reference generation and verification](b4-v2-reference.md#desktop-service), then `b4-local` Part 2 on the full corpus. Ledger attempt/result rows are step 9, not 5a.
- [`reference/`](../../../subprojects/confirmation-wall/reference/): Stage 6 Lean 4 reference kernel (`refmm` executable and `Ref` library) and Study 1 formalized theorems ([`Ref/Study1.lean`](../../../subprojects/confirmation-wall/reference/lean/Ref/Study1.lean)), built by the root flake check `lean-proofs`. [B4's v2 reference](b4-v2-reference.md) (stage 6 + MPFR + SWAG/Chan) adds `refmm run-v2`, `.#refmm-mpfr` and the `.#refreplay` harness.
- [`kernel-v1/`](../../../subprojects/confirmation-wall/kernel-v1/): Archived pilot test fixtures. [DSL](dsl.md) · [Canonical semantics](canonical.md) · [Invariants](invariants.md) · [Reference semantics](semantics.md) · [Derived event inputs](derived.md). These v1 specifications moved here from `wiki/systems/` on 2026-12-15 unchanged; source comments still cite them by their old upper-case filenames (`DSL.md`, `SEMANTICS.md` …).

## Working on Kernel2

From the repository root, run the shortest check that covers your change (see [timings and builder setup](../../operations.md#kernel2-checks)):

```sh
nix build --builders '' --no-link ./subprojects/confirmation-wall/kernel2#mm2
nix build --builders '' --no-link ./subprojects/confirmation-wall/kernel2#checks.x86_64-linux.mm2-tests
nix build --builders '' --no-link ./subprojects/confirmation-wall/kernel2#checks.x86_64-linux.mm2-policy-tests
nix build --builders '' --no-link ./subprojects/confirmation-wall/kernel2#checks.x86_64-linux.mm2-style
nix build --builders '' --no-link --print-out-paths ./subprojects/confirmation-wall/kernel2#checks.x86_64-linux.engine-proofs
```

`Engine.lean` is the native entry point; keep proof-only imports under `Engine/Proofs.lean` so native builds do not wait on proofs. `engine-runtime` elaborates the runtime once, `Engine:static` and `Engine:shared` build together, and OCaml edits reuse both Lean branches. Nix verifies the lock digest.

For incremental proof work, enter `nix develop --builders '' ./subprojects/confirmation-wall/kernel2` from the root, then `cd subprojects/confirmation-wall/kernel2/lean` and run `proof-check .`. The default Lake target `proofs` checks the remaining modules as `.olean` artifacts. Single-trace execution witnesses ([`Engine/Witnesses/`](../../../subprojects/confirmation-wall/kernel2/lean/Engine/Witnesses/)) run alongside the universal proofs, and `Engine/Laws.lean` assembles the frozen theorem statements. `proof-check` scans sources for forbidden escape hatches and runs `Axioms.lean` over the full import closure; `proofs.txt` records Lake timings and axiom dependencies; and `engine-proofs-fixtures` checks all 16 theorem names plus valid/invalid test fixtures.

`mm2-policy-tests` (`@policy`) builds an isolated copy with synthetic policy changes to verify the compiled binary decision, not just the JSON parser: releasing a window must change identity without changing the build digest, restoring the policy and adding lock whitespace must recover both, and invalid policies must fail in `Engine/Policy.lean`.

### Local checks

`mm2-local-tools` builds the desktop drivers, checks MPFR linkage, and runs a tiny synthetic reference through copy, build, compression, and checksum checks with no market archive or SSH. For a read-only [reference recovery check](../../operations.md#reference-restore) from the repository root (`sha256sum` and `zstd` on `PATH`):

```sh
nix run --builders '' ./subprojects/confirmation-wall/kernel2#b4-local -- MPFR_DIR OLD_DIR audit/stage6 1
```

The final integer limits replay **per market** (omit it for the full corpus); both `SHA256SUMS` manifests are still verified in full. The synthetic test intentionally truncates one frame (`truncated.zst` diagnostic expected); a decompressor error on a real reference fails the run.

`b4-local` reads the reference's `manifest.json` to choose what step 5a test 1 asks of it. A stage 6 + MPFR manifest (no `machine` field, `data/stage6/c64-reference-mpfr`) is part 1: programs without `sum`/`mean`/`std` must match, and those with a window are counted and left to part 2. A v2 manifest (`machine = "v2"`, written by `refreplay seal` from B4's v2 reference) is part 2: every program must match. The v2 manifest's corpus and market-export hashes must equal `audit/stage6` and both trees' `mk-*.json`. Both manifests pin `OLD_DIR`'s `SHA256SUMS` with `old_reference_sha256`. Pass the sealed v2 tree as `MPFR_DIR`. `mm2-local-tools` runs both modes on a synthetic one-coin market.

For local driver development from the repository root:

```sh
nix develop --builders '' ./subprojects/confirmation-wall/kernel2
K=subprojects/confirmation-wall/kernel2
proof-check "$K/lean"
(cd "$K/lean" && lake build Engine:static)
dune build --root "$K/ocaml" bin/mm2.exe test/{lean_fixture,local_gate,x4_local,x4_reference_local}.exe
T="$K/ocaml/_build/default/test"
"$T/x4_local.exe" --check-linkage
"$T/x4_local.exe" --check-recipe
```

- `"$T/local_gate.exe" speed` runs the two single-core desktop throughput limits; `readings . ARCHIVE NEW_OUTPUT MPFR_DIR OLD_DIR` adds the full suite (requiring eligible pre-window inputs and the root Python ingestion environment). Only a completed run writes `passed`.
- `"$T/x4_reference_local.exe" FROZEN_SOURCE SOURCE_HASH OLD_DIR NEW_DIR` checks a frozen-source MPFR reference build (wrapping `exp`/`log` via Nix's `cc` and rechecking frozen Lean files after linking).
- `"$T/x4_local.exe" --hosts HOST1 HOST2 ABS_INPUT_DIR INPUTS_SHA256 OUT` tests cross-host FMA vs. non-FMA transcript agreement across two x86-64 hosts with identical paths, checking the historical recipe retained at `refs/moneymachine/x4-recipe` (`3d7992e1b1b379458c43a301317b70cf865dc3cc`, failing closed if absent). See [frozen input contract](../../../audit/program/briefs/3-kernel-v2.md).

## Plugging Into the Data Fabric

[`export_kernel2_bar_market`](../../../fabric/adapters/kernel2_pod.py) stages Parquet bars and a candidate market header (`[open, close)` with prices known at close, zero volume as placeholder for missing trade counts). Full A18 event encoding, engine round-trip, funding, listings, and venue fidelity checks are needed before claiming executable replay. See [Kernel2 contract](../../systems/kernel2.md) and [adapter tests](../../../fabric/tests/test_adapters.py).

## Research Record

- [The Confirmation Wall in Agentic Trading Research](../../../subprojects/confirmation-wall/whitepaper.pdf) ([LaTeX](../../../subprojects/confirmation-wall/whitepaper.tex)) — build with `nix build .#whitepaper-confirmation-wall`.
- [Study index](../findings.md) · [System contracts](../../systems/index.md) · [Decisions](../../../audit/decisions.md) · [Criteria](../../../audit/criteria.md).
