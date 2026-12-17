# B4's version-2 reference and its replay harness

Kernel2 step 5a test 1 ([brief](../../../audit/program/briefs/3-kernel-v2.md), §5a) judges the full frozen C6.4 corpus against **B4's v2 reference**: stage 6's evaluator with MPFR's correctly rounded `exp`/`log` and A17's SWAG + Chan `sum`/`mean`/`std`, whose window code is written without reading Kernel2's `Eval.lean`. This page covers the pieces in [`reference/`](../../../subprojects/confirmation-wall/reference/) that build and store that reference. The real corpus replay runs on the desktop; Nix checks use synthetic vectors only.

## Pieces

- **Windows:** [`Ref/SwagV2.lean`](../../../subprojects/confirmation-wall/reference/lean/Ref/SwagV2.lean), from `KERNEL.md` A17 alone (now [`wiki/systems/kernel2.md`](../../systems/kernel2.md)) (`refmm swag-v2-check`).
- **Machine:** [`Ref/MachineV2.lean`](../../../subprojects/confirmation-wall/reference/lean/Ref/MachineV2.lean) runs stage 6's frozen `tickNode` with each SWAG node's stage-6 window removed, then pushes the node's value into its SWAG queue. `tickV2_eq_tick` and `initV2_eq_init` prove that a program without `sum`/`mean`/`std` ticks exactly as stage 6.
- **Loop:** [`Ref/SimV2.lean`](../../../subprojects/confirmation-wall/reference/lean/Ref/SimV2.lean) copies `Ctx.step`, threading the queues beside `SState` and changing only item 8. A test checks the textual difference. `refmm run-v2` writes the same `.json`/`.bin` format as `refmm run`.
- **MPFR:** [`c/ref_mpfr.c`](../../../subprojects/confirmation-wall/reference/c/ref_mpfr.c) is the reference's own binding (exponent range `[-1073, 1024]`, `mpfr_subnormalize`, canonical qNaN). `.#refmm-mpfr` links it with `-Wl,--wrap=exp -Wl,--wrap=log` (the same method as the stored v1 MPFR reference), so its `run` is stage 6 + MPFR and its `run-v2` is B4's v2 reference. `refmm exp-log` prints which `exp`/`log` a binary links.
- **Harness:** `.#refreplay` ([`replay/`](../../../subprojects/confirmation-wall/reference/replay/)) has `run`, `seal` and `verify` commands. `.#checks.x86_64-linux.refreplay-tests` runs them on a synthetic three-coin market.

## Desktop service

On 2026-12-15 the six-shard generator finished at 19:35 UTC (14:35 EST). `/mnt/shared/moneymachine/run-records/c64-reference-v2.log` records the seal (`SHA256SUMS` digest `7ca9ed5ba5e726d76331f196d8212c53be5a232289f7ebcd04551a3cfbf1a75d`), both comparisons and `DONE`. All 1,425 non-window streams matched the MPFR reference. The other differences are diagnostic (see [decisions](../../../audit/decisions.md)). **Do not relaunch `run-kernel2-v2-refreplay.sh` in `run-records/`: it deletes output trees at the old paths on startup.**

**[Kernel2 Part 2 passed](../../../audit/context/2026-12-15-wave18-local.md#kernel2-part-2-result)** on 2026-12-15, 21:21–22:25 UTC (16:21–17:25 EST). All six services exited successfully with empty stderr. All 3,120 streams matched v2 bit for bit over 41,174,640 ticks, with no refusals or deferrals. Inspect the logs and, while retained, transient user services:

```sh
systemctl --user show 'mm-b4-part2-w17-*.service' -p Id -p SubState -p Result -p ExecMainStatus
grep -hE '^(b4 against|stage6-vs-)' /mnt/shared/moneymachine/run-records/mm-b4-part2-O3xmjMjw/*.out
wc -c /mnt/shared/moneymachine/run-records/mm-b4-part2-O3xmjMjw/*.err
```

Shards 0–5 matched 522, 522, 519, 519, 519, 519 streams respectively. Each run appended `100000 k 6` to the arguments below: the required numeric limit exceeds the 1,040 items in each market, and each market is split by zero-based position modulo six. To reproduce [Part 2](index.md#local-checks), [restore the archived reference](../../operations.md#reference-restore), substitute its path for `data/stage6/c64-reference` below and put `sha256sum` and `zstd` on `PATH`:

```sh
nix run --builders '' ./subprojects/confirmation-wall/kernel2#b4-local -- /mnt/shared/moneymachine/c64-reference-v2 data/stage6/c64-reference audit/stage6
```

Require bit-identical results across all 3,120 streams. Keep `audit/stage6` in place for the run.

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
