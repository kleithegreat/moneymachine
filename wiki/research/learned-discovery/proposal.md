# F · Learning to discover or learning the prior?

[Project](index.md) · [Report review](feasibility.md) · Proposed design, not a registration

## The question

Can a specialist trained from scratch on invented problems beat both a
general reasoning model and a statistical search procedure at proposing
up to four interpretable formulas? Make the decision after a common
selector tests those formulas on independent observations. Reward a
formula that helps the selector, even if it is not the planted rule.

The [Gemini survey](../literature-receipts.md#project-f--learned-discovery)
proposes a 3.88M-parameter set model for dictionary tasks, then a 28.41M
row/column Transformer with a postfix expression decoder, followed by
reward-based training. Treat the sizes and resource forecasts as design
estimates. The lab's narrower plan below tests whether learning the
simulator's odds explains an apparent discovery advantage.

## Experiments in order

| Stage | Question and comparison | Decision |
|---|---|---|
| F0 · Known odds | Compare score ranking, restricting to possible drivers and weighting by prior. Then solve a tiny version of joint proposal selection exactly. | [First replay](../../../audit/context/2026-12-13-discovery-prior.md) shows sensitivity to the prior. Check the optimizer before using it as a teacher. |
| F1 · Learn the finite task | Compare a small set encoder with a simple learned per-expression scorer, Support, Posterior, Screen and Diverse. Give all methods the same prior description. Estimate a second prior using only training tasks. | If a group offset explains the gain, report that. Only call this ranking. Do not enlarge a model to chase a negligible gap. |
| F2 · Generate formulas | Start from raw tables. Fix one statistical search and one generalist on development tasks. Compare a supervised specialist with and without a set-level training objective. | Verify planted rules can survive selection and check null costs. Freeze the specialist and comparators before testing unfamiliar formulas. |
| F3 · Transfer | Change family frequencies alone, then withhold whole compositions, then combine the shifts. | A gain on familiar draws alone supports a distribution-specific result. Show each group even if the average improves. |
| F4 · Independent generator | Have an independent author specify and implement a second synthetic environment with the same input and action contract. Lock without retuning. | Require positive paired transfer against both controls before discussing a market study. |
| F5 · Prospective application | Draft a separate test on one eligible source with receipt and revision history. | Reopen only after source, rights, power and forecast criteria are established. |

## First compositional task

Use twelve independent signs, 128 discovery rows, 96 hidden selection
rows, eight incumbent signs and up to four new formulas. Use sign reversal,
products and three-way majority with at most seven variable leaves. Keep
the binary response, 0.30 copy probability, strict 0.20 entry hurdle and
0.01 entry cost from S4b. Include null tasks with identical input laws.
Compute expected utility for the selected formula over all 4,096 inputs.

Withhold products of disjoint majorities, including renamed and signed
equivalents. Compare truth tables to exclude disguised duplicates. Use
separate training, tuning and confirmation streams. Test prior sensitivity
on familiar formulas too: make the relative odds of pairs and triples
reverse while preserving their conditional observations. Report results
with a fixed training prior and, separately, with the new prior disclosed
to all arms. A generator rewrite alone tests implementation dependence;
it takes a change in the task law to test statistical transfer.

Start with supervised learning from known synthetic drivers and a stop
token on nulls, without a teacher LLM. Pool exchangeable rows, retain
column identities, and decode valid postfix trees conditioned on earlier
proposals. Only then test training on the utility of the whole set using
training-only selection draws. Compare to bounded enumeration or symbolic
search on the same grammar. Randomize labels and row order, preserving
the semantic tie rule. Check null losses, label permutations, invalid
outputs, duplicated functions, formula recovery and sensitivity to input
serialization.

## Primary comparison and costs

Use the same held-out composition and null tasks for all arms. The primary
metric is paired fresh net per task, including no-entry zeros. Compare the
frozen specialist to each of two development-chosen comparators. Match
observations, prior descriptions, four proposal slots, one response and
zero outside evaluator calls. Failures consume slots; an empty response
leaves the base eligible. Log training exposure, model identity, tokens,
time, costs and retries separately. This compares systems; a size effect
requires within-architecture controls.

Before any judged draw, fix the task mixture, family exclusions, null-loss
tolerance, independent seed custody, model and code digests, paired sample
size, budget and stop. Lock all responses before exposing selection.
Average selection repeats within task and account for training runs crossed
with tasks. Use simultaneous bounds for the two comparisons. A provisional
useful margin is 0.005 synthetic units, not basis points. Advance if both
lower bounds exceed it and the null gate passes; an upper bound below it
rules out that improvement for that comparison. Overlap is inconclusive.
Broken locks or contaminated splits invalidate the run.

Profile one small model on the 10 GiB RTX 3080 first. Measure end-to-end
tasks per second, peak memory, generation time and validation utility. Use
the 200 monthly Colab units for independent development seeds or scale
comparisons when the measured rate justifies it. Compare more tasks with
more parameters at fixed training time. Keep confirmation keys local to
the custodian. Frontier API calls need a separate budget.
