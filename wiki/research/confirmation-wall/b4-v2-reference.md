# B4's version-2 reference and its replay harness

Kernel2 step 5a test 1 ([brief](../../../audit/program/briefs/3-kernel-v2.md), §5a) judges the full frozen C6.4 corpus against **B4's v2 reference**: stage 6's evaluator with MPFR's correctly rounded `exp`/`log` and A17's SWAG + Chan `sum`/`mean`/`std`, whose window code is written without reading Kernel2's `Eval.lean`. This page covers the pieces in [`reference/`](../../../subprojects/confirmation-wall/reference/) that build and store that reference. The real corpus replay runs on the desktop; Nix checks use synthetic vectors only.

## Pieces

- **Windows:** [`Ref/SwagV2.lean`](../../../subprojects/confirmation-wall/reference/lean/Ref/SwagV2.lean), from `KERNEL.md` A17 alone (now [`wiki/systems/kernel2.md`](../../systems/kernel2.md)) (`refmm swag-v2-check`).
- **Machine:** [`Ref/MachineV2.lean`](../../../subprojects/confirmation-wall/reference/lean/Ref/MachineV2.lean) runs stage 6's frozen `tickNode` with each SWAG node's stage-6 window removed, then pushes the node's value into its SWAG queue. `tickV2_eq_tick` and `initV2_eq_init` prove that a program without `sum`/`mean`/`std` ticks exactly as stage 6.
- **Loop:** [`Ref/SimV2.lean`](../../../subprojects/confirmation-wall/reference/lean/Ref/SimV2.lean) copies `Ctx.step`, threading the queues beside `SState` and changing only item 8. A test checks the textual difference. `refmm run-v2` writes the same `.json`/`.bin` format as `refmm run`.
- **MPFR:** [`c/ref_mpfr.c`](../../../subprojects/confirmation-wall/reference/c/ref_mpfr.c) is the reference's own binding (exponent range `[-1073, 1024]`, `mpfr_subnormalize`, canonical qNaN). `.#refmm-mpfr` links it with `-Wl,--wrap=exp -Wl,--wrap=log` (the same method as the stored v1 MPFR reference), so its `run` is stage 6 + MPFR and its `run-v2` is B4's v2 reference. `refmm exp-log` prints which `exp`/`log` a binary links.
- **Harness:** `.#refreplay` ([`replay/`](../../../subprojects/confirmation-wall/reference/replay/)) has `run`, `seal` and `verify` commands. `.#checks.x86_64-linux.refreplay-tests` runs them on a synthetic three-coin market.

## Desktop service

On 2026-12-15 at 16:53 UTC (11:53 EST) the desktop switched from the single-worker run to six low-priority shards. **v2 names the reference used to test Kernel2.** The transient user service runs independently of the chat and login session. It does not restart on failure or reboot.

```sh
systemctl --user status mm-kernel2-v2-refreplay.service
tail -n 30 /mnt/shared/c64-reference-v2.log
find /mnt/shared/c64-reference-v2-shards/s*/out -name '*.json.zst' | wc -l
```

Count verdicts during generation only. The log can be quiet until a shard finishes. After all six succeed, `/mnt/shared/run-kernel2-v2-refreplay.sh` merges `s0`–`s5` for `N1`–`N3` into `/mnt/shared/c64-reference-v2`, removes the shard tree, seals the reference and runs both `verify` commands below. **Do not relaunch the script to check or resume it:** it deletes both output trees on startup. If interrupted, inspect the log and preserve partial outputs first.

**Completion:** look for the sealed `SHA256SUMS` hash, both comparison summaries and the final `=== DONE:` line in the log. Record the hash and results in [decisions](../../../audit/decisions.md). This verifies the reference only. Next run [Kernel2 Part 2](index.md#local-checks) from the repository root with `sha256sum` and `zstd` on `PATH`, without a per-market limit:

```sh
nix run --builders '' ./subprojects/confirmation-wall/kernel2#b4-local -- /mnt/shared/c64-reference-v2 data/stage6/c64-reference audit/stage6
```

Require bit-identical results across all 3,120 streams. Keep `audit/stage6` in place for the run and follow the [restore and retention checks](../../operations.md#reference-restore) before cleanup.

## Desktop procedure

Run from the repository root with `zstd` on `PATH`. `MPFR` is `data/stage6/c64-reference-mpfr` (or its restore copy), and its `out/<market>/mk-*.json` files are the market exports. `OLD` is stage 6's stored glibc reference, `data/stage6/c64-reference`.

```sh
REFMM=$(nix build --builders '' --no-link --print-out-paths .#refmm-mpfr)
nix run --builders '' .#refreplay -- run "$REFMM" audit/stage6 MPFR/out OLD NEW    # one host; seals NEW
# several hosts: `run ... OLD NEW k n` for each shard k of n, merge the NEW trees, then:
nix run --builders '' .#refreplay -- seal "$REFMM" audit/stage6 MPFR/out OLD NEW
nix run --builders '' .#refreplay -- verify NEW MPFR audit/stage6                    # part 1: plain items identical
nix run --builders '' .#refreplay -- verify NEW OLD audit/stage6 counts-only         # diff counts vs stage 6's glibc streams
```

`run` refuses a refmm whose `numeric-policy` is not `mpfr-binary64` and an `audit/stage6` corpus whose hash does not match its manifest. `seal` requires every `(market, item)` verdict, then writes `manifest.json` and `SHA256SUMS`. The manifest records the refmm, source, corpus and market-export hashes, and `old_reference_sha256`: the hash of `OLD/SHA256SUMS`, which Kernel2's `b4_local` uses to pin stage 6's stored streams. It prints the hash of `SHA256SUMS` for [decisions](../../../audit/decisions.md). `verify` re-hashes both trees, requires identical market exports, and fails if any program without `sum`/`mean`/`std` differs. Programs with those windows are only counted. Plan disk space before running: the v1 MPFR reference takes 24 GB.

## Limits

- `run-v2`'s `.bin` streams follow stage 6's tick schedule and format. [`b4_local`](../../../subprojects/confirmation-wall/kernel2/ocaml/test/b4_local.ml) accepts `machine = "v2"` and checks the old reference, corpus and market-export hashes. The stage 6 + MPFR manifest alone cannot test the new windows.
- The MPFR check pins eight exp arguments where glibc misrounds. Each expected result was checked against exp computed to 80 digits and rounded once. In a sample of 500,000 exp and 500,000 log arguments, glibc and MPFR disagreed at 400 exp arguments and no log argument, and MPFR's result was the nearest at all 400. The binding has not been checked against CORE-MATH's hardest cases.
