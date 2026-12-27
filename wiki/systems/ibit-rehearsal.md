# Historical IBIT offline rehearsal (H-1 verdict precedence)

`ibit_rehearsal` runs the historical IBIT experiment (H-1) end to end on planted synthetic fixtures: a planted quote feed through `Ibit_quotes` labels, `Ibit_support` and `Ibit_infer` support gates, Gate 2 point tests, the falsifiers, Gate 4 lower bounds and placebos, an `Ibit_manifest` freeze and, in two cases, a real `Ibit_handoff` source run. It then applies the verdict precedence in `Ibit_verdict`. It reads no market data. **No verdict it prints is evidence about any market.** A second program, [below](#from-exchange-archives-to-a-verdict), starts from synthetic exchange archives instead. The code is in [`subprojects/bitcoin-ibit/ibit_rehearsal/`](../../subprojects/bitcoin-ibit/ibit_rehearsal/ibit_rehearsal.mli). The governing text is the [parent specification](../../audit/context/2026-12-15-astra-p2-hl-ibit-bip.md), §§11–12, with the overnight directive's order:

1. Invalid machinery, unresolved rights, inadequate coverage or support → HOLD, before any economic judgment.
2. Adequately measured nonpositive required economics, or a failed required falsifier → ARCHIVE KILL.
3. Positive points but insufficient inference → INCONCLUSIVE HOLD.
4. Every required pass → ARCHIVE PASS, for independent review only.

## How the precedence is enforced

`Ibit_verdict` takes five lazy tiers (machinery, support, economics, falsifiers, inference) and forces them in that order, stopping at the first that decides. A HOLD therefore never computes, and never reports, an economic judgment, and a KILL never runs the placebos. Each tier must report exactly its registered findings: a missing, repeated, misfiled or unknown finding is itself a machinery HOLD. A quantity that could not be measured is machinery whatever tier asked for it: `Unmeasurable` anywhere is a HOLD, never a KILL. Placebos with fewer than the registered 9,999 draws are unmeasurable for the same reason.

When a scenario is held before the economics tier, the report forces that tier separately and prints it under `economics_diagnostic_not_judged`, with the exchange-time proxy mean as a second diagnostic. That keeps machinery failures and economic evidence visibly apart: `null_and_source_hold` has nonpositive diagnostics and is still a HOLD, and `delayed` and `sparse` have positive diagnostics and are still HOLDs.

## Planted cases

| Scenario | Plant | Verdict | Decided by |
| --- | --- | --- | --- |
| positive | S +30 bp, controls +10, sell 0, noise 25 | ARCHIVE PASS | every finding |
| null | no move | ARCHIVE KILL | net S ≈ −6.2 bp (cost floor) |
| wrong_sign | sell shocks +35 > S +30 | ARCHIVE KILL | buy minus sell point |
| delayed | every quote available 3 s late | HOLD | coverage, clock pool |
| sparse | one weekday in four | HOLD | support dates, N_eff |
| concentrated | S +5 plus +80 in one slow week | ARCHIVE KILL | net S without best week |
| stale | every eighth S exit has no fresh quote | HOLD | coverage, open exits |
| confounded | B0 controls +32 > S +30 | ARCHIVE KILL | S−B0 |
| weak | S +9, controls +6, sell +4, noise 20 | INCONCLUSIVE HOLD | lower bounds, structural placebo |
| fast_decay | S +40 priced within 1.5 s | ARCHIVE KILL | gross and net at the +2 s entry |
| source_hold | handoff over one empty archive day | HOLD | source stage |
| rights_unresolved | rights flag unset | HOLD | rights |
| mutated_after_freeze | one S decision moved after freeze | HOLD | freeze |
| null_and_source_hold | null plus source HOLD | HOLD | source stage (KILL masked) |

Noise is a deterministic SHA-256 draw, antithetic within each era so planted means are exact apart from price rounding. Every session is in EDT; decisions sit in the AM block with distinct second offsets, and quotes are placed 200 ms before each mark. The thresholds are the registered ones in `Ibit_infer` and `Ibit_support`; the rehearsal changes none.

## From exchange archives to a verdict

`ibit_archive_rehearsal` starts from raw exchange records instead of a planted design. [`Ibit_market`](../../subprojects/bitcoin-ibit/ibit_market/ibit_market.mli) invents a market: a Bitcoin price, small takers, large one-sided orders, a five-level book that sometimes stays thin afterwards, and an IBIT quote path. Its code refers to no trigger, control or threshold, but its default sizes were chosen to be easy to detect: orders of $3.2M to $7M against the $3M trigger, a thin book at 0.2 to 0.65 of normal depth against the 0.80 rule, and an IBIT drift that starts 10 s after the order and lasts the 12-minute horizon. Everything after that comes from the production modules: witness, replay, admission, matching, support, [freeze, join and judge](ibit-target-join.md). No threshold was changed.

One invented archive holds 212 UTC days (2.0 GB of text, 3.71 million lines, 2.12 million fill legs) and serves every quote world, because the effect of the large orders is planted only in IBIT. Its source stage gives 235 S events on 136 dates, 220 with both baselines and 137 with a replenished control. Expected verdicts were written before the first run. All 17 cases matched.

| Case | Planted | Verdict | Decided by |
|---|---|---|---|
| positive | IBIT rises 45 bp after buying that leaves the ask thin. Quotes arrive as response pages through [`Ibit_sip`](ibit-sip.md) | ARCHIVE PASS | every finding |
| null | no link to IBIT | ARCHIVE KILL | net S −7.1 bp, S−B0, S−R and others |
| generic | the same rise whether or not the ask refills | ARCHIVE KILL | S−R −2.0 bp, adjusted difference |
| wrong_sign | selling lifts IBIT more than buying | ARCHIVE KILL | buy minus sell −10.9 bp |
| weak | 16 bp instead of 45 | INCONCLUSIVE HOLD | S−R and adjusted lower bounds, structural placebo |
| delayed | every quote available 3 s late | HOLD | coverage, clock pools |
| outages | six 5-minute quote gaps a session | HOLD | coverage, open exits |
| halts | two 5-minute halts a session | HOLD | coverage, open exits |
| undocumented_provider | the positive pages with no provider documents | HOLD | every session held by the adapter |
| rights_unresolved | rights not attested | HOLD, no quote read | rights |
| edited_after_freeze | one admitted event removed | HOLD, no quote read | freeze, source stage |
| sparse | three large orders a session, not twenty | HOLD, no quote read | source support |
| missing_hour | one book hour absent | HOLD, no quote read | session identities |
| swapped_sides | one date's fill sides inverted | HOLD, no quote read | witness |
| protected_fill | one fill dated 2026-11-01 | HOLD, no quote read | witness, replay |
| conflicting_copy | one trade twice with different sizes | HOLD, no quote read | witness, replay |
| truncated_line | one fill line cut in half | HOLD, no quote read | witness, replay |

In the positive case the mean net S is 30.7 bp and S−B1 is 24.7 bp. The planted effect is about seven times the planned cost floor, so it tests the machinery and says nothing about power.

```bash
nix build .#mmpods
mkdir -p /tmp/tars /tmp/out
./result/bin/ibit_archive_rehearsal --only positive --tars /tmp/tars --out /tmp/out   # about 6 minutes, 3.5 GB
./result/bin/ibit_archive_rehearsal --clean-only --out /tmp/out                       # the ten cases on that archive
./result/bin/ibit_archive_rehearsal --only sparse                                     # one altered archive, about 4 minutes
```

Each case is also sealed and cleared through the [pre-target record](ibit-target-join.md#one-identity-before-any-quote) with a synthetic approval, and matches only if that record clears exactly when quotes may be read. The path from saved pages through the audit to a verdict, by the commands themselves, is tested on a smaller frozen run in [`ibit_pretarget_test.ml`](../../subprojects/bitcoin-ibit/ibit_pretarget/ibit_pretarget_test.ml).

With `--tars` the archive is first stored as the exchange stores it, compressed hour objects inside split tars, and read back in place with the bounded witness. The frozen manifest is identical either way (`8536378e…`). The full rehearsal is not part of `nix flake check`; the checks run each module's own tests.

## Commands for the 14 planted cases

```bash
nix build --no-link .#checks.x86_64-linux.pod-experiments   # includes the rehearsal test
nix build .#mmpods && ./result/bin/ibit_rehearsal --json /tmp/rehearsal.json
./result/bin/ibit_rehearsal --only weak --reps 9999
```

The run takes about a minute; the two scenarios that reach the inference tier (positive and weak) spend most of it in the clock placebo. The exit status is 0 only when every verdict matches its plant.

## Limits

- In the 14 planted cases, the support measurement (triggers, timely share, J share) is planted from the design rather than measured from a replay, and only `source_hold` runs the real source stage.
- The archive rehearsal's market is the author's invention. No parameter is fitted to any data, and it uses one seed, which passes the clock-pool gate narrowly: 10 of 235 S events have no pool, and the limit is 5%. The red team built 25 more seeds and 12 of them were a HOLD on that gate before any quote. So a positive world does not always reach a PASS. It also says nothing about events near a threshold or about power.
- Coverage uses every arm × comparison × latency × era cell, as `Ibit_infer.coverage_gate` does today; see the open question on PR 31.
- The rehearsal demonstrates machinery and precedence only. A desktop run on real data uses the registered pipeline, not this executable.
