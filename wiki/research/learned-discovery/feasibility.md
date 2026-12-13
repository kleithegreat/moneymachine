# F · Review of the proposed benchmark

[Project](index.md) · [Proposal](proposal.md) · [Development evidence](../../../audit/context/2026-12-13-discovery-prior.md)

## What survives review

The strongest part of the Gemini report is the separation of **knowing
the answer**, **inferring it from finite data** and **deciding which
formulas to submit**. The three need different baselines. A raw-table
test also removes the shortcut of handing every method an already scored
list of all possible formulas.

- **Rank 92** (report pp. 3–4). For signs, twice a majority equals the
  sum of its inputs minus their product. The [probe](../../../pods/ocaml/discovery_probe.ml)
  checks every positive majority in all 256 states. The 8 singles, 28 pairs
  and 56 triples are mutually orthogonal. Sign reversal adds no dimension.
- **Likelihood.** If an expression has `w` matches in 64 discovery rows,
  its likelihood relative to pure noise is `1.3^w × 0.7^(64−w)`. This is
  sufficient for the specified single-driver binary experiment. It does
  not license the same likelihood for heavy-tailed continuous targets.
- **Relevant precedents.** [Boolformer](https://arxiv.org/abs/2309.12207v2)
  works on noisy Boolean tables. [AlphaFormer](https://proceedings.mlr.press/v328/huang26a.html)
  already uses synthetic pretraining to generate complementary financial
  factors. The most useful contribution here is a matched test under
  changing priors and independent selection.

## What needs evidence

| Report claim | Lab assessment |
|---|---|
| Screen captures 99.39% of Bayes gain; 99.22% of the remaining oracle gap is irreducible (p. 5 chart and p. 6). | The chart describes 2,500 tasks with 100 selection repeats. Works cited item 9 is `unknown_url`. No executable, seeds or optimality certificate accompanied it. Treat these as unverified simulation claims. |
| Uniform-expression and uniform-family priors represent the lab benchmark. | Prior A spreads signal over all 296 expressions. Prior B includes both signs for pairs and singles. S4b permits only negative pairs and positive singles as drivers. Its diversity cutoff is also different. Never transfer a gain fraction between these populations. |
| Exact posterior plus greedy search and one swap gives the exact ceiling (§10.1). | The action includes the empty set and 284,701,992 nonempty subsets. Correct weights do not establish that a local solution is globally best. A feasible policy demonstrates attainable performance. |
| A 0.005 advantage is measurable with the proposed batch budget (§11, p. 48). | The chart's own pooled example gives a cross-family SE of 0.0072. Even a task-only paired SD of 0.08 needs roughly 2,690 independent pairs to detect 0.005 against zero at two-sided 5% and 90% power. Re-estimate on actual paired pilot differences. |
| Hardware, API totals and proof coverage (§§11–13). | Estimates and proposed invariants. Model weights alone cannot predict peak memory. The existing S4b lock checks consistency, not independent custody or Lean verification of F. |
| Transfer through ALFRED (§18). | [Wave 9 source review](../../../audit/context/2026-12-13-wave9-sources.md) rejects this route. A later application needs its own eligible source and decision clock. |

## Next check

Construct a tiny independent reference: three fair signs, the three
positive singles as incumbents, seven additions (three negative singles,
three negative pairs and one majority), at most two slots and four
selection rows. Use uniform driver mass over the ten functions plus
noise. Retain the copy probability, threshold and cost. Enumerate the
29 subsets and the `16^4` joint sign/response sequences, weighting each
by its probability conditional on the driver. Compute each set's value
per driver once. For each discovery table, average these values with
the posterior weights and take the best set including pass.

Compare greedy addition and one swap with this optimum. Include ties,
noise, an incumbent driver and correlated substitutes. Report regret and
the first counterexample; agreement on the tiny grammar would validate
the implementation on that fixture only. No full-grammar ceiling has
been certified.
