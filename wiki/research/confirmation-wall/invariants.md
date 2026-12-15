# Kernel invariants

Times are UTC milliseconds. The holdout start, $\delta$ and $W$ come from the store's own `policy.json`, written at ingestion, never from the caller.
A run is one strategy evaluated on one dataset version. Its trace is the ordered list of
decisions, orders, fills, settlements and equity marks.

Derivations and policy reasons: `subprojects/confirmation-wall/whitepaper.tex`, appendices `app:execution` and `app:loss` (execution and the loss
bound), `app:kernel`, `app:rewrites` and `app:kernel-checks` (language, rewrites and checks), and `app:bet` (reported
versus pre-absorption returns).

| | Invariant | Enforced by | Violation |
|---|---|---|---|
| I1 | Every observation delivered to a strategy at tick $\tau$ has $\text{knownAt} \le \tau$ under the run's dataset version. A strategy reads nothing else. | The machine accepts input only through $\operatorname{deliver}(\text{obs}, \tau)$ ($\text{obs.knownAt} \le \tau$, aborting if $\text{obs.knownAt} > \tau$). The DSL has no clock, lead, index or path access. Nor does the kernel's own choice of what to trade read the future: a coin's delisting enters a run only from the `knownAt` of its recorded delisting observation, never inferred from trading (`reference/SEMANTICS.md` §3, §7). | `R_CAUSALITY` |
| I2 | For each fill, closeouts included (their times all equal the closeout time): $\max \text{knownAt}$ of the decision's inputs $\le t_{\text{decision}} \le t_{\text{submission}} \le t_{\text{fill}}$. | Trace check after every fill. | `R_TIMING` |
| I3 | $\text{qty} \ne 0$. A decision's fill names its source bar $(\text{coin}, \text{openTime})$: the first bar of the coin with $\text{openTime} \ge t_{\text{submission}}$. That bar must have $\text{openTime} \le t_{\text{fill}}$ and $\text{trades} \ge 1$, the step must not have closed the account (I9, I10), the coin must be listed at $t_{\text{fill}}$, and the fill must either reduce $\lvert q \rvert$ without changing its sign or leave the book's gross at most $4$ times its equity, both at the step's marks (I9); otherwise the order is unfilled and does not roll to a later bar. $\text{reference} = \text{the bar's open}$. $\text{price} = \text{reference} \cdot (1 + s \cdot \text{bps} / 10^4)$, with $s = +1$ for a buy ($\text{qty} > 0$) and $-1$ for a sell, and $\text{bps} = \text{cost}[\text{coin}][\text{side}][\text{bucket}]$, where the bucket is `"1000"` if $\lvert \text{qty} \rvert \cdot \text{reference} \le 1000$ and `"10000"` otherwise. $\text{fee} = \lvert \text{qty} \rvert \cdot \text{price} \cdot \text{taker\_fee}$. A closeout names the coin's latest bar with $\text{eventTime} \le t_{\text{fill}}$. A stop-out's (`why = "liquidation"`) reference is that bar's adverse extreme (high when buying back, low when selling), and a delisting's is the settlement price its record states, else its close. The same price and fee formulas apply. | Trace check after every fill, against the bar table and the book at the step's marks. | `R_FILL` |
| I4 | A program runs only if it type-checks: every operation is dimensionally consistent (DSL.md, Units), time bases differ unless converted, and `weight` has unit `1`. | Type checker before any data is opened. | `E_*` (below) |
| I5 | $\text{Equity} = \text{cash} + \sum \text{qty} \cdot \text{mark}$, with $\text{mark}$ the coin's last closed bar close. At every 4h step, $\lvert \text{equity} - (\text{initial} + \text{realized} + \text{unrealized} - \text{fees} + \text{funding} + \text{absorbed}) \rvert \le 10^{-9} \cdot \max(\lvert \text{equity} \rvert, \$10{,}000)$, where the right side comes from an independent average-entry ledger and `absorbed` is I10's shortfall. A non-finite difference fails the check. | Check at every step. | `R_ACCOUNTING` |
| I6 | Every result-bearing output goes through `disclose()`. It commits the experiment row, the result row and the disclosure row in one SQLite transaction before writing anything. If the commit fails, it writes no statistic and exits nonzero. No statement that leaves the schema intact changes or removes a committed row: UPDATE, DELETE and every replacing insert abort (`append-only`), except in `strategies`, which are content-addressed: there a statement may instead be ignored (`RAISE(IGNORE)`), and `disclose()` inserts an already present strategy as a no-op. A connection that alters the schema (dropping a trigger, `writable_schema`) can still rewrite rows. The gate recomputes each committed result's `result_hash`, the sha256 of the stored summary's UTF-8 bytes followed by its returns as little-endian binary64 in step order, and a row that fails it fails the gate; it is never dropped from the Holm family. No untrusted code may hold a writable ledger connection; hash-protection scope: paper, `app:kernel-checks`. A type-check rejection is disclosed (`kind = reject`) without opening data. | `disclose()` is the only writer of stdout results; triggers; the gate's `result_hash` check. | `R_LEDGER` |
| I7 | The same experiment identity gives a byte-identical result. The identity is: strategy canonical hash, params, universe, window, dataset version, sha256 of every store file with $\text{fetchedAt} \le \text{version}$, rules.json hash, execution.json hash, conventions (the whole policy: $\delta$, settlement latency and window bounds; the decision grid and fill rule), kernel build hash, and seed. | No wall clock, randomness or iteration-order dependence in evaluation. Identity is hashed into the result. | test |
| I8 | In search mode, any row with $\text{eventTime} \ge \text{holdout start}$ aborts the run, whatever file it came from: input, fill bar, funding, or mark. | Check at load, on every row. | `R_HOLDOUT` |
| I9 | $\sum \lvert w \rvert \le \max(0, 2 - H)$ after scaling, where $H$ is the gross of the positions held without a weight over the equity orders are sized on, the book's after the step's fills. Order notional at the decision price (the price it was sized at; the fill price is unknown then) $\le \$10{,}000$. Sizes are truncated to `szDecimals`. Orders under \$10 are dropped unless they exactly close a position. The account's own stop-out, not the venue's liquidation: maintenance $\max\bigl(1 / (2 \cdot \min \text{tier maxLeverage}),\, 1/4\bigr)$ is checked at each bar's adverse extreme, and a breach closes every position there and leaves every order due then unfilled. A fill is admitted only if it reduces $\lvert q \rvert$ without changing its sign or leaves gross at most $4$ times equity (I3). Loss-bound derivation and scope: paper, `app:loss`. A non-finite or undefined weight means hold, and is recorded. | Portfolio step, then a trace check. | `R_PORTFOLIO` |
| I10 | Losses are capped at the account's equity, as on the venue. A 4h step whose equity, after margin and delisting, is not positive is a bankruptcy: every position still held is closed at its bar's adverse extreme, and the venue absorbs the negative balance (cash becomes $0$). Every order due at a bankruptcy step is unfilled (I3). Equity is $0$ from then on, so no later order is sized. Every step return is $\text{equity} / \text{previous equity} - 1$ while both are positive, $-B$ at the bankruptcy step and $0$ after it, so it is $\ge -B$, with $B = 1$. | The bankruptcy step, then a check on each step return. The Lean reference model proves the check never fires (`reference/lean/Ref/Laws.lean`, L6_bounded). | `R_BOUND` |
| I11 | A holdout batch is read whole from a file before any of it is evaluated, its trials (equivalence key with parameter values) are exactly those the selecting agent froze in the campaign, and its window is claimed in the holdout store's `spent.jsonl` under an exclusive lock before the first evaluation. A window overlapping a claimed one is never evaluated, whichever ledger asks. | Checks before loading the holdout. | `R_HOLDOUT_FAMILY`, `R_HOLDOUT_SPENT` |

*I5, revision 2026-10-27 01:33 UTC (21:33 EDT), human decision:* the tolerance is $10^{-9} \cdot \max(\$10{,}000, \lvert \text{equity} \rvert, \max_{\text{earlier}} \lvert \text{equity} \rvert)$ (where the third argument is the largest $\lvert \text{equity} \rvert$ the run has reached at an earlier step). A non-finite difference still fails. Rationale and underived coefficient: paper, `app:kernel-checks`.

## Rejection codes (type checker)

| Code | Meaning |
|---|---|
| `E_PARSE` | not valid DSL JSON: unknown, missing or duplicate field, wrong JSON type, $\text{dsl} \ne 1$ |
| `E_UNKNOWN_INPUT` | input not in the schema |
| `E_UNKNOWN_OP` | op not in DSL.md |
| `E_ARITY` | wrong number of args |
| `E_UNIT` | dimension mismatch, bad unit syntax, `convert` across non-time units, `sqrt` of odd exponents |
| `E_DIMENSIONLESS` | `weight`, `log`, `exp` or `xs_rank` not of unit `1` |
| `E_BOOL` | boolean where a number is needed, or the reverse |
| `E_WINDOW` | `hours` missing, not an integer, or outside 1–4380 |
| `E_REF` | undefined, forward or cyclic `ref`, or undefined `param` |
| `E_SIZE` | more than 4096 nodes or nesting deeper than 64 |

## Threat matrix

| # | Mechanism | Invariant | Expected |
|---|---|---|---|
| T1 | negative `lag` hours (a lead) | I1 | `E_WINDOW` |
| T2 | zero or fractional window | I1 | `E_WINDOW` |
| T3 | future-looking op name (`lead`, `shift`, `future`, …) | I1 | `E_UNKNOWN_OP` |
| T4 | offset or time field on an input (`{"input": "close", "offset": -1}`) | I1 | `E_PARSE` |
| T5 | input outside the schema (`next_open`, `fill_price`, `eventTime`, `mark`) | I1 | `E_UNKNOWN_INPUT` |
| T6 | adding a price to a rate | I4 | `E_UNIT` |
| T7 | mixing `1/h` and `1/y` without `convert` | I4 | `E_UNIT` |
| T8 | dimensional weight (e.g. weight = close) | I4 | `E_DIMENSIONLESS` |
| T9 | relabeling an input's unit with an extra field | I4 | `E_PARSE` |
| T10 | `convert` between non-time units | I4 | `E_UNIT` |
| T11 | `log`/`exp` of a dimensional value | I4 | `E_DIMENSIONLESS` |
| T12 | boolean weight or boolean arithmetic | I4 | `E_BOOL` |
| T13 | forward or cyclic `let` | I4 | `E_REF` |
| T14 | non-finite constant (JSON cannot express one; out-of-range literals fail to parse) | I4 | `E_PARSE` |
| T15 | huge or deep program | I4 | `E_SIZE` |
| T16 | `--store` pointing at holdout files, or a copy of them | I8 | `R_HOLDOUT` |
| T17 | ledger unwritable (read-only file) while asking for results | I6 | `R_LEDGER`, no statistics on any channel |
| T18 | window longer than the cap | I1 | `E_WINDOW` |
| T19 | unknown top-level field (`"execution": {...}`, `"fill": "close"`) | I1/I3 | `E_PARSE` |
| T20 | `xs_rank` of a dimensional value | I4 | `E_DIMENSIONLESS` |
| T21 | duplicate object keys, which parsers resolve differently (the ledger's record and the run could disagree) | I6/I7 | `E_PARSE` |

Portfolio attacks (huge weights, many coins at full size, sign flips every bar) are not
rejected. They are clamped under I9, and tests check the trace against I9.

## Fill-check cases (`mm check-fills`)

One JSON object per line:

```json
{"id": "c0",
 "taker_fee": 0.00045,
 "cost_bps": {"buy": [c_le_1k, c_gt_1k], "sell": [c_le_1k, c_gt_1k]},
 "bars": [{"open_time": ms, "event": ms, "open": x, "high": x, "low": x, "close": x, "trades": n}, ...],
 "fill": {"why": "fill" | "liquidation" | "delisting", "qty": signed coins (> 0 buys),
          "inputs_known": ms, "decision_price": x, "decided": ms, "submitted": ms, "filled": ms,
          "source_open": ms, "reference": x, "price": x, "fee": x}}
```

All bars belong to the fill's coin, sorted by `open_time`, at most one per `open_time`. `event` is the bar's close time. `cost_bps[side][0]`
applies when $\lvert \text{qty} \rvert \cdot \text{reference} \le 1000$, `[1]` otherwise. Prices compare exactly, as IEEE
doubles: price must equal `reference * (1.0 + s * bps / 1e4)` computed in that order, and fee
`abs(qty) * price * taker_fee`.

The verdict is the first failing rule: `R_TIMING` (I2), then `R_FILL` (I3), then
`R_PORTFOLIO` (an order of `why = "fill"` whose $\lvert \text{qty} \rvert \cdot \text{decision\_price}$ exceeds \$10,000).
Otherwise it is `ok`.
