# F · General exact-subset solver

[Project](index.md) · [Generator](generator.md) · [Review](feasibility.md) · Code: [`exact_subset_gen.ml`](../../../subprojects/learned-discovery/exact_subset_gen.ml), [`exact_subset_gen_main.ml`](../../../subprojects/learned-discovery/exact_subset_gen_main.ml)

`Exact_subset_gen` computes the exact payoff matrix `V[S][d]` and the Bayes-optimal submission set for any grammar of `n` fair signs (`2 ≤ n ≤ 6`). The selection-row count and the addition families can be set: negative singles, negative pairs, three-way majorities and, optionally, positive triple products. The task law, selector and payoff are the same as in [`exact_subset.ml`](../../../subprojects/learned-discovery/exact_subset.ml) and [`exact_subset_ext.ml`](../../../subprojects/learned-discovery/exact_subset_ext.ml). Those include the copy probability `0.30`, the strict `0.20` entry hurdle, the `0.01` entry cost and the rule that Base incumbents win ties.

## Method

1. Enumerate the unordered multisets of `s` selection rows over the `2^(n+1)` row types, with multinomial weights. A driver's probability for a multiset depends only on that driver's score, so every driver costs one table lookup.
2. File each outcome under `(slot, forbidden set)`. Here the slot is pass, a Base incumbent or an addition. The forbidden set holds the additions that would be picked before it if submitted. Sums are Kahan-compensated.
3. Apply a Möbius transform truncated to `|U| ≤ k`. This gives `V[S] = Σ_{U ⊆ S} H[U]`, so the solver never needs the `2^A` mask table that the 4-sign solver's SOS DP used. Each subset's outcome probabilities must sum to 1. The check fails above `1e-11` (observed: `9.4e-14` at `n=5` and `6.0e-12` at `n=6`).
4. Find the exact optimum by scanning every subset with `|S| ≤ k`. The solver reports the runner-up utility and the number of exact ties, so ambiguous labels are visible.

## Verification

- `nix run .#exact-subset-gen -- --test` checks against brute force over all ordered selection draws, with every family. The cases are `n=3, s=3, k=4` (all 163 subsets), `n=3, s=4`, `n=2, s=5`, `n=4, s=2, k=3` (988 subsets) and three subsets of the `n=4, s=4` grammar. Max `|ΔV| ≤ 4.2e-16`. The checks also cover the majority identities and the ordering `Exact ≥ Greedy + 1-swap ≥ Greedy`.
- A one-off cross-check, not kept as a test because both older solvers are standalone executables, gave max `|ΔV|` of `6.4e-16` against `exact_subset.ml`'s 29×11 matrix and `4.4e-16` against `exact_subset_ext.ml`'s 1,471×19 matrix.

## Results past the 4-sign grammar (uniform prior, `m=16`, `s=4`, seed `20261214`)

| Grammar | Build | k | Greedy subopt. | Greedy + 1-swap subopt. (max regret) | Screen Top-k subopt. (mean regret) |
|---|---|---|---|---|---|
| `n=5`, 25 additions, 15,276 subsets, N=4,000 | 1.7 s | 2 | 1.05% | 0.100% (`3.8e-5`) | 39.7% (`2.5e-4`) |
| | | 3 | 2.08% | 0.300% (`2.1e-4`) | 58.4% (`5.7e-4`) |
| | | 4 | 2.80% | 0.425% (`1.95e-4`) | 72.0% (`1.0e-3`) |
| `n=5` + products, 35 additions, N=2,000 | 19 s | 4 | 3.40% | 0.350% (`2.8e-5`) | 75.0% (`8.7e-4`) |
| `n=6`, 41 additions, 112,792 subsets, N=500 | 164 s | 2 | 2.20% | 0.600% (`3.1e-5`) | 48.6% (`2.5e-4`) |
| | | 4 | 4.40% | 0.800% (`6.2e-5`) | 78.4% (`8.5e-4`) |

Here `Posterior Top-k` ranks the same as `Screen Top-k`. Under a uniform prior with matched likelihoods, the posterior is monotone in the score.

**Reading.** Greedy + 1-swap is still not exact on the larger grammars, and its miss rate does not shrink as the grammar grows. Use exhaustive targets from this solver as the training ceiling, not local search. The regrets are small in absolute terms (below `0.001` synthetic units), so a heuristic teacher would mostly add label noise rather than bias. Exact ties at the optimum occur in 0.25–0.7% of `n=5` tasks.

## Limits

- **Cost.** It grows with the number of selection multisets `C(2^(n+1)+s-1, s)` and the forbidden-set expansion. `n=6, s=4` takes 11.7M multisets and 397M expansion terms (about 2.7 min). `n ≥ 7`, or the proposal's 96 selection rows, cannot be enumerated this way. Those need a score-distribution recursion or Monte Carlo with stated error.
- **Binary law only.** The grammar has at most 3-leaf formulas, so the proposal's 12-sign, 7-leaf compositional task is out of reach of exact set targets.
- **Packed-key cap.** Forbidden sets pack up to 55 additions into an OCaml `int` (`n=6` with all default families plus `--product3` has 61 additions and is rejected).
- **Tie rule.** Ties depend on the canonical grammar order, so relabeling columns changes tie-breaks. Column-permutation augmentation must remap the order and is not yet implemented.

```sh
nix run .#exact-subset-gen -- --test
nix run .#exact-subset-gen                      # n=5, k=2..4
nix run .#exact-subset-gen -- --signs 6 --tasks 500
nix run .#exact-subset-gen -- --product3 --tasks 2000
```
