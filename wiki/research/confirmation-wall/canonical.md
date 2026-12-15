# Equivalence key (stage 4)

Rationale and bit-exactness arguments: `subprojects/confirmation-wall/whitepaper.tex`, appendices "Exact rewrites" and "Canonical keys,
tolerances and test inventories" (`app:rewrites`, `app:kernel-checks`). This file defines the implemented key and
rule set.

The strategy hash of stages 0–3 is unchanged. The equivalence key is a second, versioned identity:
1. Build the `weight` DAG as an `egg` term. Each node is a symbol plus children: `input/close`,
   `const/<f64 bits hex>/<unit>`, `param/<name>/<unit>`, `lag/<hours>`, `convert/<factor bits hex>/<unit>`,
   and the op names of DSL.md otherwise.
2. Saturate with the rule set R below, with deterministic limits (30 iterations, 20,000 nodes,
   no time limit).
3. Extract the term of fewest nodes, ties broken by its serialization (a total order).
4. The key is sha256 of `R_VERSION`, a newline, and the extracted serialization.

A statistical trial is (equivalence key, parameter values). The prediction condition is not
part of the key.

## Semantics the rules must respect

IEEE-754 binary64 with signed zeros; undefined values propagate through every operation except
the unselected branch of `if`; every node is evaluated at every tick, so windows inside either
branch of an `if` see every tick; `min`/`max` are Rust's `f64::min`/`f64::max`; comparisons
yield 1.0 or 0.0, and `and`/`or`/`not` treat any nonzero as true.

## R (version 1)

| Rule | Side condition |
|---|---|
| $\operatorname{neg}(\operatorname{neg} x) \to x$ | well-typed |
| $\operatorname{abs}(\operatorname{abs} x) \to \operatorname{abs} x$ | well-typed |
| $\operatorname{abs}(\operatorname{neg} x) \to \operatorname{abs} x$ | well-typed |
| $\operatorname{mul}(x, \operatorname{const} 1\;[1]) \to x$ | dimensionless constant $1$ |
| $\operatorname{div}(x, \operatorname{const} 1\;[1]) \to x$ | dimensionless constant $1$ |
| $\operatorname{sub}(x, \operatorname{const} +0\;[u]) \to x$ | constant $+0$ of $x$'s unit $u$ |
| $\operatorname{add}(a, b) \leftrightarrow \operatorname{add}(b, a)$ | well-typed |
| $\operatorname{mul}(a, b) \leftrightarrow \operatorname{mul}(b, a)$ | well-typed |
| $\operatorname{and}(a, b) \leftrightarrow \operatorname{and}(b, a)$, $\operatorname{or}(a, b) \leftrightarrow \operatorname{or}(b, a)$ | $\text{Bool}$ operands |
| $\operatorname{not}(\operatorname{not} c) \to c$ | $c$ is $\text{Bool}$ |
| $\operatorname{if}(\operatorname{not} c, a, b) \leftrightarrow \operatorname{if}(c, b, a)$ | $c$ is $\text{Bool}$; branches have identical types |
| $\operatorname{gt}(a, b) \leftrightarrow \operatorname{lt}(b, a)$, $\operatorname{ge}(a, b) \leftrightarrow \operatorname{le}(b, a)$ | well-typed |

Only R above is admitted; excluded-law counterexamples are in the paper's appendix "Exact rewrites" (`app:rewrites`).

R is the 16 rules of `canon::rules`: the table's rows, with `and`/`or` commutativity as two rules and each comparison law as two directed rules.
`lag(lag(x, a), b) = lag(x, a + b)` was a candidate in the stage 4 criteria (`audit/criteria.md`, stage 4) and is not in R: the paper (`app:rewrites`) records that R admits no law fusing lags, and no exactness argument for it was written. Adding it forks R's hash, so it needs a new version.
