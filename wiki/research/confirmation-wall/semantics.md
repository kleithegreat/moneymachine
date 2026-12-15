# Semantics of the strategy language and simulator

The semantic contract, first for stage 6 (audit/criteria.md, stage 6), where it resolved DSL.md and INVARIANTS.md
against the engine `mm`. Section references in brackets name the engine source. Where this file and DSL.md (frozen for the pilot's agents) read differently, this file holds.

*Revision 2026-11-04 (`audit/decisions.md`, 2026-11-04 00:03 UTC (2026-11-03 19:03 EST) and 05:05 UTC (00:05 EST)):*
the nine reproduced defects are fixed here, once, for the corrected engine: stage 7 first ports the frozen kernel byte
for byte, then fixes them in that one implementation, and the Lean engine follows. The frozen pilot engine, Lean's
stage 6 model and C6.4 implement this file as of `f591e3b`. Each fix is tagged with the strict xfail that then passes: K1 to K6
`gate/tests/test_kernel_defects.py`, in its order; M1, M2, M4 `gate/tests/test_mechanism_defects.py`.

| Defect | Rule | Test |
|---|---|---|
| K1 future trading sets today's eligibility | §3 listing record, §7 intro, step 9 eligibility | `test_future_trades_cannot_change_current_orders` |
| K2 a pending close reopens after a stop-out | §7 step 7 | `test_zero_close_cannot_reopen_after_liquidation` |
| K3 holds take no gross budget | §7 step 9 scaling | `test_undefined_holds_reserve_portfolio_budget` |
| K4 sizing on pre-fill equity | §7 step 9 equity | `test_next_target_uses_post_fill_equity` |
| K5 the window revives a bankrupt account | §10 window account | `test_reporting_window_cannot_resurrect_bankrupt_account` |
| K6 the window drops its boundary fills | §10 window trace | `test_reporting_trace_includes_boundary_fill_costs` |
| M1 closing costs miss the mechanism check | §10 exposures | `test_mechanism_mean_net_return_includes_closing_fills` |
| M2 undefined labels leave its denominator | §10 exposures | `test_undefined_prediction_cannot_pass_with_under_ten_percent_coverage` |
| M4 `REPLACE` gets past the ledger's triggers | INVARIANTS.md I6 | `test_separate_connection_cannot_replace_kernel_result` |

Derivations and policy reasons live in `subprojects/confirmation-wall/whitepaper.tex`: `app:execution` and `app:loss` for execution and the
conditional loss bound; `app:kernel`, `app:rewrites` and `app:kernel-checks` for language and numerical choices;
`app:bet` for absorption and betting.
This file specifies transitions, not a proof of the holdout test's real-market premises.

Times are integer milliseconds. $\text{HOUR} = 3{,}600{,}000$; $\text{BAR} = 4 \cdot \text{HOUR}$; $\delta$ is the store policy's
`delta_ms` ($120{,}000$). Numbers are IEEE-754 binary64 in the executable instance and an abstract type
$N$ in the proofs.

## 1. Values

A value is $\text{Num}(x)$, $\text{Bool}(b)$ or $\text{Undef}$. The engine stores booleans as $1.0$ and $0.0$. A comparison
yields $1.0$ or $0.0$, and boolean operators read any nonzero as true [machine.rs `eval`]. A boolean
node therefore always holds $1.0$, $0.0$ or $\text{Undef}$.

Every sum $\sum$ over a sequence of numbers in this file is the left fold from $-0.0$, in the stated
order. That is Rust's float `Sum` on this toolchain (rustc 1.95): the sum of nothing is $-0.0$, and
the sum of $[-0.0]$ is $-0.0$.

Every node's value at a tick passes through `finite`: a non-finite number ($\pm \infty$, $\text{NaN}$) becomes $\text{Undef}$
[machine.rs `tick`, `finite`]. The engine skips the filter for `hours_since` and `xs_rank`, whose
outputs are always finite in binary64 (§4); the model filters them too, which is the identity there.
Intermediate results inside an operator or a window's state can be non-finite; only stored node values
are filtered.

## 2. Programs and typing

A program is the JSON document of DSL.md, parsed strictly, with checks in this order
[dsl.rs `parse`, `expr`; serde_json]:
1. A text above 1 MiB, or with brackets nested more than 136 deep (counted outside strings), is
   `E_SIZE`.
2. Otherwise, a container opened at nesting depth 128 or more is `E_PARSE`, from serde_json's
   recursion limit. So are syntax errors, duplicate keys, unknown or missing fields, and non-finite
   numbers.
3. More than 4,096 parsed expressions, or expression depth above 64, is `E_SIZE`.

Expressions are hash-consed into a DAG whose nodes precede their users. `let` entries are checked in
declaration order, and a `ref` names only an earlier let. A constant's value is normalized by one
binary64 addition of $+0$, so a literal $-0$ becomes $+0$. A parameter's value keeps its parsed bits, so a
parameter of $-0$ stays $-0$.

A unit is an integer exponent vector over $(\text{usd}, \text{coin}, \text{h}, \text{d}, \text{y}, \text{ev})$ [units.rs]. The types are
$\text{Num}(\text{unit})$ and $\text{Bool}$. The signature table [dsl.rs `type_op`] is:

| Op | Arguments | Result |
|---|---|---|
| `add`, `sub`, `min`, `max` | $\text{Num}(u)$, $\text{Num}(u)$ | $\text{Num}(u)$ |
| `mul` / `div` | $\text{Num}(u)$, $\text{Num}(v)$ | $\text{Num}(u + v)$ / $\text{Num}(u - v)$; exponent overflow is `E_UNIT` |
| `neg`, `abs` | $\text{Num}(u)$ | $\text{Num}(u)$ |
| `sign` | $\text{Num}(u)$ | $\text{Num}(1)$ |
| `log`, `exp` | $\text{Num}(1)$ | $\text{Num}(1)$ |
| `sqrt` | $\text{Num}(u)$, every exponent even | $\text{Num}(u / 2)$ |
| `clip` | $\text{Num}(u) \times 3$ | $\text{Num}(u)$ |
| `gt`, `ge`, `lt`, `le` | $\text{Num}(u)$, $\text{Num}(u)$ | $\text{Bool}$ |
| `and`, `or` | $\text{Bool}$, $\text{Bool}$ | $\text{Bool}$ |
| `not` | $\text{Bool}$ | $\text{Bool}$ |
| `if` | $\text{Bool}$, $T$, $T$ (both $\text{Bool}$, or both $\text{Num}(u)$) | $T$ |
| `convert` `to` | $\text{Num}(u)$, with `to` differing from $u$ only in time units | $\text{Num}(\text{to})$, scaled by the exact factor |
| `lag`, `mean`, `sum`, `std`, `min_over`, `max_over`, `ema` (`hours` $\in \{1,\dots,4380\}$) | $\text{Num}(u)$ | $\text{Num}(u)$ |
| `xs_mean`, `xs_demean` | $\text{Num}(u)$ | $\text{Num}(u)$ |
| `xs_rank` | $\text{Num}(1)$ | $\text{Num}(1)$ |
| `hours_since` | $\text{Bool}$ | $\text{Num}(\text{h})$ |

Inputs and their units: funding (`1/h`), premium (`1`), open, high, low, close (`usd/coin`), volume
(`coin`), `forum_posts` and `gov_proposals` (`ev`). The weight must be $\text{Num}(1)$; a `prediction.condition`
must be $\text{Bool}$. Rejection codes are those of INVARIANTS.md, and the first error in parse order is
reported.

## 3. Observations and delivery

- **Records.** An observation is a funding row $(\text{coin}, \text{eventTime}, \text{knownAt}, \text{rate}, \text{premium})$, a bar
  $(\text{coin}, \text{openTime}, \text{eventTime} = \text{openTime} + \text{BAR}, \text{knownAt}, \text{open}, \text{high}, \text{low}, \text{close}, \text{volume}, \text{trades})$, or
  an event count $(\text{input}, \text{coin}, \text{eventTime}, \text{knownAt}, \text{count})$, or a delisting $(\text{coin}, \text{eventTime}, \text{knownAt}$, and a settlement
  price if the venue states one$)$, from a certified source: `eventTime` is the venue's stated halt or settlement time,
  never inferred from trading. The loop reads delistings (§7); no strategy input does. The store resolves revisions before a
  run [market.rs `resolve`]: per $(\text{dataset}, \text{coin}, \text{eventTime})$, the revision with the largest $\text{fetchedAt} \le \text{version}$.
  Its `knownAt` is computed from its observed fields by the policy's rule [market.rs `known`]:
  a funding row at $\max(\lfloor \text{reportedTime} \rfloor_{\text{hour}} + \delta,\; \text{reportedTime} + \text{settlement\_latency\_ms})$,
  a bar, an event count or a delisting at $\text{eventTime} + \delta$. A stored `knownAt`
  is never read. A run receives exactly one row per key; earlier
  revisions are never delivered. The adapter supplies the rows; an admissible market has unique keys,
  bars with $\text{eventTime} = \text{openTime} + \text{BAR}$, coin and slot indices within range, and a delisting record for every coin its
  rules mark delisted. An inadmissible market aborts the run before any delivery with `R_MARKET`. No certified source
  states a delisting time yet, so a market whose rules mark a coin delisted is inadmissible; the recorded venue marks
  FTM delisted, so no real-data market is admissible to the corrected engine until one exists.
- **Delivery order.** Each stream is sorted by $(\text{knownAt}, \text{coin}, \text{eventTime})$: funding, bars, then each
  event input in `EVENT_INPUTS` order (sorted by `knownAt`, `coin`, `slot`, `index`). Before the tick at time
  $\tau$, every row with $\text{knownAt} \le \tau$ is delivered, funding first, then bars, then events [sim.rs
  `deliver_until`].
- **Held state.** Delivery of a row with $\text{knownAt} > \tau$ aborts with `R_CAUSALITY` [machine.rs
  `deliver_*`]. Delivery overwrites the coin's held funding row, held bar, or event slot. `max_known`
  is the largest `knownAt` delivered so far, over all coins.
- **Input values at a tick.** `funding` and `premium` come from the held funding row. `open`, `high`, `low`,
  `close` and `volume` come from the held bar. An event input is the held row's count only if its
  `eventTime` equals the tick's hour $H$; otherwise it is $\text{Undef}$. Every input is $\text{Undef}$ before its first
  delivery.

## 4. Ticks

The first tick is at $H = \text{w\_start}$ (delivery up to $\text{w\_start} + \delta$). Then, in each 4h step, there is one
tick per $H \in (b, b + \text{BAR}]$, each after delivery up to $H + \delta$ (§7). A tick at hour $H$ with listing
mask $L$ (coin $c$ listed iff $\text{start}(c) \le H < \text{end}(c)$, §7) evaluates the nodes in index
order. Per node $i$ and coin $c$:

- **`hours_since(cond)`.** If $c$ is listed and $\text{cond}[c]$ is defined and nonzero at this tick, $\text{last}[i][c]$
  becomes $H$. The value is the integer $(H - \text{last}) \operatorname{div} \text{HOUR}$ converted to a number, if $c$ is listed and
  `last` is set; otherwise $\text{Undef}$. Then `finite()` is applied. The state persists across unlisted ticks.
- **xs ops.** Let $X$ be the listed coins whose argument is defined, with their values, in coin
  order. If $X$ is empty, every coin is $\text{Undef}$. Otherwise $\text{mean} = \bigl(\sum \text{values, summed in coin order}\bigr) / \lvert X \rvert$:
  - `xs_mean` gives $\text{finite}(\text{mean})$ to every coin in $X$;
  - `xs_demean` gives $\text{finite}(v - \text{mean})$;
  - `xs_rank` gives `finite` of $1/2$ if $\lvert X \rvert = 1$, else of $(\#\{x < v\} + (\#\{x = v\} - 1)/2)/(\lvert X \rvert - 1)$.

  Coins outside $X$ are $\text{Undef}$. These ops hold no window state.
- **Every other node.** If $c$ is unlisted, the value is $\text{Undef}$, and the node's window (if any) is not
  pushed. Otherwise the pointwise value $v$ is computed (§5). If the node is a window, $v$ is pushed and
  the window's output replaces $v$. Then `finite()` is applied.

## 5. Pointwise operators

With $a(k)$ the value of argument $k$ at this tick for this coin, any $\text{Undef}$ argument read gives $\text{Undef}$,
except as noted [machine.rs `eval`]:

- `add`, `sub`, `mul`: the IEEE operation. `div`: $\text{Undef}$ if $a(1) = 0$, else $a(0)/a(1)$.
- $\min(a, b) = b$ if $b < a$, else $a$. $\max(a, b) = b$ if $a < b$, else $a$. A tie, including $-0$ against $+0$,
  returns the first argument. This is what the engine's release build computes for `f64::min` and
  `f64::max`, measured with `rustc -O` on this toolchain: $\min(-0, +0) = -0$, $\min(+0, -0) = +0$, and the
  same for $\max$.
- `neg`: $-x$. `abs`: $\lvert x \rvert$ (the sign bit cleared). `sign`: $1$ if $x > 0$, $-1$ if $x < 0$, else $0$ (so $\operatorname{sign}(-0) = 0$).
- `log`: $\text{Undef}$ unless $x > 0$, else $\ln x$. `exp`: $e^x$. `sqrt`: $\text{Undef}$ unless $x \ge 0$, else $\sqrt{x}$ ($\sqrt{-0} = -0$).
- $\operatorname{clip}(x, \text{lo}, \text{hi}) = \min(\max(x, \text{lo}), \text{hi})$, with $\min$ and $\max$ as above.
- `gt`, `ge`, `lt`, `le`: $1$ or $0$.
- `and`, `or`: both arguments are read (both must be defined); nonzero is true; the result is $1$ or $0$.
- `not`: $1$ if $x = 0$, else $0$.
- $\operatorname{if}(c, a, b)$: $\text{Undef}$ if $c$ is $\text{Undef}$; else $a(1)$ if $c \ne 0$, else $a(2)$. The unselected branch's value
  is not read, but it is evaluated at this tick like every node.
- `convert`: $x \cdot f$. The factor $f$ is fixed when the program is checked, as the engine computes it
  [units.rs `conversion`]: $\text{hours}(u) = ((1 \cdot 1^{e_h}) \cdot 24^{e_d}) \cdot 8760^{e_y}$, each power by compiler-rt's
  `__powidf2` (Rust's `powi`): multiply by the base on each odd bit of $\lvert e \rvert$, halving $\lvert e \rvert$ and squaring
  the base, and take the reciprocal for negative $e$. Then $f = \text{hours}(\text{from}) / \text{hours}(\text{to})$. A non-finite $f$ is
  accepted by the checker, and $x \cdot f$ is then filtered by `finite` like any node value. Conversion
  nodes are interned by $(\text{factor bits}, \text{target unit}, \text{argument})$, as the engine does.
  *Revision 2026-10-21, recorded here 2026-10-23:* target unit is part of the interning key (commit `5f2b538`,
  adversarial case t22); every C6.4 run uses this definition. Rationale: paper, `app:kernel`.
- Window nodes: the pointwise value is $a(0)$, then pushed (below).

## 6. Windows

A window node with $n = \text{hours}$ keeps per-coin state, pushed once per listed tick
[machine.rs `Win::push`]:

- **lag.** A buffer of the last $n + 1$ pushed values (defined or not). The output is the oldest one
  once the buffer holds $n + 1$, else $\text{Undef}$.
- **mean, sum, std.**
  - **State.** A buffer of the last $n$ pushed values; running `sum` and `sumsq` over its defined
    values, both starting at $+0$; a count of $\text{Undef}$ values, starting at $0$; and `since_exact`, starting
    at $0$.
  - **On a push.** Append the value and add it (or count it $\text{Undef}$). If the buffer exceeds $n$, remove
    the front and subtract it (or uncount it). Then increment `since_exact`. If $\text{since\_exact} \ge n$, set
    $\text{since\_exact} = 0$ and recompute `sum` and `sumsq` exactly, as left-to-right sums over the buffer's
    defined values.
  - **Output.** $\text{Undef}$ if the buffer holds fewer than $n$ values or any $\text{Undef}$. Otherwise:
    - `sum`: $\text{sum}$;
    - `mean`: $m = \text{sum}/n$;
    - `std`: $\sqrt{\max(\text{sumsq}/n - m^2, 0)}$, the population form. When $\text{sumsq}/n - m^2$ is $\text{NaN}$ ($\text{sumsq}$ and $m^2$
      both overflow), $\max$ returns $0$, so the output is $0$ (§5's $\max$, measured).
- **min_over, max_over.** The output is $\text{Undef}$ until $n$ values have been pushed, or if any of the
  last $n$ pushed values was $\text{Undef}$. Otherwise it is the minimum (maximum) of the last $n$. On equal
  values, the engine keeps the later one (it pops $b \ge v$ for min and $b \le v$ for max), which
  matters only for signed zeros.
- **ema.**
  - **State.** $\alpha = 2/(n + 1)$, the running value $s$ (starting at $+0$), and the count `seen` of defined
    values pushed (starting at $0$).
  - **On a push.** An $\text{Undef}$ push leaves the state and outputs $\text{Undef}$. A defined $x$ sets $s = x$ if
    $\text{seen} = 0$, else $s = \alpha \cdot x + (1 - \alpha) \cdot s$, then increments `seen`.
  - **Output.** $s$ once $\text{seen} \ge n$, else $\text{Undef}$.

## 7. The simulation loop

Let $V$ be the venue's coins in `rules.json` order. The run's interval is $[\text{w\_start}, E)$, with `w_start` and `w_end` the policy's
and $E = \min(\text{w\_end}, \text{holdout start})$ in search mode, `w_end` in holdout mode. Coin $c$ is listed on $[\text{start}(c), \text{end}(c))$, with
$\text{start}(c) = \text{w\_start}$ and $\text{end}(c) = \min(E, \text{knownAt}(\text{delisting}(c)))$ (§3), or $E$ if it has none, so a delisting
enters a run only from its `knownAt` (K1). $\Lambda = 4$ sets the account's own stop-out, at most $\Lambda$ times equity in gross; it is not the venue's
liquidation. The book: $\text{cash} = 10{,}000$; positions $q[c]$ (absent means $0$); and an average-entry ledger $(\text{entry}[c], \text{realized}, \text{fees}, \text{funding}, \text{absorbed})$ [sim.rs `Book`]. The book's equity is $\text{cash} + \sum q[c] \cdot \text{mark}[c]$ and its gross
$\sum \lvert q[c] \rvert \cdot \text{mark}[c]$, each over the coins with $q[c] \ne 0$, in coin order.
Marks start as $\text{NaN}$. With $b = \text{w\_start}$, and while $b + 2 \cdot \text{BAR} \le E$, each step does, in order:

1. **Funding.** For $h = b + \text{HOUR}, b + 2\cdot\text{HOUR}, \dots, b + \text{BAR}$, and for each coin $c$ holding a position and
   listed at $h$ (in coin order; none is due after delisting): a funding rate $r$ for $(c, h)$ must exist,
   priced at the open of $c$'s latest bar opening at or before $h$ (the bar opening at $h$ when it exists,
   else the latest earlier one), else abort with `R_SETTLEMENT_MISSING` (a missing payment is never a
   zero one). $\text{paid} = q[c] \cdot \text{open} \cdot r$. $\text{cash} \mathrel{-}= \text{paid}$ and $\text{funding} \mathrel{-}= \text{paid}$.
2. **Marks.** For each coin, $\text{latest}(c)$ is the coin's last bar with $\text{openTime} \le b$, and the mark is its close.
3. **Stop-out.** The adverse price is $\text{low}(\text{latest})$ for $q > 0$ and $\text{high}(\text{latest})$ for $q < 0$ (the mark if no
   bar). $\text{Equity at adverse} = \text{cash} + \sum q \cdot \text{adverse}$. $\text{Maintenance} = \sum \lvert q \rvert \cdot \text{adverse} \cdot \max\bigl(1/(2 \cdot \min \text{tier leverage}),\, 1/\Lambda\bigr)$. If any position is
   held and $\text{equity at adverse} < \text{maintenance}$, every held position is closed: a fill of $-q$ at $\text{reference} = \text{adverse}$, at
   time $b + \text{BAR}$, from $\text{latest}(c)$.
4. **Delisting.** For each position with $b + \text{BAR} \ge \text{end}(c)$: a fill of $-q$ at $\text{reference} = \text{the record's settlement price}$
   if it states one, else the mark, at
   time $b + \text{BAR}$, from $\text{latest}(c)$.
5. **Bankruptcy.** If the book's equity $e$ is not $> 0$ ($\text{NaN}$ included), every position still held is
   closed as in step 3. Then $\text{absorbed} \mathrel{-}= \text{cash}$ and $\text{cash} = 0$ (losses are capped at equity).
6. **Accounting.**
   - **Equity.** $e_1$ is the book's equity. $e_2 = 10{,}000 + \text{realized} + \sum q \cdot (\text{mark} - \text{entry}) - \text{fees} + \text{funding} + \text{absorbed}$. Unless $\lvert e_1 - e_2 \rvert / \max(\lvert e_1 \rvert, 10{,}000) \le 10^{-9}$, abort with `R_ACCOUNTING` (a $\text{NaN}$ or
     infinite $e_1$ fails). Record $\text{Equity}(b + \text{BAR}, e_1, e_2)$.
   - **Returns.** If $\text{previous} > 0$, the return is $e_1/\text{previous} - 1$ if $e_1 > 0$ and $-1$ otherwise, and the gross return is
     $(e_1 - \text{previous} + \text{costs} - \text{previous costs})/\text{previous}$, with $\text{costs} = \text{fees} + \text{slippage}$; otherwise both
     are $0$. Unless the return is $\ge -1$, abort with `R_BOUND`. Append both.
7. **Fills.** Orders decided at the previous decision (at $b + \delta$) are due now, at $b + \text{BAR}$, their
   scheduled fill time. They are executed only if $b + 3 \cdot \text{BAR} \le E$; otherwise the run's horizon ends
   first, and they are dropped unresolved (only their `Decision` record exists). An order whose book no longer exists
   is unfilled: every due order if step 3 or 5 closed the account, and an order whose coin is not listed at
   $b + \text{BAR}$ (K2). Otherwise, for each due order, in decision order, the selected bar is the coin's bar opening at
   $b + \text{BAR}$. That is INVARIANTS.md's I3: the first bar opening at or after submission, with $\text{openTime} \le \text{the scheduled fill time}$. It fills at its open if the bar exists with $\text{trades} \ge 1$ and the fill either reduces $\lvert q[c] \rvert$ without
   changing its sign or leaves the book's gross at most $\Lambda$ times its equity, both at the step's marks: the margin
   check at order time. A reversal is judged like any fill. Otherwise record `Unfilled`; the order never rolls to a
   later bar.
8. **Ticks.** For $H = b + \text{HOUR}, \dots, b + \text{BAR}$: deliver up to $H + \delta$, then tick (§4).
9. **Decision** at $t_d = B + \delta$, with $B = b + \text{BAR}$.
   - **Eligibility.** A coin is eligible if it is listed at $B$: $\text{start}(c) \le B < \text{end}(c)$ (K1).
   - **Holds.** An eligible coin holds as `stale` unless its held funding row and held bar both have
     $\text{eventTime} = B$. It holds as `undefined` if its weight is $\text{Undef}$. The others give $(c, w)$.
   - **Equity.** $e_d$ is the book's equity after step 7's fills (K4). If $e_d \le 0$ (I10), scaling and sizing are
     skipped and no order is placed; holds are still recorded.
   - **Scaling.** $H = \sum \lvert q[c] \rvert \cdot \text{mark}[c] / e_d$ over the holds with a position, and the others share $\beta = \max(0, 2 - H)$ (K3).
     $\text{largest} = \max \lvert w \rvert$, and $\text{relative} = \sum \lvert w \rvert / \text{largest}$. If $\text{relative} \cdot \text{largest} > \beta$, each $w$ becomes
     $w / \text{largest} \cdot (\beta / \text{relative})$. Unless the scaled gross is $\le \beta \cdot (1 + 10^{-12})$, abort with `R_PORTFOLIO`
     (a $\text{NaN}$ gross aborts).
   - **Order quantity.** For each $(c, w)$ in coin order, with $\text{price} = \text{the held bar's close}$ and
     $\text{held} = q[c]$: $\text{qty} = -\text{held}$ if $w = 0$ (either sign), else $\operatorname{trunc}(w \cdot e_d/\text{price} - \text{held})$ to `szDecimals`.
     If $\lvert \text{qty} \rvert \cdot \text{price} > 10{,}000$, $\text{qty} = \operatorname{signum}(\text{qty}) \cdot \text{truncate}_d(10{,}000/\text{price})$, where
     $\text{truncate}_d(x) = \operatorname{trunc}(x \cdot 10^d)/10^d$ with $d$ the coin's `szDecimals`. A weight of exactly $0$ (a
     close) skips the first truncation and the minimum notional, but not this cap.
   - **Orders.** An order is placed if $\text{qty} \ne 0$ and ($\lvert \text{qty} \rvert \cdot \text{price} \ge \text{min notional}$ or $w = 0$). It is
     recorded as $\text{Decision}(t_d, c, w, \text{qty})$ and due at $B + \text{BAR}$, with $\text{inputs\_known} = \text{max\_known}$ and
     $\text{decided} = t_d$.

   Then $b \mathrel{+}= \text{BAR}$.

**A fill** of `qty` at reference $r$ [sim.rs `fill_price`, `Book::fill`]:
- **Price and fee.** The cell is buy if $\text{qty} > 0$ else sell, and $\le \$1\text{k}$ if $\lvert \text{qty} \rvert \cdot r \le 1000$, else the
  \$10k cell. $\text{price} = r \cdot (1 + \operatorname{sign}(\text{qty}) \cdot \text{bps}/10^4)$, and $\text{fee} = \lvert \text{qty} \rvert \cdot \text{price} \cdot \text{taker\_fee}$.
- **Book update.** If the old position is nonzero and `qty` has the opposite sign, $\text{realized} \mathrel{+}= \min(\lvert \text{qty} \rvert, \lvert \text{old} \rvert) \cdot \operatorname{sign}(\text{old}) \cdot (\text{price} - \text{entry})$. The new position is $\text{old} + \text{qty}$. If it is $0$, the
  entry is removed. If it is a new position or flips sign, $\text{entry} = \text{price}$. If it adds to the position
  in the same direction, $\text{entry} = (\text{old} \cdot \text{entry} + \text{qty} \cdot \text{price})/\text{new}$.
- **Cash.** $\text{cash} \mathrel{-}= \text{qty} \cdot \text{price} + \text{fee}$, $\text{fees} \mathrel{+}= \text{fee}$, and $\text{slippage} \mathrel{+}= \text{qty} \cdot (\text{price} - r)$.
- **Recording.** Each fill is checked by I2 and I3 [sim.rs `check_fill`] and recorded.

**Loss-bound quantities.** $r' = (e' - e_{\text{prev}})/e_{\text{prev}}$, with $e'$ the equity after step 5's closeouts but before
absorption, and $e_{\text{prev}}$ the previous step's $e_1$, before its fills. $\kappa$ is the maximum over cost cells of
$s + f + s \cdot f$ ($s = \text{bps}/10^4$, $f = \text{taker fee}$). $m$ is the largest carrying loss per unit of mark notional through
the next step's funding and adverse-extreme closeout, its cost included. The sufficient-domain assumptions
and reviewed derivation are in the paper's `app:loss`; the real-market $-2$ bound remains assumed.

## 8. Binding preflight

$\text{Sources}(s)$ is the set of event inputs named by any node of the program's DAG, which includes `let`
bodies and the prediction condition [dsl.rs `event_datasets`]. The core funding and bar datasets are
always present: the loader fails without them, an adapter invariant. For each event source the adapter
supplies a binding flag. In the pilot it is set when the source's dataset is in the store, and that
flag is stage 6's certificate interface, trusted as given. Before any delivery or tick, if some source
in $\text{Sources}(s)$ is not bound, the run's result is `R_INPUT_UNAVAILABLE`, with no trace [sim.rs `run`].
Otherwise the run proceeds, and missing observations follow the operator semantics.

## 9. Decide

$\text{decide}(s, h, t)$, for a decision tick $t = B + \delta$, is the sequence of decision records of step 9 at $t$:
each eligible coin's hold (with its reason) or $(w, \text{scaled } w, \text{qty})$, as the run from `w_start` produces
them. $\text{raw}(s, h, t)$ is the vector of each listed coin's weight value at the tick $H = B$, before any
scaling.

## 10. Reports

A result reports a window of one run: its steps with $\text{equity time} > R$, the window's start (`w_start`, or a holdout's
`--holdout-from`), and $s$, the last step at or before $R$, if any [main.rs `reported`].

- **Window account.** It starts at $10{,}000$ if there is no $s$ or the run's equity at $s$ is positive, else at $0$ (I10: a
  bankrupt account stays at $0$), and compounds the window's returns (K5). `final_equity` is its last value and
  $\text{total\_return} = \text{final\_equity}/10{,}000 - 1$.
- **Window trace.** The run's trace after its `Equity` record at $s$ (the whole trace without $s$), including $s$'s later
  fills (K6). Over that
  trace, `fills` counts the fill records, closeouts included; `fees` is $\sum \text{fee}$, `slippage` $\sum \text{qty} \cdot (\text{price} - \text{reference})$, and
  `turnover` $\sum \lvert \text{qty} \rvert \cdot \text{price}$.
- **Exposures** (`--mechanism on`). Each step time $T = b + \text{BAR}$ is a fill instant: its closeouts (steps 3 to 5), then
  its fills (step 7). An exposure is a pair $(c, T)$ with $c$ held after $T$'s fills and $T + \text{BAR}$ an `Equity` time in the
  window, so a position still open at the run's end ends at its last `Equity` record, at its marks. Its label is $c$'s
  prediction condition (`true`, `false` or $\text{Undef}$) at the decision due at $T$, the one at $T - \text{BAR} + \delta$, whether or not it ordered $c$ or its order filled. With $v_c$
  the coin's cash flows (fills, fees and funding) plus $q[c] \cdot \text{mark}$, its return is the change in $v_c$ over it divided
  by the `Equity` recorded at $T$. It starts where $c$'s previous exposure ended ($v_c = 0$ at the run's start) and ends at
  $T + \text{BAR}$: after that instant's closeouts and fills if they leave $c$ flat, else before them. A reversal's whole fill
  belongs to the exposure it opens (M1). Every exposure counts: with $n_t$, $n_f$ and $n_u$ the `true`,
  `false` and $\text{Undef}$ counts and $N$ their sum, the check passes iff $N > 0$, $n_t/N$ and $n_f/N$ both lie in $[0.1, 0.9]$, and the
  `true` exposures' mean return exceeds the `false` ones' (M2). The report holds `exposures_true` ($n_t$), `exposures_false`
  ($n_f$), `mean_true` and `mean_false` (`null` for an empty branch), `share_true` ($n_t/N$, absent when $N = 0$) and `pass`.
