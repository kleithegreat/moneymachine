# Historical IBIT offline rehearsal (H-1 verdict precedence)

`ibit_rehearsal` runs the historical IBIT experiment (H-1) end to end on planted synthetic fixtures: a planted quote feed through `Ibit_quotes` labels, `Ibit_support` and `Ibit_infer` support gates, Gate 2 point tests, the falsifiers, Gate 4 lower bounds and placebos, an `Ibit_manifest` freeze and, in two cases, a real `Ibit_handoff` source run. It then applies the verdict precedence in `Ibit_verdict`. It reads no market data. **No verdict it prints is evidence about any market.** The code is in [`pods/ocaml/ibit_rehearsal/`](../../pods/ocaml/ibit_rehearsal/ibit_rehearsal.mli). The governing text is the [parent specification](../../audit/context/2026-12-15-astra-p2-hl-ibit-bip.md), §§11–12, with the overnight directive's order:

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

## Commands

```bash
nix build --no-link .#checks.x86_64-linux.pod-experiments   # includes the rehearsal test
nix build .#mmpods && ./result/bin/ibit_rehearsal --json /tmp/rehearsal.json
./result/bin/ibit_rehearsal --only weak --reps 9999
```

The run takes about a minute; the two scenarios that reach the inference tier (positive and weak) spend most of it in the clock placebo. The exit status is 0 only when every verdict matches its plant.

## Limits

- The support measurement (triggers, timely share, J share) is planted from the design rather than measured from a replay; `source_hold` is the only case that runs the real source stage.
- Coverage uses every arm × comparison × latency × era cell, as `Ibit_infer.coverage_gate` does today; see the open question on PR 31.
- The rehearsal demonstrates machinery and precedence only. A desktop run on real data uses the registered pipeline, not this executable.
