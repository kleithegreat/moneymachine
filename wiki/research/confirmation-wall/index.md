# Confirmation Wall & Verified Kernel Subproject (`subprojects/confirmation-wall/`)

This project contains the pilot rules, reference proofs and work toward a
second execution engine. The specification is frozen; the implementation is
partial. Study 2 has no reported result.

## Contents

- [`kernel2/`](../../../subprojects/confirmation-wall/kernel2/): Independent Nix sub-flake (`kernel2/flake.nix`) implementing A18 Bar Market verification in Lean 4.34.0 + OCaml 5.4.1 with pinned MPFR transcendental arithmetic (`exp`/`log`). Run its checks via:
  ```bash
  nix flake check --builders '' --cores 6 --max-jobs 2 -L ./subprojects/confirmation-wall/kernel2
  ```
  `Ledger.step` and `Ledger.replay` now check fill and funding times against
  the compiled half-open windows before invoking the ledger. The shared
  attempt/result row half of step 2 test 5 still awaits step 9 persistence.
  Step 5a items 4, 5, and `tickBody` marks reuse (item 2) are integrated with
  the frozen law statements intact (`identifier_test` passing across all 5 sections;
  local streaming `mm2 finish` measured 40.86 MiB / 40.82 MiB peak RSS on
  244.83 MiB / 257.08 MiB state files in 24.15 s / 25.46 s).
- [`reference/`](../../../subprojects/confirmation-wall/reference/): Stage 6 Lean 4 reference kernel (`refmm` executable & `Ref` library) and Study 1 formalized theorems ([`Ref/Study1.lean`](../../../subprojects/confirmation-wall/reference/lean/Ref/Study1.lean)), built by the root flake check `lean-proofs`.
- [`kernel-v1/`](../../../subprojects/confirmation-wall/kernel-v1/): Archived pilot fixtures. [DSL](../../systems/DSL.md) · [Canonical semantics](../../systems/CANONICAL.md) · [Invariants](../../systems/INVARIANTS.md).

## Working on Kernel2

From the repository root, choose the shortest check that exercises the
change. See [timings and builder setup](../../operations.md#kernel2-checks).

```sh
nix build --builders '' --no-link ./subprojects/confirmation-wall/kernel2#mm2
nix build --builders '' --no-link ./subprojects/confirmation-wall/kernel2#checks.x86_64-linux.mm2-tests
nix build --builders '' --no-link ./subprojects/confirmation-wall/kernel2#checks.x86_64-linux.mm2-policy-tests
nix build --builders '' --no-link ./subprojects/confirmation-wall/kernel2#checks.x86_64-linux.mm2-style
nix build --builders '' --no-link --print-out-paths ./subprojects/confirmation-wall/kernel2#checks.x86_64-linux.engine-proofs
```

`Engine.lean` is the native entry point. Its imports determine the
runtime closure; keep proof-only imports under `Engine/Proofs.lean`.
`engine-runtime` elaborates the runtime once. The native branch builds
`Engine:static` and `Engine:shared` together; `mm2-tests` links the archive
and runs the Lean fixtures with the matching oleans and shared library.
An OCaml edit reuses both Lean branches. Nix checks the lock digest.

For incremental proof work, run `nix develop --builders '' ./subprojects/confirmation-wall/kernel2`
from the root, then `cd subprojects/confirmation-wall/kernel2/lean` and
`proof-check .`. The default Lake target `proofs` checks the rest as oleans only. The
[witness modules](../../../subprojects/confirmation-wall/kernel2/lean/Engine/Witnesses/)
run alongside the universal proofs. X1, R1 and S1 inspect a single kernel
evaluation of the same order stream. `Engine/Laws.lean` assembles the
frozen statements. `proof-check` scans the sources and runs `Axioms.lean`
over the full import closure. `proofs.txt` records Lake timings and each
theorem's axiom dependencies. `engine-proofs-fixtures` checks all 16 names,
accepts a clean theorem and checks each invalid fixture's rejection reason.

`mm2-policy-tests` (`@policy`) builds an isolated copy with synthetic policy changes.
It checks the compiled decision, not just the JSON parser. A release
must change identity without changing the build digest. Restoring the
policy and adding whitespace to the lock must recover both; changing
source bytes must change the build. Invalid policies must fail in
`Engine/Policy.lean`. Valid mutations rebuild `Engine:static`; malformed
inputs target `+Engine.Policy` directly. The private writable cache starts
from the sandbox's runtime artifacts. Use the full flake check for acceptance.

### Local checks

`mm2-local-tools` compiles the desktop drivers, checks MPFR linkage and
runs a tiny synthetic reference through the real copy, build, compression
and checksum path. It rejects a bad source pin, reuse of the output
directory and duplicate host names. It uses no market archive or SSH.
For a read-only [reference recovery check](../../operations.md#reference-restore)
from the repository root, with `sha256sum` and `zstd` on `PATH`:

```sh
nix run --builders '' ./subprojects/confirmation-wall/kernel2#b4-local -- MPFR_DIR OLD_DIR audit/stage6 1
```

The last argument limits replay **per market**. Both checksum lists
are still verified in full. Omit the limit for the full corpus. The
synthetic test deliberately truncates one frame: a `truncated.zst`
diagnostic in the Nix fixture is expected. A decompressor error on
an actual reference fails the run.

For development, from the repository root:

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

- `"$T/local_gate.exe" speed` runs the two single-core desktop limits.
  `readings . ARCHIVE NEW_OUTPUT MPFR_DIR OLD_DIR` adds the full suite,
  archive/day, B4 and law checks. It needs eligible pre-window inputs
  and the root Python ingestion environment for the independent parser.
  Only a completed run writes `passed`.
- `"$T/x4_reference_local.exe" FROZEN_SOURCE SOURCE_HASH OLD_DIR NEW_DIR`
  expects an externally certified `SOURCE_SHA256SUMS` and its pinned
  digest. Only listed files are copied. The private build wraps `exp`
  and `log` and uses Nix's `cc` for Lake to link the pinned MPFR/GMP
  against a compatible libc. Frozen Lean files are rechecked after linking.
- `"$T/x4_local.exe" --hosts HOST1 HOST2 ABS_INPUT_DIR INPUTS_SHA256 OUT`
  requires two distinct x86-64 hosts, the first with FMA, and identical
  absolute paths for the executable, engine archive and pinned inputs.
  Use a fresh output directory. The driver checks the historical recipe
  at `3d7992e1b1b379458c43a301317b70cf865dc3cc` (must be available in
  local Git; retained here as `refs/moneymachine/x4-recipe`), not today's
  arithmetic file. A new clone may lack this object; the check fails
  closed in that case. It requires the glibc probe
  to change under `-FMA` while all three engine transcripts match.
  [Frozen input contract](../../../audit/program/briefs/3-kernel-v2.md).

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
