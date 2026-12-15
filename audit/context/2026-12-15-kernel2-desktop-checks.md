# Kernel2 · desktop verification and read-only B4 part 1

2026-12-15 04:39–05:40 UTC (2026-12-14 23:39–00:40 EST), Claude Opus 5.5 (high) in worktree `w12-kernel2-desktop`, base `bbdbd4c7`
(kernel2 tree `0bff1903`). Desktop `i5-11400` (6c/12t), 15.5 GiB RAM, Nix 2.35.6, shared with four
other workers (one was compiling CUDA; load average reached 10.5). Every Nix build used
`--builders '' --cores 3 --max-jobs 1`. Inputs were synthetic only: the frozen C6.4 references are
synthetic, and no `data/holdout/`, `~/embargo/` or forward-window `[2026-11-01, 2027-01-31)` data was read.
`Engine/Laws.lean` (`5e663d97…`) and `kernel2/flake.lock` (`415c302c…`) are unchanged.

## 1. Nix checks

From the worktree root, one target at a time
(`nix build --builders '' --cores 3 --max-jobs 1 --no-link --print-out-paths -L ./subprojects/confirmation-wall/kernel2#<target>`):

| Target | Result | Wall | Built here? | Output |
|---|---|---|---|---|
| `.#mm2` | pass | 3.4 s | yes (`a0gnjjww…-mm2-0.drv`; Lean static engine from store) | `p7s3pjwv…-mm2-0` |
| `checks…mm2-tests` | pass | 18.7 s | yes | `wz66gf04…-mm2-tests-0` |
| `checks…mm2-policy-tests` | pass | 28.8 s | yes | `sbnvrb42…-mm2-policy-tests-0` |
| `checks…mm2-style` | pass | 2.7 s | yes | `2zrsfqgc…-mm2-style-0` |
| `checks…mm2-local-tools` | pass | 13.3 s | yes (`bpx2mb06…`) | `rnblfjqn…-mm2-local-tools-0` |
| `checks…engine-proofs` | pass | 0.4 s | no: store hit | `w6phxaz8…-engine-proofs-0` |
| `checks…engine-proofs-fixtures` | pass | 0.4 s | no: store hit | `zrgfwp8k…-engine-proofs-fixtures` |

Since both proof targets were store hits, they were forced to run again on this desktop:

- `nix build --rebuild --keep-failed … #checks.x86_64-linux.engine-proofs`: `proof-check` passed
  (buildPhase 1 min 39 s, then 1 min 35 s on a second run; peak 87 Lake jobs, `Build completed
  successfully`). Nix then reports `may not be deterministic` because `proofs.txt` records Lake
  timings; this is expected and not a defect. The rebuilt `proofs.txt` (kept as
  `w6phxaz8…-engine-proofs-0.check/proofs.txt`, sha256 `2a5c5cdd…`; stored output `2bd95e1a…`)
  has the same lines as the stored one after removing the `✔ … (time)` progress lines and sorting.
- Every one of the **16 frozen laws** (`X2 C1 C2 X3_readBits X3_onGrid L2_checker L2_units
  L3_rewrite L5_binding N1_renaming L1a X1 R1 S1 X4 X5`) prints exactly
  `[propext, Classical.choice, Quot.sound]`. All 4,122 `Engine` constant lines rest on subsets of the
  three allowed axioms (1,526 `[]`, 752 `[propext]`, 525 `[propext, Quot.sound]`, 2 `[Quot.sound]`,
  1,317 all three); `proof-check` printed no `FAIL`.
- The five fixtures were rebuilt with `nix build --rebuild "/nix/store/<drv>^*"`: Clean 7.1 s,
  NativeDecide 21.7 s, Sorry 4.0 s, Axiom 0.6 s, BadImplementedBy 0.9 s, all reproducing their
  outputs. `engine-proofs-fixtures` was then rebuilt: the 16 law names `grep` correctly.

`nix run --builders '' --cores 3 --max-jobs 1 .#guard -- check`: exit 0.

## 2. Read-only B4 part 1

`b4-local` from the `mm2-local-tools` output above (`bin/b4-local` sha256 `9d5ae609…`), run from the
worktree root with `TMPDIR` in the job's scratch directory, as three shards in parallel
(`R=/home/kevin/repos/moneymachine/data/stage6`, `k` = 0, 1, 2):

```sh
ionice -c 3 nice -n 15 /nix/store/rnblfjqndp72blzyc4rlqvazg7jphm32-mm2-local-tools-0/bin/b4-local \
  "$R/c64-reference-mpfr" "$R/c64-reference" audit/stage6 100000 "$k" 3
```

A shard needs a numeric `LIMIT`. `100000` is larger than any market's item count, so it takes the
full corpus. Provenance checked by each shard before replay: both full `SHA256SUMS` verified
(MPFR `975cfa6f…`, old `1d5456ed…`, equal to the manifest's `old_reference_sha256`). The manifest
(`35d8f19b…`, no `machine` field, so part 1) carries the oracle stub `761f29dc…`, which equals
`ocaml/test/x4_mpfr_stubs.c`. The corpus is `93ae6d8b…`, matching `c64-manifest.json`. Hashing took about 2.5 min.

| Shard | Bit-identical streams | Ticks | Refused alike | Left to v2 (`sum`/`mean`/`std`) | Old-vs-MPFR items differing | Old exp/log args ≠ MPFR | Wall | Peak RSS |
|---|---|---|---|---|---|---|---|---|
| 0 | 471 | 6,215,787 | 0 | 570 | 7,542 | 2,199 (all `exp`) | 51 min 20 s | 344 MiB |
| 1 | 468 | 6,176,196 | 0 | 573 | 11,329 | 2,934 (all `exp`) | 48 min 56 s | 387 MiB |
| 2 | 486 | 6,413,742 | 0 | 552 | 8,275 | 2,779 (all `exp`) | 53 min 16 s | 389 MiB |
| **All** | **1,425** | **18,805,725** | **0** | **1,695** | **27,146** | **7,912** | 04:45:05–05:38:22 UTC (23:45:05–00:38:22 EST) | |

All three exited 0 with empty stderr, so there were no decoder diagnostics. 1,425 + 1,695 = 3,120 = 3 markets × 1,040 items, which
matches the corpus: 475 programs per market without a window, 565 with one. **Part 1 passes: every
non-window program is bit-identical to stage 6 + MPFR, and none was refused.** The 1,695
window programs are only counted. They wait for part 2 against a sealed v2 reference. Old glibc
streams differ from MPFR at 27,146 items in non-window programs. Every old transcendental argument
whose glibc result differs from MPFR's is an `exp`, none a `log`, consistent with the
[v2 reference notes](../../wiki/research/confirmation-wall/b4-v2-reference.md#limits). The
shard stdout hashes are `fabd0ba5…`, `ba0365ef…` and `5478379a…`; those logs stay in job scratch and are not committed.

The references were left untouched. Before and after, a sorted `find -printf '%p %s %T@ %m'` listing hashes
to `80f3fab6…` (old) and `12ef2d54…` (MPFR), the `SHA256SUMS` and `manifest.json` hashes are equal,
and `find -newer` found no file changed under `data/stage6` during the run.

## 3. Disk and v2 sealing gate

`df -B1` at 05:38 UTC (00:38 EST), after the replay:

| Filesystem | Size | Available | Free | Free after a 25.32 GB v2 tree |
|---|---|---|---|---|
| `/` (`nvme0n1p4`, holds `data/stage6`) | 491,109,457,920 | 94,086,152,192 (87.6 GiB) | 19.16% | **14.00%** |
| `/mnt/shared` (`sda3`, HDD) | 315,916,484,608 | 204,555,157,504 (190.5 GiB) | 64.75% | 56.74% |

`/` was at 20.42% free (100,286,160,896 bytes) at 04:39 UTC (23:39 EST), and other workers' builds kept consuming
it. The v1 MPFR tree measures 25,319,456,523 bytes (`du -sb`), so a v2 tree of the same shape is
assumed to need that much. `/` is already below the 25% floor. **No v2 tree was generated, and v2
sealing stays gated.** `/mnt/shared` has room, but placing the tree there, beside the
only restore copies, is a coordinator decision. The decision also has to budget several hours of
`refreplay run` CPU, which this shared session did not have. The decision's `SHA256SUMS` hash belongs in
`audit/decisions.md`, which this worker does not own.

## 4. Bugs

None found in `kernel2/`, so no code changed. Two observations are not defects:
`engine-proofs` cannot pass `--rebuild` because `proofs.txt` keeps Lake timings by design, and
`b4-local`'s sharded form needs an explicit numeric `LIMIT`, as its usage line says.
