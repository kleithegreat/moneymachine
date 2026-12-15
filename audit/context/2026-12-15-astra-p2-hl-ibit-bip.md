# GPT-6.3 Astra Session #4 — Offline Phase 2 Specification: Hyperliquid BTC -> IBIT / BIP

- **Archived:** `2026-12-15 16:16 UTC` (`2026-12-15 11:16 EST`)
- **Model:** `openai/gpt-6.3-astra#high` (Session 4 of 4; purely offline, pre-registered specification)
- **Status:** `FROZEN — UNJUDGED; HOLD pending Gate 0 human pre-flight & source-only Gate 1A`

---

# Astra Run 4 · Session #4 — Phase 2 Pre-Registered Specification
## Lead #1: Hyperliquid BTC Order-Flow Toxicity → `IBIT` / Coinbase Derivatives `BIP`

| Field | Value |
|---|---|
| Document | `audit/context/2026-12-15-astra-p2-hl-ibit-bip.md` |
| Timestamp | `2026-12-15 HH:MM UTC` (`2026-12-15 HH:MM EST`) — **placeholder; archivist to supply paired timestamps, EST = UTC−5** |
| Agent | GPT-6.3 Astra · Session #4 |
| Repository | `moneymachine` |
| Reference revision | `85c5ab32` / Wave 16-C |
| Phase | **Phase 2 — offline specification and pre-registration** |
| Status | **FROZEN DESIGN · UNJUDGED · PHASE 3 HOLD pending prerequisites** |
| Primary instrument | `IBIT`, long/flat |
| Secondary instrument | Coinbase Derivatives nano BTC perpetual-style future `BIP`, long/short |
| Research window | `2026-04-03T00:00:00Z ≤ timestamp < 2026-11-01T00:00:00Z` |
| Data budget | **$0** |
| Terms policy | **Flag-not-kill; human authorization required before affected work** |
| Primary horizon | 12 minutes |
| Primary execution stress | +2.0 seconds after point-in-time signal confirmation |
| Primary question | Does failed replenishment add executable predictive information beyond BTC momentum and aggressive flow alone? |

> **Pre-registration verdict:** Proceed to a source-only Gate 1 validation. Do not yet authorize a judged target replay. The corrected retail cost floors, the post-June book cadence and the effective sample size make this a materially harder hypothesis than the original Run 4 proposal suggested.

---

## 0. Scope, provenance and embargo

### 0.1 Authorized evidence

This specification uses only the following supplied repository documents and interface:

1. `audit/context/2026-12-15-hl-ibit-bip-feasibility.md` — W16-C observations, coverage, detector behavior and corrected cost floors.
2. `audit/context/2026-12-15-astra-run4-free-data.md` — original hypothesis, planning assumptions and execution framework.
3. `pods/ocaml/hl_flow_shock.mli` — parser, detector, calendar, evaluator and verdict contracts.

The research design is anchored to W16-C at the supplied revision identifier. No independent checkout or repository-state verification is claimed.

No market endpoint was contacted, no market-data file was opened, and no target outcome calculation was performed in this session.

**Provenance caveat:** The authorized Run 4 report contains a previously recorded forward-window `BIP` illustration. That illustration is excluded from this specification, its calibration, cost arithmetic and inference. W16-C's pre-window cost analysis supersedes it. Complete historical blindness to the existence of that illustration cannot be claimed.

### 0.2 Absolute temporal boundary

Define:

\[
T_0=\text{2026-04-03T00:00:00Z},
\qquad
T_E=\text{2026-11-01T00:00:00Z}.
\]

For Phase 3:

- Restrict permitted market observations to \([T_0,T_E)\).
- Apply `date_allowed` before opening any dated source.
- Apply line-wide `embargo_check` before extracting relevant records.
- Reject the whole line if **any** contained market timestamp violates the boundary, including timestamps belonging to other instruments.
- Round sub-millisecond timestamps upward.
- Require every signal, entry, exit and associated market-data availability timestamp used in inference to precede \(T_E\).
- Never cross the cutoff to complete an otherwise eligible trade.
- Exclude the protected forward window from calibration, debugging, power estimation, examples and fallback validation.

A boundary violation invalidates the affected replay. Stop and record a **HOLD — embargo enforcement failure**.

### 0.3 Classification of statements

- **Observed:** established by W16-C.
- **Frozen:** a research-design decision made here, before judged target access.
- **Planning:** an unverified numerical assumption used for power or feasibility calculations.
- **Pending:** requires source-only verification, implementation or human authorization.

A frozen threshold is not evidence that its empirical acceptance rate has already been measured.

---

## 1. Observed feasibility and the hypothesis being tested

### 1.1 W16-C empirical foundation

| Quantity | Observed pre-cutoff result |
|---|---:|
| Complete BTC fill days | 212 |
| BTC taker trades | 78,036,923 |
| Parsed lines | 39,685,399 |
| Embargoed lines | 0 |
| Days with some BTC archive books | 205 |
| Complete BTC book days | 200 |
| BTC book snapshots | 13,621,950 |
| Fully covered US RTH sessions | 140 |
| Fast-era complete days / RTH sessions | 74 / 50 |
| Slow-era complete days / RTH sessions | 126 / 90 |
| Pre-window `IBIT` intraday history in repository | None |
| Pre-window `BIP` market history in repository | None |

The structural break occurs on **2026-06-16**:

- Fast era: approximately **0.56 s** mean book interval.
- Slow era: approximately **5.4 s**, with July averaging approximately **7.2 s**.
- A 2 s staleness / 5 s refill design produces approximately **97% `no_check_book`** after the break.

The slow-era missing-check rate is a measurement problem, not a negative finding about toxicity.

### 1.2 Why the original trigger is inadequate

W16-C measured:

| Detector | RTH shocks/session, all signs | `IBIT`-tradable buys/session |
|---|---:|---:|
| Original loose defaults, fast era | 22.1 | 11.7 |
| C: $1M, ratio 4, 10 s refill | 17.6 | 8.6 |
| D: $3M, ratio 16, 10 s refill | 10.1 | 5.1 |

The loose defaults approach the 26-shock RTH ceiling imposed by the 15-minute cooldown. The median aggressive-flow-to-depth ratio was already approximately 2.3.

A detector firing almost whenever its cooldown expires is a poor instrument for identifying rare liquidity failures. Its apparent performance can reflect ordinary BTC momentum, clock effects or the market's persistent volatility regime.

### 1.3 Economic mechanism

The proposed mechanism is:

1. Aggressive BTC transactions consume liquidity.
2. Their signed dollar volume is unusually large relative to previously observable opposing depth.
3. Opposing liquidity remains depleted after an explicit replenishment interval.
4. Remaining displayed depth is directionally aligned.
5. The resulting information predicts additional same-direction movement in an executable US instrument.

The mechanism earns a structural interpretation only if steps 3–4 add information beyond steps 1–2 and contemporaneous BTC returns.

### 1.4 Frozen hypotheses

Let \(Y_j\) be per-opportunity executable net return in basis points for strategy \(j\).

The primary alternative requires **all** of:

\[
\begin{aligned}
E[Y_S] &> 0,\\
E[Y_S-Y_{B0}] &> 0,\\
E[Y_S-Y_{B1}] &> 0,\\
\beta_{S\mid B0,B1} &> 0.
\end{aligned}
\]

All four conditions refer to `IBIT`, 12 minutes, +2.0 s latency, retail execution assumptions.

The null is their union: failure of any one condition defeats the primary structural claim.

`BIP`, alternative horizons, fast-era results and optimistic execution results cannot rescue a failed primary claim.

---

## 2. Frozen signal specification

### 2.1 Canonical source and ordering

Use BTC only.

**Archive trades**

- Source: `node_fills_by_block`.
- Keep `crossed = true` records only.
- Deduplicate by BTC `tid`.
- Buyer aggressor: \(+1\).
- Seller aggressor: \(-1\).
- USD transaction value: `px × sz`.
- Receipt timestamp: node `local_time`.

**Archive books**

- Source: archive `l2Book`.
- Receipt timestamp: archiver's local `time`.
- Keep the best five levels per side.

Use the archive for the primary result. `mmrec` is an alignment and source-equivalence check, not an additional independent sample.

For record \(r\):

\[
K(r)=\max(E(r),R(r))+\ell,
\]

where \(E\) is exchange time, \(R\) is receipt time and \(\ell\) is injected source lag.

Freeze primary `lag_ms = 0`. The archive receipt delay is already incorporated. Execution latency is added separately.

Missing receipt means never known. Do not substitute exchange time.

Stable ordering:

1. Known time.
2. Exchange event time.
3. Deterministic input order, with a frozen source/file/line ordering for exact ties.

Retain and report all parser, duplicate, ordering and detector rejection counters.

### 2.2 Primary OCaml configuration

Freeze the W16-C D-shaped trigger, including the documented default replenishment and alignment conditions, followed by a deterministic admission rule.

```ocaml
let primary_hl_config : Hl_flow_shock.config =
  { window_ms     = 60_000
  ; ratio_min     = 16.
  ; min_usd       = 3_000_000.
  ; imbalance_min = 0.20
  ; refill_ms     = 10_000
  ; refill_frac   = 0.80
  ; stale_ms      = 6_000
  ; cooldown_ms   = 900_000
  ; lag_ms        = 0
  }
```

| Parameter | Frozen value | Interpretation |
|---|---:|---|
| `window_ms` | 60,000 | Trailing known-time aggressive flow |
| `min_usd` | $3,000,000 | Minimum absolute signed taker flow |
| `ratio_min` | 16 | Flow relative to prior opposing top-five USD depth |
| `refill_ms` | 10,000 | Minimum replenishment wait |
| `stale_ms` | 6,000 | Maximum permitted book age |
| `refill_frac` | 0.80 | Opposing depth must remain strictly below 80% of prior |
| `imbalance_min` | 0.20 | Minimum aligned top-five imbalance |
| `cooldown_ms` | 900,000 | Minimum detector spacing |
| `lag_ms` | 0 | Actual recorded receipt delay retained |

**Calibration limitation:** W16-C established approximately 5.1 tradable buys per RTH session for D. It did not establish a numerical threshold combination producing at most two. Claiming that a newly invented $5M or $10M threshold achieves that cadence would be unsupported.

The frozen solution therefore uses an observed strict detector plus a **causal, hard admission cap**. The cap is part of the definition of \(S\), not an optional portfolio adjustment.

### 2.3 Exact detector mathematics

At an eligible trade's known time \(u\), define:

\[
F(u)=
\sum_{i:\,u-60s<K_i\le u}
a_i p_i q_i.
\]

Define:

\[
s=\operatorname{sign}(F(u)).
\]

For a book \(b\):

\[
D_{\mathrm{bid}}(b)=\sum_{k=1}^{5}p^b_kq^b_k,
\qquad
D_{\mathrm{ask}}(b)=\sum_{k=1}^{5}p^a_kq^a_k.
\]

For \(s=+1\), opposing depth is ask depth and same-side depth is bid depth. Reverse for \(s=-1\).

Let \(b_0\) be the latest valid book known by \(u-60s\), with age at that reference instant no greater than 6 s.

The trigger conditions are:

\[
|F(u)|\ge \$3{,}000{,}000,
\]

\[
Q(u)=\frac{|F(u)|}{D_{\mathrm{opp}}(b_0)}\ge16.
\]

Let \(b_1\) be the first eligible confirmation book known at or after \(u+10s\), with known time \(d\).

Require:

\[
10s\le d-u\le16s,
\]

\[
d-E(b_1)\le6s,
\]

\[
D_{\mathrm{opp}}(b_1)<0.80D_{\mathrm{opp}}(b_0),
\]

and

\[
I_s(b_1)=
\frac{D_{\mathrm{same}}(b_1)-D_{\mathrm{opp}}(b_1)}
{D_{\mathrm{same}}(b_1)+D_{\mathrm{opp}}(b_1)}
\ge0.20.
\]

The first eligible check is definitive. Never skip an observed replenished book to search for a later depleted book.

Require valid, finite, positive, correctly ordered levels and positive depth on both sides. Reject crossed books.

The signal time is:

\[
\boxed{t_S=d=K(b_1)}
\]

—not the initiating trade time, the exchange timestamp of the confirming book or the beginning of the 60-second flow window.

The explicit 16-second confirmation deadline and reference-instant freshness checks are frozen wrapper requirements where the existing library does not already enforce them. Gate 1 must test exact equivalence before the judged replay.

### 2.4 Operational meaning of “failed refill”

The archive observes sampled displayed depth, not individual order replenishment and cancellation histories.

The feature is therefore:

> Persistent depletion of sampled opposing top-five depth following aggressive flow.

It does **not** establish that particular resting orders were consumed, that new orders failed to arrive continuously, or that the initiating trader possessed private information.

The distinction is particularly important after June 16. A 10-second wait is fewer than two average slow-era book intervals. Entire depletion/refill cycles can occur between observations.

### 2.5 Hard cadence admission

#### `IBIT`

On each eligible full session, define two fixed decision blocks:

| Block | Decision interval, ET | Admission |
|---|---|---|
| AM | `[09:35,12:40)` | First eligible confirmed buy |
| PM | `[12:40,15:45)` | First eligible confirmed buy |

Rules:

1. Run the structural detector continuously within each complete source day.
2. Apply the detector's existing all-sign cooldown.
3. Consider only positive confirmations for `IBIT`.
4. Admit the first eligible confirmation in each block, subject to the session and horizon requirements.
5. Never replace an admitted event because its eventual quote, fill or outcome is unfavorable.
6. Do not transfer an unused AM admission to PM.
7. Ignore subsequent confirmations in the same block.

Thus, including zero-event sessions:

\[
\boxed{0\le N_{\text{IBIT},d}\le2}
\]

and

\[
\boxed{N_{\text{IBIT}}\le280}.
\]

The known-time first-arrival rule avoids retrospective selection of the day's strongest shock.

The underlying detector cooldown ensures at least 15 minutes between confirmed shocks, leaving more than two minutes between successive 12-minute trades even at the maximum latency stress.

#### `BIP`

Use six fixed UTC decision blocks:

```text
[00:00,04:00)  [04:00,08:00)  [08:00,12:00)
[12:00,16:00)  [16:00,20:00)  [20:00,24:00)
```

Admit the first eligible confirmation of either sign per block.

Apply the Friday maintenance exclusion and all other session constraints before admission.

\[
\boxed{0\le N_{\text{BIP},d}\le6},
\qquad
\boxed{N_{\text{BIP}}\le1{,}200}.
\]

The six-per-day limit is a frozen portfolio design, not an observed post-filter shock count.

#### Required reporting

Publish separately:

- Uncapped detector confirmations.
- Confirmations passing the session mask.
- Admissions removed by the cap.
- Admitted signals.
- Executed trades.
- Zero-event sessions.
- Admission-time distributions within each block.

A heavily front-loaded admission distribution must be reproduced by the baseline and placebo design.

---

## 3. Era handling and source integrity

### 3.1 Primary unified specification

| Era | UTC dates, inclusive | Complete days | RTH sessions | `refill_ms` | `stale_ms` |
|---|---|---:|---:|---:|---:|
| Fast | 2026-04-03…2026-06-15 | 74 | 50 | 10,000 | 6,000 |
| Slow | 2026-06-16…2026-10-31 | 126 | 90 | 10,000 | 6,000 |
| **Primary combined** | 2026-04-03…2026-10-31 | **200** | **140** | **10,000** | **6,000** |

No era-specific parameter optimization.

Use only the 200 complete book days for the primary universe. Exclude incomplete days in advance rather than truncating them around favorable periods.

Reset state at UTC midnight, consistent with W16-C's daily replay. Require 60 seconds of flow warm-up and the additional historical data needed for volatility matching. No cross-gap forward filling.

### 3.2 Secondary fast-era sensitivity

Freeze:

```ocaml
let fast_sensitivity_config =
  { primary_hl_config with
    refill_ms = 5_000;
    stale_ms = 2_000 }
```

Apply only to the 74 complete fast-era days and 50 associated RTH sessions. Preserve all other thresholds, execution assumptions and admission caps.

W16-C measured approximately 242 uncapped fast-era D-like tradable buys, with planning \(N_{\mathrm{eff}}\) approximately 50–161 under its dependence scenarios.

The new admission cap reduces even the theoretical independent maximum to 100 observations.

**This sensitivity is underpowered.** It may diagnose sampling differences, but cannot replace the unified primary specification.

### 3.3 Slow-era measurement falsifier

Before opening target outcomes, construct a second, stricter source-quality indicator:

\[
J_i =
1\left\{
\begin{array}{l}
E(b_1)\ge u+10s,\\
E(b_1)-E(b_0)\ge70s,\\
\text{at least one distinct valid intermediate book}\\
\text{was known during }(u,d)
\end{array}
\right\}.
\]

This is a measurement-quality sensitivity, not a replacement primary trigger.

Report separately for each era:

- Median and p90 check delay.
- Median and p90 confirmation-book age.
- Median and p90 prior-book age at the reference instant.
- Fraction satisfying \(J_i=1\).
- `stale_prior`, `no_check_book`, `refilled` and `not_aligned` rates.
- Trigger-to-confirmation BTC return.
- Time elapsed between distinct observed books.

**Sharp source-only falsifier:** if fewer than 50% of slow-era structural candidates receive a valid, timely confirmation check, or fewer than 25% of admitted slow-era events satisfy \(J_i=1\), the unified structural measurement is inadequate.

Verdict: **HOLD — measurement failure**, before target access.

These are frozen engineering thresholds, not W16-C observations.

### 3.4 Mandatory `mmrec` aggressor-side cross-check

**Yes: require this before opening targets for a live-transferable Phase 3 claim.**

The `.mli` interprets `mmrec.trades.side = B` as a buyer aggressor. W16-C identifies the cross-check against archive `crossed = true` as unresolved.

On authorized, strictly pre-cutoff overlapping recordings:

1. Match BTC trades by `tid`.
2. Verify exchange event timestamps, price and size using their native precision.
3. Compare recorder `side` with the archive crossed-fill aggressor.
4. Deduplicate before comparison.
5. Report matches, unmatched records, conflicts and coverage by day and sign.

Frozen minimum:

| Requirement | Threshold |
|---|---:|
| Matched unique BTC trades | ≥10,000 |
| Distinct overlapping UTC days | ≥3 |
| Matched trades of each aggressor sign | ≥1,000 |
| Unexplained side disagreements among identity-verified matches | 0 |
| Unexplained conflicting duplicate `tid`s | 0 |

An identified deterministic schema difference may be corrected only before any target outcome access, with a written amendment and complete source-only rerun.

Missing overlap or unresolved mismatches produce **HOLD — schema equivalence unverified**.

No recorder data may be substituted from the protected window.

---

## 4. Sessions, clocks and point-in-time causality

### 4.1 `IBIT` calendar

Use US Eastern civil time with the `et_offset_ms` DST convention. Do not hard-code EST for historical summer sessions.

Start with `Rth_equity nyse_2026_closed`.

Full exchange session:

\[
[09{:}30,16{:}00)\ \mathrm{ET}.
\]

Frozen decision mask:

\[
\boxed{[09{:}35,15{:}45)\ \mathrm{ET}}.
\]

Exclude the opening five minutes, opening auction, closing auction and extended-hours trading.

For the observed research window, the specified NYSE full closures are:

| Date | Closure |
|---|---|
| 2026-04-03 | Good Friday |
| 2026-05-25 | Memorial Day |
| 2026-06-19 | Juneteenth |
| 2026-07-03 | Independence Day observed |
| 2026-09-07 | Labor Day |

Reconcile these dates against the authorized historical exchange calendar before judged use.

**Half-days:** exclude the entire shortened session from the confirmatory universe. Report excluded dates and the resulting complete-session count. Do not silently treat a shortened session as a full day.

Any legitimate calendar discrepancy must be resolved before target access. The expected source universe is W16-C's 140 complete RTH sessions.

Both entry and exit must be strictly inside the same continuous regular session:

\[
09{:}35\le d,
\quad
d+L+H<16{:}00.
\]

For common-sample latency comparisons, determine session eligibility using the maximum latency of 5 s.

The 30-minute secondary horizon receives its own earlier effective last-entry cutoff and overlap mask.

### 4.2 `BIP` calendar

Freeze the following provisional exchange schedule:

\[
\boxed{\text{24x7, excluding Friday }[17{:}00,18{:}00)\ \mathrm{ET}}.
\]

- Saturdays and Sundays are eligible.
- Monday–Thursday have no assumed daily maintenance break.
- Friday's exclusion follows ET and DST.
- In the research window, Friday 17:00–18:00 EDT corresponds to 21:00–22:00 UTC.
- Do not use `Weekly_24_5`.

The `.mli` does not implement this exact session. Phase 3 requires either a new calendar variant or an equivalent verified wrapper around `Always`.

For each proposed trade, require:

\[
[d,d+L+H]\cap \mathcal M=\varnothing,
\]

where \(\mathcal M\) is the union of all maintenance windows and verified exchange closures.

Additionally require the trade to finish within its complete source UTC day for this daily replay specification. The UTC-day boundary exclusion is a research constraint, not an exchange closure.

**Mandatory discrepancy resolution:** W16-C reports a conflicting CFTC filing excerpt. Before `BIP` target acquisition or inference, verify the contract-specific exchange schedule applicable to the historical dates, including effective dates, exceptional closures and funding conventions.

Until reconciled: **HOLD — BIP calendar unverified**.

A materially different historical schedule requires a documented pre-outcome amendment.

### 4.3 Latency ladder

Freeze:

| Label | `latency_ms` | Role |
|---|---:|---|
| L0 | 500 | Optimistic diagnostic |
| L1 | 2,000 | **Primary** |
| L2 | 5,000 | Adverse robustness diagnostic |

For each signal:

\[
t_{\mathrm{entry}}=d+L,
\qquad
t_{\mathrm{exit}}=d+L+H.
\]

The original receipt delay is not removed:

\[
t_{\mathrm{entry}}
=
\max(E(b_1),R(b_1))+\ell+L.
\]

No execution is permitted at the initiation time \(u\), or retrospectively at the confirming book's exchange time.

As a separate source-lag diagnostic, replay with `lag_ms = 2_000` and `latency_ms = 2_000`. Do not combine this diagnostic with the primary sample or select the better result.

### 4.4 Horizons

| Horizon | Milliseconds | Status |
|---|---:|---|
| 5 minutes | 300,000 | Secondary short-decay diagnostic |
| **12 minutes** | **720,000** | **Primary confirmatory horizon** |
| 30 minutes | 1,800,000 | Secondary persistence diagnostic |

For the 30-minute horizon, suppress subsequent entries while the same strategy holds an open position. Do not allow position stacking.

Report the resulting horizon-specific support and counts.

### 4.5 Required causal invariance tests

Before judged replay, synthetic tests must show:

- Changing any future trade or book cannot change an earlier signal.
- A prior book received after the prior-depth reference instant cannot qualify.
- A stale confirmation cannot be relabeled as fresh.
- Missing receipt timestamps cannot be replaced by exchange times.
- Future quote changes cannot change completed earlier executions.
- Entry and exit cannot cross maintenance or session boundaries.
- An excluded or missed execution cannot cause retrospective signal replacement.
- Neither baseline nor structural selection depends on realized target returns.

The existing 79 W16-C synthetic checks support the underlying library; they do not establish these additional wrappers automatically.

---

## 5. Execution and valuation

### 5.1 Primary quote requirements

Use unadjusted executable, two-sided, instrument-specific quotes.

For target quote \(q\):

\[
K_q=\max(q_{\mathrm{event}},q_{\mathrm{receipt}}).
\]

A quote used at execution time \(x\) must satisfy:

\[
q_{\mathrm{event}}\le x,
\qquad
K_q\le x,
\qquad
0\le x-q_{\mathrm{event}}\le2s.
\]

Select the latest eligible known quote, breaking ties deterministically.

Freeze:

```text
quote_stale_ms = 2_000
settle_ms      = 0
min_coverage   = 0.95
```

The zero-settle rule is intentionally stricter than the documented default 1-second exit settlement allowance.

Require:

- Positive bid and ask.
- Ask strictly greater than bid.
- No invalid, halted or non-executable quote condition.
- Sufficient displayed executable size for the frozen order size where size is supplied.
- A consistent instrument, contract and price scale.

Do not use the first quote after the desired execution time to improve a fill.

### 5.2 Historical SIP availability is not historical receipt time

Alpaca Basic's historical SIP access may permit retrospective audit of sufficiently old market observations. Its delayed availability does not establish what a live retail process knew at the original decision instant.

Distinguish:

1. Exchange or SIP event timestamp.
2. Historical dissemination timestamp, if documented and available.
3. The actual local receipt timestamp of a contemporaneous recording.
4. The later retrieval time of a historical API response.

Only genuine, documented historical availability timestamps qualify for the primary receipt-causal test.

A historical retrieval timestamp is not a historical market receipt. A field containing exchange time alone does not establish receipt.

If only exchange timestamps are available:

- Permit a clearly labeled **exchange-time execution proxy** as an exploratory diagnostic.
- Do not grant a receipt-causal Phase 3 PASS.
- Record **HOLD — target availability timestamps unverified**.

This is a potentially binding limitation of the $0 strategy.

### 5.3 Position sizing

| Instrument | Frozen position |
|---|---|
| `IBIT` | 100 shares, long/flat |
| `BIP` | One 0.01 BTC contract, long/short |

No leverage optimization, pyramiding, averaging down or position-size selection based on observed results.

Use actual entry notional for per-trade cost conversion.

### 5.4 Touch-based execution

Let \(s=+1\) for a long and \(s=-1\) for a short.

For a long:

\[
P_{\mathrm{in}}=A_e,\qquad P_{\mathrm{out}}=B_x.
\]

For a short:

\[
P_{\mathrm{in}}=B_e,\qquad P_{\mathrm{out}}=A_x.
\]

Let \(M_e,M_x\) be the corresponding midpoints.

Gross mid-to-mid return:

\[
G=10^4s\frac{M_x-M_e}{M_e}.
\]

Executable touch return:

\[
R_{\mathrm{touch}}
=
10^4s\frac{P_{\mathrm{out}}-P_{\mathrm{in}}}{M_e}.
\]

Spread cost:

\[
C_{\mathrm{spread}}=G-R_{\mathrm{touch}}.
\]

Net return:

\[
\boxed{
Y=
R_{\mathrm{touch}}
-C_{\mathrm{slip}}
-C_{\mathrm{fees}}
-C_{\mathrm{carry}}
}
\]

All terms are in basis points of entry midpoint notional.

The implementation must reconcile touch prices against midpoint-minus-cost accounting. Never subtract the quoted spread twice.

### 5.5 `IBIT` execution key

**Primary retail execution:**

- Actual contemporaneous bid/ask spread.
- 2 bp adverse slippage per leg.
- Approximately 0.24 bp regulatory cost on the sale.
- Verified additional brokerage or exchange costs, if applicable.

Thus:

\[
Y_{\mathrm{IBIT}}
=
R_{\mathrm{touch}}-4.00-0.24-C_{\mathrm{additional}}.
\]

The sale-side cost may be represented as a total 0.24 bp round-trip charge when using a symmetric per-side evaluator.

**Optimistic sensitivity:**

\[
Y_{\mathrm{IBIT,touch}}
=
R_{\mathrm{touch}}-0.24-C_{\mathrm{additional}}.
\]

Optimistic touch-only results cannot qualify for the primary PASS.

### 5.6 `BIP` execution key

Contract multiplier:

\[
m=0.01\ \mathrm{BTC}.
\]

Price increment: $5 index points, equivalent to **$0.05 per contract**.

Entry notional:

\[
V_e=0.01M_e.
\]

#### Route A — IBKR

Planning fee:

\[
c_{\mathrm{fixed}}=\$0.31/\text{side}.
\]

\[
Y_{\mathrm{IBKR}}
=
R_{\mathrm{touch}}
-10^4\frac{0.62}{V_e}
-C_{\mathrm{slip}}
-C_{\mathrm{carry}}
-C_{\mathrm{additional}}.
\]

#### Route B — Coinbase Financial Markets

Planning taker fee:

\[
10\ \mathrm{bp/side}+\$0.15/\text{contract/side}.
\]

For the approximate constant-notional expression:

\[
Y_{\mathrm{CFM}}
=
R_{\mathrm{touch}}
-20
-10^4\frac{0.30}{V_e}
-C_{\mathrm{slip}}
-C_{\mathrm{carry}}
-C_{\mathrm{additional}}.
\]

Use actual leg notionals and applicable rounding in the implementation.

For both routes:

- **Floor diagnostic:** zero additional slippage beyond crossing the actual spread.
- **Judged stress:** one additional adverse tick per leg.
- Include any funding or settlement cash flow actually applicable to the holding interval.
- If the funding schedule or applicable cash flow cannot be reconstructed, do not assume it is zero.

IBKR is the frozen reference route for the secondary `BIP` test, conditional on verification. CFM is a separately reported retail comparison, not a post-outcome route substitution.

### 5.7 Bar-only diagnostic

If authorized history supplies only bars:

- Use finalized one-minute bars.
- Timestamp each bar at its close.
- Assign availability at `close_ms + documented_delay_ms`.
- Never use a bar's final close at its opening timestamp.
- Construct a synthetic two-sided quote with `quote_of_bar`.
- Use the primary retail spread floor and additional slippage assumptions.
- Report the age of each bar-derived mark.

A minute bar does not observe subsecond execution or actual spread.

A delayed SIP bar cannot establish a +0.5 s, +2 s or +5 s executable result.

**Bar-only evidence is incapable of yielding Phase 3 PASS.**

### 5.8 Missing executions and coverage

Freeze the opportunity list before target matching.

- Missing entry: record no fill and zero realized portfolio return for that opportunity.
- Missing exit after an assumed fill: unresolved risk; do not impute a favorable exit or zero P&L.
- Missing or stale required quotes count against coverage.
- No resampling of a different signal to restore coverage.

Require:

\[
\mathrm{coverage}
=
\frac{N_{\mathrm{complete\ paired\ executions}}}
{N_{\mathrm{predeclared\ eligible\ pairs}}}
\ge0.95.
\]

Apply the requirement separately by primary strategy, required comparator, latency and era.

Report:

1. Complete-pair inference.
2. Opportunity-level portfolio results including missed entries.
3. Every exclusion by reason.

Any unresolved open-position exit prevents PASS.

---

## 6. Frozen baselines and structural attribution

### 6.1 Common opportunity infrastructure

All strategies use:

- The same authorized BTC trade source.
- Known-time inputs only.
- Identical session masks, nominal sizing, horizons and execution costs.
- The same deterministic block admission limits.
- Minimum 15-minute separation for primary trades.
- Identical target quote eligibility.

Construct a one-second, known-time BTC decision grid for baseline and control selection.

Let \(P(t)\) be the latest BTC taker transaction price known by \(t\), requiring a transaction in the preceding six seconds. Do not use future interpolation.

Define:

\[
M_{60}(t)
=
10^4\log\frac{P(t)}{P(t-60s)}.
\]

Define signed dollar flow:

\[
F_{60}(t)=\sum_{t-60s<K_i\le t}a_ip_iq_i,
\]

and total aggressive dollar activity:

\[
A_{60}(t)=\sum_{t-60s<K_i\le t}p_iq_i.
\]

Normalized imbalance:

\[
V_{60}(t)=\frac{F_{60}(t)}{A_{60}(t)}.
\]

When required inputs are missing, the grid point is ineligible.

### 6.2 Point-in-time volatility matching

Define the trailing BTC volatility scale using the 15 completed one-minute returns preceding the current 60-second signal window:

\[
v(t)=
\sqrt{
\frac1{15}
\sum_{k=1}^{15}
M_{60}(t-60k\,s)^2
}.
\]

Require all 15 returns to be valid.

Define the volatility regime:

\[
b_v(t)
=
\left\lfloor
\log_2\left(\max(v(t),1\text{ bp})/1\text{ bp}\right)
\right\rfloor.
\]

These bins are fixed analytically. No target-derived quantiles.

The volatility warm-up means the first 16 minutes of a UTC day may be unavailable for matched testing. Count and report this deterministic loss.

### 6.3 B0 — BTC return momentum

**Inputs:** BTC transaction returns and trailing volatility only.

Candidate rule:

\[
|M_{60}(t)|\ge\max(v(t),1\text{ bp}).
\]

Direction:

\[
s_{B0}=\operatorname{sign}(M_{60}(t)).
\]

For `IBIT`, accept positive momentum only. For `BIP`, allow both signs.

Select the first qualifying grid point per admission block, respecting cooldown.

No opposing-depth information, replenishment information or book imbalance may enter B0.

### 6.4 B1 — raw aggressive-flow spike

**Inputs:** signed BTC taker dollar flow only, with common validity, session and matching controls.

Candidate rule:

\[
|F_{60}(t)|\ge\$3{,}000{,}000.
\]

Direction:

\[
s_{B1}=\operatorname{sign}(F_{60}(t)).
\]

Use identical direction and admission rules.

B1 does not inspect:

- Prior book depth.
- Flow-to-book ratio.
- Depletion.
- Replenishment.
- Book imbalance.

Its purpose is to establish whether trading ordinary aggressive flow already captures the entire apparent effect.

### 6.5 S — structural toxicity

S is the Section 2 detector plus the frozen admission rule.

Its only permitted structural information beyond B0/B1 is the contemporaneously available prior-depth, depletion and alignment information defined in Section 2.

### 6.6 Two distinct baseline comparisons

Report both:

**A. Policy comparison**

Each strategy runs independently under its own causal first-admission rule.

Use common day/block opportunity cells. An eligible cell in which a strategy abstains earns zero. Report:

- Net bp per eligible cell.
- Net bp per admitted trade.
- Participation.
- Total net P&L.
- Intraday capital exposure.
- Number of completed positions.

A sparse strategy cannot claim superiority solely because its losing abstentions or missing executions were removed.

**B. Matched-event comparison**

For each admitted S event, identify baseline candidate observations in the same:

- Instrument.
- Session date.
- Fixed admission block.
- Direction.
- Volatility bin.

Choose the candidate minimizing absolute clock-time distance to the S event, excluding candidates whose primary holding interval overlaps the S holding interval.

Break ties by earlier timestamp. Match without replacement within each comparator, processing S events chronologically.

Use the pre-target candidate lists, including non-admitted eligible candidates, for this diagnostic. This is a retrospective matched-control design, not a claimed live baseline trading policy.

No candidate may be selected or rejected using its target outcome.

Freeze matched lists and their hashes before joining outcome data.

For each matched pair:

\[
\Delta_{0,i}=Y_{S,i}-Y_{B0,i},
\qquad
\Delta_{1,i}=Y_{S,i}-Y_{B1,i}.
\]

The two matched differences must be evaluated on their common-support intersection for the primary confirmatory comparison.

Also report unmatched counts and the full policy comparisons.

---

## 7. The decisive structural falsifier

### 7.1 Why S versus B1 alone is insufficient

A higher-threshold or later-confirmed signal can outperform raw flow simply by selecting:

- Larger BTC price moves.
- More volatile periods.
- Stronger ongoing flow.
- Particular times of day.
- Continuation already visible during the confirmation delay.

A positive S−B1 result alone does not establish order-book toxicity.

### 7.2 Frozen replenishment-control cohort

Construct a parallel shadow detector from the same archive, before target access.

Use the exact primary:

- $3M signed-flow threshold.
- Ratio ≥16.
- Prior-depth definition.
- Confirmation timing.
- Book freshness.
- Direction.
- Alignment threshold.
- Session and measurement-quality rules.

The only classification difference is:

\[
\begin{aligned}
S &: D_{\mathrm{opp}}(b_1)/D_{\mathrm{opp}}(b_0)<0.80,\\
R &: D_{\mathrm{opp}}(b_1)/D_{\mathrm{opp}}(b_0)\ge0.80.
\end{aligned}
\]

\(R\) represents comparable aggressive flow whose opposing depth **did replenish**.

Construct the shadow candidate list prior to the S-only admission cap, and suppress repeated shadow triggers for the same ongoing 60-second episode by retaining its first valid check and imposing a 60-second shadow cooldown.

R must be identified at its own confirmation time, never immediately at the initial trigger.

### 7.3 Matching S to R

For each admitted S observation, require an R candidate of the same:

- Session or UTC day.
- Decision block.
- Direction.
- Volatility bin.

Require non-overlapping 12-minute holding intervals.

Use these additional calipers:

\[
\left|\log\frac{|F_S|}{|F_R|}\right|\le\log 2,
\]

\[
\left|\log\frac{Q_S}{Q_R}\right|\le\log 2,
\]

\[
\left|
\frac{sM_{60,S}(u_S)}{\max(v_S,1)}
-
\frac{sM_{60,R}(u_R)}{\max(v_R,1)}
\right|\le1.
\]

Here and below, volatility and momentum are measured consistently in basis points.

Among remaining candidates, choose the smallest sum of squared normalized differences in:

1. Log absolute trigger flow.
2. Log flow-to-depth ratio.
3. Volatility-scaled signed trigger momentum.
4. Volatility-scaled signed trigger-to-confirmation return.
5. Clock-time difference divided by the admission-block duration.

Use unit coefficients, deterministic chronological processing, no replacement and earlier-candidate tie-breaking.

The matched list is frozen before any target join.

### 7.4 Orthogonalized increment

For each structural/replenished pair, define:

\[
D_i=Y_{S,i}-Y_{R,i}.
\]

At each candidate, compute the following source-only control vector:

\[
X=
\begin{bmatrix}
sM_{60}(u)/\max(v(u),1)\\
sM_{60}(d)/\max(v(d),1)\\
\log(|F_{60}(u)|/3{,}000{,}000)\\
\operatorname{asinh}(sF_{60}(d)/3{,}000{,}000)\\
sV_{60}(d)\\
\log(Q(u)/16)\\
10^4s\log(P(d)/P(u))/\max(v(u),1)\\
\log(\max(v(u),1))\\
(d-u)/1000\\
(d-E(b_1))/1000
\end{bmatrix}.
\]

The last two entries use timestamps in milliseconds, producing seconds.

Estimate by ordinary least squares:

\[
\boxed{
D_i=\beta+\gamma^\top(X_{S,i}-X_{R,i})+\epsilon_i.
}
\]

This is the matched-pair fixed-effect structural regression. Its intercept estimates the replenishment increment after controlling for observed return momentum, raw aggressive flow, initial depth ratio, recent BTC continuation and measurement timing.

Equivalent pooled Frisch–Waugh–Lovell interpretation:

\[
\hat\beta
=
\frac{\sum \widetilde{S}_j\widetilde{Y}_j}
{\sum \widetilde{S}_j^2},
\]

where both variables are residualized on the frozen controls and pair fixed effects.

Implementation requirements:

- No target-dependent selection of controls.
- No regularization or alternate feature set selected after outcomes.
- No deletion of unfavorable pairs.
- No winsorization of primary outcomes.
- Report design rank, leverage and condition number.
- Standardize nonconstant regression columns using source-only paired differences for numerical conditioning without changing the intercept's zero-difference interpretation.
- A rank-deficient or unidentified structural contrast is a HOLD.

**The structural claim requires both \(\overline{D}>0\) and \(\hat\beta>0\), with the inferential requirements in Section 10.**

### 7.5 Source-only common-support gate

Before target access require:

| Requirement | Minimum |
|---|---:|
| Admitted IBIT S events | 100 |
| Distinct represented RTH sessions | 70 |
| S events with both B0 and B1 matches | 70% |
| S events with qualified R matches | 50% |
| S/R matched pairs | 75 |
| Distinct S/R pair dates | 50 |
| Slow-era S/R pair dates | 25 |

These are frozen identification thresholds, not forecasts of achieved sample size.

If the source cannot produce comparable replenished counterexamples, the order-book mechanism cannot be isolated with this design.

**HOLD — insufficient source-side identification.**

No widening of calipers, threshold changes or substitution of an easier baseline after target access.

---

## 8. Retail cost floors

### 8.1 `IBIT`

W16-C inferred an approximate $38–$47 share-price range using pre-window BTC levels and an assumed BTC-per-share conversion. This is a planning approximation, not observed `IBIT` target history.

For a one-cent spread:

\[
C_{\mathrm{spread}}
=
10^4\frac{0.01}{P}.
\]

At the planning range:

\[
C_{\mathrm{spread}}\approx2.1\text{–}2.6\ \mathrm{bp}.
\]

| Component | Round-trip bp |
|---|---:|
| One-cent spread | 2.1–2.6 |
| Slippage, 2 bp per leg | 4.0 |
| Regulatory sale cost | ≈0.24 |
| **Retail planning floor** | **≈6.4–6.9** |
| **Optimistic touch-only floor** | **≈2.4–2.9** |

The original illustrative 8.24 bp execution key used a different price/spread assumption.

Actual observed spreads and verified costs replace the planning approximation in the judged replay.

### 8.2 `BIP`

W16-C's pre-window planning notional:

\[
V\approx \$666\text{–}\$828.
\]

One tick per contract:

\[
C_{\mathrm{tick}}=10^4\frac{0.05}{V}
\approx0.60\text{–}0.75\ \mathrm{bp}.
\]

| Cost component | IBKR | CFM |
|---|---:|---:|
| One-tick spread | 0.60–0.75 bp | 0.60–0.75 bp |
| Round-trip fixed charge | $0.62 | $0.30 |
| Fixed charge in bp | 7.49–9.31 | 3.62–4.50 |
| Percentage taker fee | — | 20 bp |
| **Retail floor** | **≈8.1–10.1 bp** | **≈24–25 bp** |
| Two additional adverse ticks | 1.21–1.50 bp | 1.21–1.50 bp |
| **Stressed planning cost** | **≈9.3–11.6 bp** | **≈25.4–26.8 bp** |

Funding, additional applicable charges and worse-than-one-tick spreads increase these amounts.

The approximately 1–2 bp proposition is a statement about possible spread cost, not retail all-in execution.

No institutional fee schedule, maker rebate, market-making entitlement or negotiated commission enters the retail primary model.

### 8.3 Mandatory attribution table

For every instrument, horizon and latency, report:

| Quantity | Unit |
|---|---|
| Signed gross midpoint return | bp |
| Spread cost | bp |
| Additional slippage | bp |
| Percentage fees | bp |
| Fixed per-contract fees | bp |
| Regulatory costs | bp |
| Funding/carry | bp |
| Net executable return | bp |
| S−B0 | bp |
| S−B1 | bp |
| S−R | bp |
| Residualized structural increment | bp |

A statistically predictable but economically negative midpoint move is not a trading edge.

---

## 9. Statistical power and dependence

### 9.1 Frozen planning assumptions

Retain Run 4/W16-C's planning standard deviation:

\[
\sigma_{\mathrm{paired}}=40\ \mathrm{bp}.
\]

This is **[UNVERIFIED]**, not a measured target-return standard deviation.

For comparability with W16-C, use approximately 80% power and two-sided 5% significance:

\[
z_{0.975}+z_{0.80}\approx2.80.
\]

\[
\boxed{
MDE=\frac{2.80\sigma}{\sqrt{N_{\mathrm{eff}}}}
=\frac{112}{\sqrt{N_{\mathrm{eff}}}}\ \mathrm{bp}.
}
\]

The calculated MDE is for a mean net return or paired incremental effect with the assumed standard deviation. It is not an estimate of the strategy's expected return.

Repeat the planning display at 20 bp and 60 bp by scaling the reported MDE by 0.5 and 1.5 respectively.

### 9.2 Within-session dependence

For event counts \(m_d\) and \(N=\sum_d m_d\), an exchangeable within-session correlation scenario gives:

\[
DEFF=
1+\rho\left(\frac{\sum_d m_d^2}{N}-1\right),
\]

\[
N_{\mathrm{eff}}=\frac{N}{DEFF}.
\]

For equal cluster size \(m\):

\[
N_{\mathrm{eff}}
=
\frac{N}{1+(m-1)\rho}.
\]

The correlation \(\rho\) is not known before target access.

Freeze planning scenarios:

- \(\rho=0\): optimistic independence.
- \(\rho=0.5\): material within-session dependence.
- \(\rho=1\): perfectly correlated within-session events.

Perfect within-day correlation is not an absolute lower bound when there is cross-day dependence.

Report observed within-day paired-return correlation after the authorized replay, together with empirical clustered standard errors.

### 9.3 `IBIT` planning scenarios

The two-event cap makes the 707-event W16-C D estimate inapplicable to the confirmatory strategy.

| Scenario | N | Cluster composition | \(\rho\) | \(N_{\mathrm{eff}}\) | MDE |
|---|---:|---|---:|---:|---:|
| Maximum independent | 280 | 140 × 2 | 0 | 280 | 6.69 bp |
| Maximum, clustered | 280 | 140 × 2 | 0.5 | 186.7 | 8.20 bp |
| Maximum, one effective draw/day | 280 | 140 × 2 | 1 | 140 | 9.47 bp |
| Moderate admissions | 210 | 70 × 1 + 70 × 2 | 0 | 210 | 7.73 bp |
| Moderate admissions | 210 | Same | 0.5 | 157.5 | 8.92 bp |
| Moderate admissions | 210 | Same | 1 | 126 | 9.98 bp |
| Conservative complete pairs | 140 | 70 × 2 | 0.5 | 93.3 | 11.59 bp |
| Conservative complete pairs | 140 | 70 × 2 | 1 | 70 | 13.39 bp |

These are conditional scenarios, not measured post-filter counts.

A realistic conclusion must accommodate further losses from:

- Baseline matching.
- Replenished controls.
- Freshness checks.
- Target availability timestamps.
- Quote coverage.
- Cross-day clustering.

### 9.4 Fast-era sensitivity power

| Scenario | N | \(N_{\mathrm{eff}}\) | MDE |
|---|---:|---:|---:|
| W16-C uncapped D-like independence | 242 | 242 | 7.20 bp |
| W16-C uncapped, ÷1.5 | 242 | 161.3 | 8.82 bp |
| New maximum, independent | 100 | 100 | 11.20 bp |
| New maximum, \(\rho=0.5\) | 100 | 66.7 | 13.72 bp |
| One effective observation/session | 100 | 50 | 15.84 bp |

A five-second structural effect that appears only in this historical subset is weak confirmation evidence.

### 9.5 `BIP` planning scenarios

The 4,584 uncapped D confirmations measured by W16-C are useful for understanding raw supply, not the frozen portfolio's \(N\).

| Scenario | N | Cluster composition | \(\rho\) | \(N_{\mathrm{eff}}\) | MDE |
|---|---:|---|---:|---:|---:|
| Maximum independent | 1,200 | 200 × 6 | 0 | 1,200 | 3.23 bp |
| Maximum, clustered | 1,200 | 200 × 6 | 0.5 | 342.9 | 6.05 bp |
| Maximum, one draw/day | 1,200 | 200 × 6 | 1 | 200 | 7.92 bp |
| Moderate admissions | 600 | 200 × 3 | 0 | 600 | 4.57 bp |
| Moderate admissions | 600 | 200 × 3 | 0.5 | 300 | 6.47 bp |
| Moderate admissions | 600 | 200 × 3 | 1 | 200 | 7.92 bp |
| Conservative complete pairs | 600 | 100 × 6 | 0.5 | 171.4 | 8.55 bp |
| Conservative complete pairs | 600 | 100 × 6 | 1 | 100 | 11.20 bp |

These figures assume eligible historical target coverage exists. W16-C established no such `BIP` history in hand.

### 9.6 Cost floor versus statistical resolution

The effective count needed to resolve an effect of size \(\delta\) under the planning assumptions is:

\[
N_{\mathrm{eff,required}}
=
\left\lceil\left(\frac{112}{\delta}\right)^2\right\rceil.
\]

| Effect size | Required independent-equivalent observations |
|---|---:|
| 2 bp | 3,136 |
| 3 bp | 1,394 |
| 5 bp | 502 |
| 6.4 bp | 307 |
| 6.9 bp | 264 |
| 8.1 bp | 192 |
| 10.1 bp | 123 |
| 24 bp | 22 |
| 25 bp | 21 |

**`IBIT`:** At 40 bp paired SD, even the absolute cap of 280 independent trades cannot reliably detect a 6.4 bp effect. A 6.9 bp effect is distinguishable at that sample size only under nearly independent observations and exceptionally complete support.

The plausible 8.9–13.4 bp MDE substantially exceeds the corrected 6.4–6.9 bp retail cost floor.

**`BIP`:** The additional trading hours may improve resolution, but a 7.9 bp MDE is still close to the lower IBKR retail hurdle. It does not establish that a 7.9 bp gross BTC continuation is profitable.

**CFM:** The high retail hurdle is relatively easy to distinguish statistically precisely because it is economically large. Detectability does not supply the required return.

### 9.7 Gross movement required for a detectable net edge

For a positive net edge with planning MDE \(\delta\), an approximate 80%-power gross-return requirement against cash is:

\[
G_{\mathrm{required}}\approx C_{\mathrm{retail}}+\delta.
\]

Assuming the same 40 bp SD for the net-return endpoint:

| Instrument / route | Planning cost | Illustrative MDE | Gross movement required |
|---|---:|---:|---:|
| `IBIT`, optimistic independent maximum | 6.4–6.9 | 6.69 | 13.1–13.6 bp |
| `IBIT`, 140 effective sessions | 6.4–6.9 | 9.47 | 15.9–16.4 bp |
| `IBIT`, 70 effective sessions | 6.4–6.9 | 13.39 | 19.8–20.3 bp |
| `BIP` IBKR, 200 effective days | 8.1–10.1 | 7.92 | 16.0–18.0 bp |
| `BIP` CFM, 200 effective days | 24–25 | 7.92 | 31.9–32.9 bp |

These are planning thresholds before any additional `BIP` adverse-tick stress or funding charges.

For incremental S−B1 and S−R comparisons, use the paired cost difference and measured paired SD. Do not add the entire retail cost floor a second time if both strategies incur comparable costs.

---

## 10. Frozen inference procedure

### 10.1 Observation units

- `IBIT`: cluster by ET trading session.
- `BIP`: cluster by UTC day.
- Matched comparisons: retain all observations belonging to the same source-day cluster together.
- Include a second, more conservative calendar-week clustering analysis.
- Do not count quotes, books, message rates or contracts as independent opportunities.

### 10.2 Clustered standard error

For scalar paired outcomes \(Z_i\), with mean \(\bar Z\), event count \(N\) and \(G\) represented dates:

\[
U_g=\sum_{i\in g}(Z_i-\bar Z).
\]

\[
SE_{\mathrm{day}}^2
=
\frac{G}{G-1}
\frac{\sum_g U_g^2}{N^2}.
\]

Compute the corresponding week-cluster variance.

For the structural regression, use the finite-sample-corrected cluster sandwich covariance at the same levels.

Freeze:

\[
SE_*=\max(SE_{\mathrm{day}},SE_{\mathrm{week}}).
\]

Use the appropriate represented cluster count for each calculation and take the less favorable of the resulting lower confidence limits.

For the paired mean endpoints:

\[
N_{\mathrm{eff}}
=
\min\left(N,\frac{sd(Z)^2}{SE_*^2}\right).
\]

Report regression precision separately using its coefficient standard error, residual variation and identification diagnostics. Do not present raw regression row count as effective event count.

Non-finite or degenerate standard errors require investigation before a verdict.

### 10.3 Confidence criterion

For each required positive endpoint calculate:

\[
LCB_{95}
=
\min\left(
\hat\theta-t_{0.975,G_d-1}SE_{\mathrm{day}},
\hat\theta-t_{0.975,G_w-1}SE_{\mathrm{week}}
\right).
\]

Require:

\[
\boxed{LCB_{95}>0}.
\]

This is deliberately stricter than simply retaining the library's default `z_survive = 1.645`.

Use the existing evaluator for execution mechanics and descriptive diagnostics. The full pre-registered verdict requires the additional paired comparisons, confidence limits, calendar wrappers and placebo machinery described here.

### 10.4 Minimum inferential support

For each primary net-return and matched-mean endpoint require:

- At least 50 represented RTH dates.
- At least 20 represented calendar weeks.
- Measured \(N_{\mathrm{eff}}\ge50\).
- At least 25 slow-era represented dates for the structural contrast.
- Valid, full-rank residualized design.

The \(N_{\mathrm{eff}}\ge50\) requirement is an absolute minimum for review, not evidence of adequate power for a small edge.

Always report the empirical MDE using observed variance and clustering.

### 10.5 Multiplicity

There is one primary instrument, one primary horizon, one primary latency and one fixed retail cost key.

The primary claim is an **intersection-union test**: every required component must pass. No selection of the most favorable comparator is allowed.

Secondary horizons, latency diagnostics, era tests and `BIP` results are reported as secondary.

Any separately promoted secondary discovery must survive Holm correction across the promoted secondary hypotheses. It cannot be relabeled as the original primary hypothesis.

---

## 11. Placebos and falsification

### 11.1 Deterministic randomization

Freeze the random seed string:

```text
moneymachine|85c5ab32|astra-p2-hl-ibit-bip|v1
```

Generate reproducible pseudo-random rankings by hashing the seed, placebo identifier, replication number, session identifier and timestamp.

Use 9,999 replications.

No seed search.

### 11.2 Random-timestamp placebo

For every admitted structural event, construct an eligible timestamp pool with the same:

- Instrument.
- Session date.
- Admission block.
- Direction.
- BTC volatility bin.
- Session and horizon availability.

Exclude timestamps whose 12-minute holding intervals overlap the actual S trade.

For each replication, sample uniformly from the eligible pool without replacement within the session. Enforce the frozen admission cap and non-overlap constraints.

Construct pools before target P&L joins. Use the same quote-quality, cost and missing-fill rules as S.

Let \(T_{\mathrm{actual}}\) be mean net return of S and \(T_b\) the corresponding randomized mean.

\[
p_{\mathrm{clock}}
=
\frac{1+\sum_{b=1}^{9999}1[T_b\ge T_{\mathrm{actual}}]}
{10000}.
\]

Require:

\[
\boxed{p_{\mathrm{clock}}\le0.025}.
\]

If the matched timestamp pool is unavailable for more than 5% of the tested events, the placebo lacks valid support: HOLD.

### 11.3 Wrong-sign placebo

For `IBIT`:

- Apply the identical S rule to confirmed **sell** shocks.
- Continue to simulate **long/flat `IBIT`**, never a hypothetical unrestricted short.
- Use the same session, cadence, execution and cost rules.
- Compare buy-shock and sell-shock results using common day/block support.

The required ordering is:

\[
\bar Y_{\mathrm{buy\ shock,long}}
>
\bar Y_{\mathrm{sell\ shock,long}}.
\]

Require the buy-minus-sell contrast to have a positive day-clustered 95% lower confidence bound.

For `BIP`, additionally evaluate direction reversal at the identical admitted timestamps with actual opposite-side execution costs.

A wrong-direction strategy that performs equally well or better is evidence against directional toxicity.

### 11.4 Structural-label placebo

For the frozen S/R matched pairs:

- Retain pair membership and the full source-only matching structure.
- Generate a null distribution by sign-flipping pair differences in calendar-week blocks.
- Preserve within-week dependence.
- For the adjusted regression, use a restricted-null cluster wild sign bootstrap of residuals and recompute the structural coefficient.
- Use the frozen 9,999 replications.

Require:

\[
\boxed{p_{\mathrm{structural}}\le0.025}.
\]

The random-clock and structural-label thresholds provide a conservative two-placebo family criterion.

### 11.5 Temporal concentration checks

Report the primary net result and S−R result:

- By fast and slow era.
- By AM and PM admission block.
- By calendar month.
- With each calendar week removed in turn.
- By the \(J_i\) source-quality indicator.

Required:

1. Slow-era mean net S return is positive.
2. Slow-era mean S−R is positive.
3. The combined primary net result remains positive after removal of its single best calendar week.
4. The combined mean S−R remains positive after removal of its single best calendar week.

If the quality-restricted slow-era sample has at least 25 represented dates, its S−R point estimate must also be positive.

Do not delete the June break, July, an unfavorable month or a high-cost session after observing outcomes.

---

## 12. Phase 3 decision gates

### 12.1 Gate 0 — human authorization

All approvals applicable to the instrument must be documented.

- Unresolved approval → **HOLD**.
- Zero-dollar access unavailable → **HOLD**.
- Terms uncertainty alone is not a statistical KILL.

`IBIT` may advance independently of an unresolved `BIP` authorization.

### 12.2 Gate 1A — source-only machinery and identification

**Run before opening any target outcomes.**

| Check | PASS requirement |
|---|---|
| Embargo | Zero accepted out-of-bound records |
| Archive universe | Reconcile W16-C fill/book completeness and 140 expected RTH sessions |
| Aggressor alignment | Section 3.4 cross-check passes |
| Causality | All future-mutation and receipt tests pass |
| Signal implementation | Exact configuration and confirmation semantics reproduced |
| Cadence | Maximum two `IBIT` admissions/session; six `BIP` admissions/UTC day |
| Overlap | Zero overlapping primary positions |
| Slow-era checks | ≥50% timely valid checks |
| Slow-era measurement quality | ≥25% of admissions satisfy \(J_i=1\) |
| Baseline support | Section 7.5 thresholds met |
| Structural controls | S/R matches and regression identification thresholds met |
| Calendar | Applicable session schedule verified |
| Freeze | Source manifest, configuration, event lists, matching lists and code hashes recorded |

**Any failure: HOLD — source or identification failure.**

Do not open targets to discover whether a technically inadequate detector happens to make money.

### 12.3 Gate 1B — target-data machinery

After Gate 1A and human authorization, perform a blinded schema/coverage audit before releasing P&L summaries.

| Check | PASS requirement |
|---|---|
| Target history | Authorized and entirely pre-cutoff |
| Availability timestamps | Documented receipt/dissemination semantics sufficient for the causal claim |
| Instrument identity | Correct symbol, contract, multiplier and historical price convention |
| Quote quality | Valid two-sided eligible quotes |
| Coverage | ≥95% for required arms, comparisons, latencies and eras |
| Open positions | Zero unresolved exits |
| Cost key | Applicable retail fees and execution route verified |
| Funding | `BIP` cash-flow and schedule reconstruction verified |
| Sample | Section 10.4 support thresholds met where measurable before P&L |

**Any failure: HOLD — target machinery failure.**

Historical OHLC alone cannot pass Gate 1B.

### 12.4 Gate 2 — primary economic falsification

Evaluate `IBIT`, 12 minutes, **+2.0 s**, full retail costs.

After the machinery and minimum-support gates pass:

| Observation | Verdict |
|---|---|
| Mean signed gross midpoint return ≤0 | **KILL — no directional signal** |
| Gross positive, mean executable net ≤0 | **KILL — retail cost floor** |
| S policy return per common opportunity cell ≤B0 or ≤B1 | **KILL — policy baseline** |
| Mean matched S−B0 ≤0 | **KILL — momentum explains result** |
| Mean matched S−B1 ≤0 | **KILL — raw flow explains result** |
| Mean matched S−R ≤0 | **KILL — no failed-refill increment** |
| Residualized \(\hat\beta\le0\) | **KILL — no orthogonal structural increment** |

These are pre-registered research termination rules. An operational KILL is not a claim that a confidence interval excluded every possible positive effect.

### 12.5 Gate 3 — latency and era survival

Require:

- At +0.5 s: positive net S and positive S−B1.
- At **+2.0 s**: all Gate 2 point estimates positive.
- At +5.0 s: report all estimates and confidence bounds.
- Slow-era and concentration requirements in Section 11.5.

Frozen verdicts:

| Observation | Verdict |
|---|---|
| Positive at +0.5 s, nonpositive net or structural increment at +2 s | **KILL — latency fragility** |
| Positive pooled result but nonpositive slow-era net or S−R, with required support | **KILL — era dependence** |
| Combined result depends on a single best calendar week | **KILL — concentration** |
| Positive at +2 s but negative at +5 s | Flag **latency-sensitive**; no automatic rescue or reversal of the +2 s verdict |
| Insufficient slow-era identification | **HOLD — era underidentified** |

The +5 s result cannot be substituted for the +2 s primary endpoint.

### 12.6 Gate 4 — inferential confirmation

For PASS, all must be true at the primary +2 s setting:

\[
\begin{aligned}
LCB_{95}(Y_S)&>0,\\
LCB_{95}(\Delta_0)&>0,\\
LCB_{95}(\Delta_1)&>0,\\
LCB_{95}(Y_S-Y_R)&>0,\\
LCB_{95}(\hat\beta)&>0.
\end{aligned}
\]

Additionally:

- Both common-cell policy differences are positive.
- Opportunity portfolio net return, including missed entries, is positive.
- \(p_{\mathrm{clock}}\le0.025\).
- \(p_{\mathrm{structural}}\le0.025\).
- Wrong-sign ordering and its required confidence bound pass.
- All coverage, support and concentration requirements pass.

If the economics and structural point estimates are positive but confidence bounds or effective sample size are insufficient:

**HOLD — inconclusive / underpowered.**

If the wrong-sign point estimate equals or exceeds the correct-sign result, or the structural-label permutation shows an effect no better than the null median:

**KILL — falsification failure**, provided the required placebo support is present.

If placebo evidence is favorable but fails its significance threshold:

**HOLD — placebo evidence insufficient.**

### 12.7 Final verdict hierarchy

Use the following precedence:

```text
1. Authorization, embargo, calendar, schema or coverage invalid
   -> HOLD

2. Minimum support / structural identification inadequate
   -> HOLD

3. Adequately measured primary economics or structural point test fails
   -> KILL

4. Latency, era, concentration or directional falsifier fails
   -> KILL

5. All point tests positive but inferential confirmation incomplete
   -> HOLD

6. Every mandatory primary requirement passes
   -> PASS — advance to independent review
```

PASS means eligible for independent review and a separately authorized forward protocol. It is not authorization to execute live orders.

### 12.8 Secondary `BIP` verdict

Apply analogous economic, structural, latency, coverage and inference rules to the frozen one-contract long/short strategy.

Evaluate the verified IBKR route at the actual spread, actual fixed fees, one additional adverse tick per leg and applicable funding.

Report CFM separately.

`BIP` may independently receive:

- **HOLD — rights/data/calendar/fees unresolved**.
- **KILL — no transferable signal**.
- **KILL — retail contract economics**.
- **HOLD — underpowered**.
- **SECONDARY PASS — independent review required**, subject to the secondary multiplicity rule.

A `BIP` result does not reverse an `IBIT` KILL.

---

## 13. Human pre-flight checklist

**Budget remains $0. No expenditure, account subscription or new recording is presumed authorized.**

| ID | Human decision | Required evidence | Status |
|---|---|---|---|
| H1 | Confirm `data/hl-archive` reuse beyond Study 2 | Written scope covering existing BTC fills and books for this new research purpose | ☐ Pending |
| H2 | Confirm permitted pre-cutoff `mmrec` research access | Authorization for overlapping BTC trade identity and aggressor-side verification | ☐ Pending |
| H3 | Approve free Alpaca Basic account | $0 plan, correct account classification and market-data agreement accepted | ☐ Pending |
| H4 | Confirm permitted historical SIP research use | Storage, retention, research and redistribution conditions; pre-cutoff-only extraction plan | ☐ Pending |
| H5 | Verify SIP history and timestamps | Historical `IBIT` quote coverage and documented timestamp semantics sufficient for Gate 1B | ☐ Pending |
| H6 | Resolve Coinbase CDP §9 | Explicit human decision concerning automated recording before any affected endpoint capture | ☐ Pending |
| H7 | Resolve Coinbase Market Data Terms §3.5 | Permitted algorithmic research, validation, storage and automation scope | ☐ Pending |
| H8 | Verify historical `BIP` schedule | Reconcile Friday maintenance specification with conflicting CFTC excerpt | ☐ Pending |
| H9 | Verify IBKR route | Contract eligibility, US account permissions, API/data entitlement and actual $0.31/side applicability | ☐ Pending |
| H10 | Verify CFM route | Actual introductory taker percentage, fixed contract charge and applicable account tier | ☐ Pending |
| H11 | Verify `BIP` funding and cash flows | Historical funding schedule, settlement treatment and relevant charges | ☐ Pending |
| H12 | Approve Phase 3 freeze | Reviewed configuration, procedure, source-only event hashes and gate report | ☐ Pending |

H1–H5 and H12 govern the primary `IBIT` route.

H6–H11 govern the affected `BIP` work, alongside common source approvals.

The existence of an unauthenticated API does not resolve the recording decision. A data-rights HOLD is not evidence against the economic hypothesis.

---

## 14. Required Phase 3 audit artifacts

Before releasing judged outcomes, preserve:

1. Exact source revision and detector implementation hashes.
2. Approved historical source manifest.
3. Input completeness and embargo tally.
4. `mmrec`/archive aggressor reconciliation.
5. Calendar and timezone fixture results.
6. Frozen configuration values.
7. Raw detector and admission-cap counts by day and era.
8. Confirmation age, delay and rejection distributions.
9. Source-only B0, B1, S and R event lists.
10. Source-only matched-pair lists and common-support diagnostics.
11. Placebo timestamp pools and deterministic seed.
12. Historical target timestamp/schema verification.
13. Quote availability and paired-coverage report.
14. Cost-key verification.
15. Signed Gate 0 and Gate 1 record.

After the judged run, preserve one complete results table rather than selected favorable cells:

```text
instrument
execution_route
era
horizon_ms
latency_ms
source_lag_ms
strategy
cost_key
eligible_sessions
sessions_with_events
raw_confirmations
admitted_signals
eligible_pairs
executed_pairs
coverage
gross_mid_bps
spread_bps
slippage_bps
fixed_fee_bps
percentage_fee_bps
carry_bps
net_bps
delta_b0_bps
delta_b1_bps
delta_refilled_bps
structural_beta_bps
sd_paired_bps
se_day_bps
se_week_bps
n_eff
mde_bps
lcb95_bps
p_clock
p_structural
wrong_sign_difference_bps
verdict
```

Report missing fields explicitly. Do not treat missing metrics as zero.

### Amendment policy

Any alteration to detector thresholds, timing, eras, session masks, baseline definitions, calipers, costs, exclusion rules, statistical thresholds or verdict precedence must be timestamped and justified.

- Before target access: permit a documented replacement pre-registration.
- After target access: classify changed analyses as exploratory and preserve the original frozen result.
- No parameter search using target performance.
- No second confirmatory attempt on the same outcomes under a revised specification.

---

## 15. Final research judgment

### What W16-C established

The Hyperliquid archive is sufficiently dense for a serious source-only experiment. The major discovery is that ordinary aggressive-flow shocks are **too common**, not too rare.

The combination of a strict D-shaped detector and deterministic first-admission caps provides a reproducible opportunity set without pretending an unmeasured numerical threshold has already been calibrated.

### What remains most likely to defeat the hypothesis

1. **The information may already be exhausted.** A 60-second flow measurement followed by at least 10 seconds of confirmation and another 2 seconds of execution latency leaves substantial time for BTC and its US-linked instruments to adjust.
2. **The slow-era book may not resolve replenishment.** At approximately 5.4 seconds per snapshot, the structural feature may be measuring sampled depth or archive timing rather than persistent liquidity failure.
3. **Raw momentum may explain the entire result.** Positive S returns are uninteresting if B0, B1 or matched replenished events reproduce them.
4. **Retail execution may absorb the residual.** `IBIT` requires approximately 6.4–6.9 bp merely to clear the planning floor. `BIP` requires approximately 8.1–10.1 bp through IBKR or 24–25 bp through CFM before additional stress.
5. **The capped historical experiment may be statistically incapable of confirming a modest effect.** At 140 independent-equivalent sessions and 40 bp SD, a roughly 9.5 bp net MDE implies a gross move around 16 bp for an adequately powered `IBIT` result against cash.

The 15-minute cooldown is an event-spacing constraint, not a source-data delay. The 15-minute historical SIP availability restriction is a separate obstacle to reconstructing live receipt-time execution. Neither should be confused with the approximately 5.4-second slow-era archive sampling interval.

**The sharpest falsifier is the matched failed-refill versus replenished-flow contrast at +2 seconds, after conditioning on BTC momentum through confirmation.** If that increment disappears, the evidence supports ordinary crypto-equity co-movement rather than a distinct order-book toxicity mechanism.

The correct outcome may be KILL or HOLD even if a midpoint event study looks impressive.

---

**PHASE 2 STATUS: FROZEN — UNJUDGED**

**PHASE 3 AUTHORIZATION: HOLD pending human pre-flight and source-only Gate 1A.**

**Primary confirmation target: `IBIT` · long/flat · 12 minutes · +2.0 seconds · full retail costs · positive orthogonal replenishment increment.**
