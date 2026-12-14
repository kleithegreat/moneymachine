# F · Synthetic training-task generator

[Project](index.md) · [Solver](solver.md) · [Proposal](proposal.md) · Code: [`discovery_gen.ml`](../../../pods/ocaml/discovery_gen.ml)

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

## Not yet covered

- Column and row permutation augmentation that keeps the semantic tie rule.
- Supervised driver targets for the proposal's 12-sign, 7-leaf grammar, which has no exact set target ([solver limits](solver.md#limits)).
- Duplicate-function checks on model *outputs*. Grammar truth tables are already unique.
