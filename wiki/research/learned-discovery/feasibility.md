# F · Review of the proposed benchmark

[Project](index.md) · [Proposal](proposal.md) · [Development evidence](../../../audit/context/2026-12-13-discovery-prior.md)

## What survives review

The strongest contribution of the underlying Deep Research report is separating **knowing the planted driver**, **inferring it from finite discovery data**, and **choosing which subset of formulas to submit**. Those three tasks require separate baselines, and a raw-table evaluation prevents methods from shortcutting on pre-scored candidate tables.

- **Rank 92 (`discovery_probe.ml`):** Over 256 sign states, twice a majority equals the sum of its inputs minus their product; the 8 singles, 28 pairs, and 56 triples are mutually orthogonal, and sign reversal adds no dimension.
- **Likelihood:** For `w` matches in 64 binary discovery rows, the likelihood ratio vs. pure noise is $1.3^w \times 0.7^{64-w}$. This fits the binary synthetic generator only and does not carry over to heavy-tailed continuous financial targets.
- **Relevant precedents:** [Boolformer](https://arxiv.org/abs/2309.12207v2) (noisy Boolean truth tables) and [AlphaFormer](https://proceedings.mlr.press/v328/huang26a.html) (synthetic pretraining for complementary financial factors). Our incremental contribution is a matched test under shifting priors and independent selection.

## What needs evidence

| Report claim | Lab assessment |
|---|---|
| Screen captures 99.39% of Bayes gain; 99.22% of remaining oracle gap is irreducible (pp. 5–6). | Based on 2,500 tasks with 100 repeats; citation 9 is `unknown_url`, with no executable, seeds, or optimality certificate. Treat as unverified simulation claims. |
| Uniform-expression and uniform-family priors match the lab benchmark. | Prior A spreads mass over 296 expressions and Prior B allows both signs for pairs/singles, whereas S4b uses only negative pairs and positive singles with a different diversity cutoff. Do not transfer gain fractions across distributions. |
| Exact posterior plus greedy search + 1-swap gives the exact ceiling (§10.1). | With 284,701,992 nonempty subsets, posterior weights alone do not prove a local heuristic is globally optimal. Disproved even on a 29-subset grammar (below). |
| A `0.005` advantage is detectable within the proposed batch budget (§11, p. 48). | The report's own pooled example has cross-family SE `0.0072`. Even a paired SD of `0.08` needs ~`2,690` independent pairs for 90% power at two-sided 5% to detect `0.005`. Re-size on actual pilot paired differences. |
| Hardware, API totals, and proof coverage (§§11–13). | Unmeasured estimates; model parameter counts do not predict peak memory, and S4b's consistency lock does not verify F in Lean or provide independent custody. |
| Transfer through ALFRED (§18). | [Wave 9 source review](../../../audit/context/2026-12-13-wave9-sources.md) rejects ALFRED; any real-data transfer needs its own eligible source and decision clock. |

## Tiny-grammar exact check (completed)

Constructed and evaluated in [`subprojects/learned-discovery/exact_subset.ml`](../../../subprojects/learned-discovery/exact_subset.ml): three fair signs, three positive-single incumbents, seven candidate additions (three negative singles, three negative pairs, one majority), at most two submission slots, uniform driver prior over the 10 drivers plus noise, enumerating all 29 subsets and all $16^4 = 65{,}536$ selection draws per driver.

- `Greedy + 1-swap` failed optimality on `2` exhaustive `m=1..5` cases and `4/220,000` cases in an `m=16` stream (max regret `0.00010245`).
- `Screen Top-2` and `Posterior Top-2` were suboptimal on `35.14%` of `2,200` `m=16` draws (max regret `0.020468`).
- No full-grammar ceiling has been certified. The [general solver](solver.md) certifies exact ceilings up to 6 signs (41 additions, `k ≤ 4`, 4 selection rows). Local search stays inexact there. The proposal's 12-sign, 96-row task remains beyond exact enumeration.
