# F · Synthetic training-task generator

[Project](index.md) · [Solver](solver.md) · [Proposal](proposal.md) · Code: [`discovery_gen.ml`](../../../subprojects/learned-discovery/discovery_gen.ml)

`discovery-gen` writes JSON Lines tasks for F1 and F2 in three parts: a header, one line per task, and a footer. Each task has the raw discovery table and two targets. The supervised target is the planted driver as a postfix formula, or `STOP` for a null task. The set-level target is the exact Bayes-optimal submission of up to `k` formulas from the [general solver](solver.md).

## Record contract

- **Header.** Records the generator format, split, column names, `n`, `m`, `s` and `k`, the families, the S4b constants (`0.30` copy, `0.20` hurdle, `0.01` cost), the full generating prior, the target-prior spec, the withheld drivers and `v_sha256`, a digest of the payoff matrix that identifies the solver. Train and tune headers record the seed. Confirm headers record only `seed_sha256`.
- **Task.** `discovery` holds `m` rows, each the `n` signs followed by `y`. `target` holds the driver name, family, postfix, `null` and `withheld`. `set_target` holds the expressions and their postfix, `bayes_utility`, `runner_up_utility`, `margin` and `ties`. `true_value` is `V[S*][d]`, the expected fresh net of the target set under the planted driver averaged over selection draws. `selection` holds realized hidden selection rows and appears only with `--selection`. It is meant for reward-based training and must never be shown to a model.
- **Footer.** Gives the task count and `tasks_sha256` over the task lines, so a training run can lock its dataset identity.

Postfix tokens are `X1..Xn`, `NEG`, `MUL`, `MAJ3` and `STOP`. `eval_postfix` decodes a formula to its truth table and rejects malformed sequences. The tests round-trip every grammar expression.

## Splits, custody and shift

- Task `i` depends only on `(split, seed, i)` through a splitmix64 stream. Streams are prefix-stable and differ across splits.
- `--split confirm` refuses to run without an explicit `--seed`. Keep that seed with the custodian, as the [proposal](proposal.md) requires.
- `--withhold majority` (families or expression names, comma-separated) gives those drivers zero mass in train and tune. Confirm draws them at their prior rate.
- `--prior` takes `uniform`, `train-skew`, `test-majority`, `test-negpair`, `hard-mix` or `family=weight,...`. `--target-prior` computes the set targets under a different disclosed prior without changing the draws. This supports the proposal's "fixed training prior" versus "new prior disclosed" arms.

```sh
nix run .#discovery-gen -- --test
nix run .#discovery-gen -- --split train --count 5000 --prior train-skew --withhold majority > train.jsonl
nix run .#discovery-gen -- --split tune --count 1000 --prior train-skew --withhold majority > tune.jsonl
```

The default grammar has 5 signs, 16 discovery rows, 4 selection rows and `k=4`. It produces 5,000 tasks in about 8 s. Write datasets outside the repo.

## Permutation augmentation

`--augment N` adds `N` relabeled copies after each task (ids `train-000003-a01`, …). Each copy permutes the columns and the discovery and selection rows. Its permutations come from a salted stream of `(split, seed, i, j)`, so base records are unchanged: with `N = 0` the output is byte-identical to earlier versions.

Relabeling maps the grammar onto itself, but the selector breaks score ties by grammar order, and that order depends on the labels ([solver limits](solver.md#limits)). The **semantic tie rule** keeps the original order. A copy carries `augmentation.tie_order`, the relabeled expression names in their original priority, and must be scored with it. Base still wins ties against additions. Under this rule a copy is the same task as its base. Every subset keeps its utility, the target set is the image of the base target (subset ties included), and `bayes_utility`, `margin`, `ties` and `true_value` carry over. `augmentation` also records `of`, `column_perm` and `row_perm`.

The generator refuses to augment unless both the generating prior and the target prior are invariant under relabeling. Withhold families, not single names. The test brute-forces `V` with a tie-rank selector for all 6 column permutations of the 3-sign grammar (99 subsets, `s=3`). It finds `V` unchanged under the semantic rule to `1e-14`, and changed under the canonical order, so the remap is needed. It re-solves 75 relabeled tasks under the semantic rule and confirms each target is optimal, with the same utility and tie count.

## Compositional grammar (supervised targets)

`--grammar compositional` draws tasks for the proposal's first compositional task. Defaults: 12 signs, 128 discovery rows, 96 hidden selection rows, 8 incumbents recorded in the header, `k=4`, and `NEG`/`MUL`/`MAJ3` formulas with at most 7 leaves. Each task carries the planted driver only, and `set_target` is `null`. No exact set target exists for this grammar ([solver limits](solver.md#limits)), and none is enumerated.

- **Law.** A null with `--null-prob` (default `0.2`). Otherwise the leaf count is drawn from `--leaf-weights` (uniform over 1–7), then a random tree shape. A node with at least 3 leaves takes `MAJ3` with `--maj-prob` (`0.5`). Every node is wrapped in `NEG` with `--neg-prob` (`0.25`). Leaf variables are distinct (read-once), so no formula is constant and every leaf matters. Rows follow the S4b law (copy `0.30`, else a fair coin). Streams are salted apart from the finite grammar's.
- **Targets.** The postfix is a canonical form: products are flattened with factor signs pulled out, `MAJ3` keeps at most one negated argument (`M(-a,-b,c) = -M(a,b,-c)`), and arguments are sorted. The tests check that this form depends only on the truth table: 20,000 random 5-sign formulas grouped by table (1,241 distinct tables), and 2,000 random function-preserving rewrites at 12 signs. Each target also records `driver` (infix), `root`, `leaves` and `table_sha256`.
- **Withholding.** `--withhold majority-product` gives zero mass in train and tune to products of two or more majorities: `±M·M`, `±M·M·l`, or `±M·M` with one two-leaf-product argument, under any renaming and signs. Withheld draws are redrawn, so the null rate stays fixed. Confirm draws the class at its prior rate. Under the default law that is about 0.9% of tasks (45–50 per 5,000). Raise the 6–7 leaf weights for a larger held-out set. A truth-table detector decides the same class for formulas of any shape, including outputs that repeat variables. It agrees with the structural check on every sampled and constructed formula in the tests.
- **Throughput.** 5,000 tasks in about 2 s.

## Output checks

`--check-outputs` reads JSON Lines from stdin. Each line is a list of postfix token lists, or `{"id": …, "outputs": […]}`. It writes one report per line. Outputs fill the `k` slots in order, and failures still use a slot. A slot is `effective` only if it parses, has at most `--max-leaves` leaves, is not constant, does not equal an incumbent sign (`--incumbents`, default all signs) and differs in truth table from every earlier effective slot. The other statuses are `invalid` (with `reason`), `over_budget`, `constant`, `incumbent` and `duplicate` (with `duplicate_of`). A negation of an earlier slot is a distinct function: it is reported (`negation_of`), not removed. Each report also gives counts of effective, duplicate and failed slots.

```sh
nix run .#discovery-gen -- --split train --count 5000 --prior train-skew --withhold majority --augment 3 > train-aug.jsonl
nix run .#discovery-gen -- --grammar compositional --split train --count 20000 --withhold majority-product > comp-train.jsonl
echo '[["X9","X10","MUL"],["X10","X9","MUL"],["X1"]]' | nix run .#discovery-gen -- --check-outputs --signs 12 --incumbents 8
```

## Limits

- Compositional tasks have no set-level target or `true_value`, so they support supervised driver training only. Set-level training there needs Monte Carlo targets with stated error.
- The withheld-class argument assumes at most 7 leaves, and `--max-leaves` is capped at 7. The canonical form is checked empirically, not proved.
- Augmented targets stay valid only for evaluators that apply `tie_order`. An evaluator that uses the canonical order on relabeled tasks scores a different task.
- `--withhold` lists are comma-separated, so expression names that contain commas (majorities) cannot be listed one by one. Withhold their family instead.
