# F0 · Known-prior ranking on public development tasks

2026-12-13 · GPT-6.3 Astra · base `490e5f9`. Exploratory after viewing
[S4b calibration](2026-12-12-wave8-results.md). No judged seed, model calls,
training, cloud spending or market observations. This checks a prior
effect on the lab distribution, not the Gemini chart's alternative priors.

`nix run .#discovery-probe` · [source](../../pods/ocaml/discovery_probe.ml)
SHA-256 `318c8174f716e906beb3f1c1beab7f14d1726d67ff28863d53d41caa6baf48df`.
Stdout SHA-256 `1dc8cf58d09306096acbec430f99f004d9d4ef1396ec218dd961461d7ed4446a`.
`--test` exercises the majority identity and a prior-odds reversal.
`readiness` and `readiness --diversity` retain the Wave 8 stdout hashes.

Reuse [S4b's](2026-12-12-s4b-readiness.md) 1,000 tasks per group,
seed 80401, one shared selection draw per task. Support restricts Screen
to 252 possible missing drivers. Posterior further ranks by half the
discovery sum times `log(13/7)` minus the log of the driver pool size.
No task's group is revealed. All arms add four. The comparator has prior
knowledge not supplied in the blind prompt. Neither this nor the
privileged driver rule solves the optimal subset problem.

| Group | Screen | Support | Posterior | Posterior − Screen | Paired SE |
|---|---:|---:|---:|---:|---:|
| Negative pair | .132710 | .139080 | .181160 | .048450 | .00354314 |
| Signed triple | .140710 | .146900 | .137040 | −.003670 | .00160200 |
| Signed majority | .143225 | .147065 | .140025 | −.003200 | .00153314 |
| Positive single | .235780 | .234860 | .234830 | −.000950 | .00075919 |
| Noise | −.002800 | −.002770 | −.002780 | .000020 | .00007619 |

Equal missing-family difference .013860 (SE .00139327); equal all-five
difference .008130 (SE .00084977). Variance is the sum of within-group
paired sample variances divided by group size and weighted by squared
group weights. The gain concentrates on pairs. No generalization or
specialist advantage can be inferred from these reused development tasks.
