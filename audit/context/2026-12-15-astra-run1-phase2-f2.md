# Astra Run 1 · Phase 2 · Finalist 2 (Persistent Options Demand -> Underlying)

- **Timestamp:** `2026-12-15 05:05 UTC` (`2026-12-15 00:05 EST`)
- **Harness & model:** `opencode run -m openai/gpt-6.3-astra#high` (offline isolated dir `/tmp/astra-p2-f2-options-demand`, zero web search)
- **Grounded in:** [`2026-12-15-astra-run1-gate1-verification.md`](2026-12-15-astra-run1-gate1-verification.md)

---

## 1. Structural Model

**F2 is a conditional dealer-inventory hypothesis. OPRA identifies transactions, but the verified fields do not identify dealer inventory, customer intent, or hedge completion.** The structural model therefore needs explicit identification bounds.

Throughout:

- **[U1]** — [STILL UNVERIFIED] Multi-leg condition-code reliability and disguised packages.
- **[U2]** — [STILL UNVERIFIED] Cross-feed timing, queueing and stream capacity.
- **[U3]** — [STILL UNVERIFIED] Execution costs, dealer hedge timing and residual price impact.
- **[U4]** — [STILL UNVERIFIED] Databento pricing. No calculation below requires it.

Numerical experimental settings below are proposed pre-registration choices, not additional verified facts.

### 1.1 Eligible flow and quote-rule signing

Use the 960-contract universe on one OPRA connection, alongside the SIP equity feed.

| OPRA trade `c` | Structural treatment |
|---|---|
| `I`, `S` | Candidate directional flow |
| `A`–`G` | Reject |
| `a`–`e` | Exclude from primary signal; count separately |
| `f`–`s` | Reject explicit multi-leg and stock-option transactions |
| Anything else | Exclude; count separately |

Excluding `a`–`e` is a conservative experimental restriction, not a claim that these are multi-leg transactions.

For eligible trade \(i\), take the latest causally available quote for the same `S` with quote timestamp strictly preceding trade timestamp. Let \(b_i,a_i,p_i,s_i\) denote bid, ask, trade price and trade size.

Define the midpoint quote rule:

\[
q_i=\operatorname{sign}\left(p_i-\frac{a_i+b_i}{2}\right).
\]

For the structural signal, retain a high-confidence subset:

\[
\widehat q_i=
\begin{cases}
+1 & p_i=a_i,\quad 0<b_i<a_i\\
-1 & p_i=b_i,\quad 0<b_i<a_i\\
0 & \text{otherwise}.
\end{cases}
\]

Inside-spread, outside-spread, locked, crossed, stale, missing and temporally ambiguous observations enter the uncertainty budget rather than contributing signed demand.

**[U2]** Even exact-touch signing is conditional on quote alignment. Exchange timestamps alone do not establish the order in which market participants observed the trade and quote.

**[U1]** A correctly touch-signed `I` or `S` print can still be part of a package.

### 1.2 Self-computed dollar delta

Let the underlying SIP midpoint be

\[
S_i=\frac{bp_i^{\mathrm{SIP}}+ap_i^{\mathrm{SIP}}}{2}.
\]

For each contract, obtain strike \(K_i\), remaining maturity \(\tau_i\), right and multiplier \(m_i\) from the frozen contract definition. These are required inputs, not additional asserted WebSocket fields. The multiplier must be established before computing dollar exposure.

Use a declared zero-rate, zero-dividend Black–Scholes approximation, solving for implied volatility from the option midpoint:

\[
V_{\mathrm{BS}}(S_i,K_i,\tau_i,\widehat\sigma_i)
=\frac{a_i+b_i}{2}.
\]

Then

\[
d_{1i}=
\frac{\ln(S_i/K_i)+\widehat\sigma_i^2\tau_i/2}
{\widehat\sigma_i\sqrt{\tau_i}},
\]

\[
\Delta_i=
\begin{cases}
\Phi(d_{1i}) & \mathrm{call}\\
\Phi(d_{1i})-1 & \mathrm{put}.
\end{cases}
\]

This is a model approximation, not an assertion that these are the true economic deltas.

Reject point estimates with missing inputs, nonpositive remaining maturity or an invalid IV solution. Budget their uncertainty using \(|\Delta_i|\le1\). No vendor-provided 0DTE Greeks are required.

**[U2]** The calculated delta depends on the alignment of the option quote and underlying SIP midpoint.

Define signed dollar-delta demand:

\[
D_i=\widehat q_i s_i m_i S_i\Delta_i.
\]

Thus purchased calls and sold puts generate positive estimated underlying hedge demand; purchased puts and sold calls generate negative demand.

### 1.3 Dealer inventory propagation

Let \(z_i\in[-1,1]\) represent the actual signed fraction of the transaction transferred into dealer inventory, positive when dealers sell options.

The incremental dealer option delta attributable to the observed cohort is

\[
Q_{\mathrm{dealer}}(t)=
-\sum_{t_i\le t}z_i s_i m_i\Delta_i(t).
\]

The corresponding delta-neutral underlying target, in shares, is

\[
H^*(t)=-Q_{\mathrm{dealer}}(t).
\]

Its change decomposes into:

\[
dH^*(t)=
\underbrace{\sum_i z_i s_i m_i\Delta_i(t_i)\,dN_i(t)}
_{\text{new option inventory}}
+
\underbrace{\sum_{t_i<t}z_i s_i m_i\,d\Delta_i(t)}
_{\text{revaluation of existing inventory}}.
\]

Here \(N_i(t)\) is simply the indicator that trade \(i\) has occurred.

This is the exact target-inventory identity for the modeled cohort. Actual hedge execution requires an additional model.

Let \(F_i(u)\in[0,1]\) be cumulative hedge completion after age \(u\). Under a linear hedge-response model:

\[
H_{\mathrm{executed}}(t)=
\int_{t_0}^{t}F_u(t-u)\,dH^*(u).
\]

For an observation window ending at \(t_1\), entry \(E=t_1+60s\), and exit \(T\), the remaining hedge attributable to pre-entry inventory innovations is

\[
\boxed{
H_{\mathrm{remaining}}(E,T)=
\int_{t_0}^{E}
[F_u(T-u)-F_u(E-u)]\,dH^*(u)
}
\]

**[U1, U3]** Neither \(z_i\) nor \(F_i\) is observable from the verified feed. In particular, \(z_i=\widehat q_i\) is an assumption, not an identity.

If dealers complete their hedges before entry, this remaining-flow term is zero regardless of the magnitude of historical options demand.

### 1.4 Explicit ambiguous-flow bounds

At entry, re-mark the cohort using the current SIP midpoint and the previously computed IVs.

Define:

\[
D=\sum_{\mathrm{trusted}}D_i(E),
\qquad
G=\sum_{\mathrm{trusted}}|D_i(E)|.
\]

Let the maximum ambiguous exposure be

\[
A=\sum_{\mathrm{ambiguous}}
s_i m_i S_E|\Delta_i(E)|.
\]

Use \(1\) in place of \(|\Delta_i|\) wherever delta cannot be computed.

Conditional on trusted signs being correct:

\[
D_{\mathrm{true}}\in[D-A,D+A].
\]

Now suppose a fraction \(\rho\) of trusted **gross dollar delta** is actually attributable to packages whose apparent directional contribution must be removed.

Then a conservative interval is

\[
\boxed{
D_{\mathrm{true}}\in
[D-A-\rho G,\ D+A+\rho G]
}
\]

If contaminated signs may reverse rather than merely disappear, replace \(\rho G\) with \(2\rho G\).

The surviving directional exposure is therefore

\[
\boxed{D_{\mathrm{robust}}=(|D|-A-\rho G)_+.}
\]

The contamination fraction sufficient to destroy directional identification is

\[
\rho_{\mathrm{kill}}=
\frac{(|D|-A)_+}{G},
\qquad G>0.
\]

**[U1, U2]** These are conditional sensitivity bounds. The verified facts provide no upper bound below 100% on disguised packages, nor any guarantee that dealers are the counterparties.

Consequently, the unconditional identifiable lower bound on directional dealer demand is **zero**.

### 1.5 Subtract the already-realized price response

For an equal-dollar underlying/ETF pair, define the signed pair response in basis points:

\[
R(a,b)=10^4
\left[
\frac{S_b-S_a}{S_E}
-
\frac{B_b-B_a}{B_E}
\right],
\]

where \(B\) is the corresponding ETF SIP midpoint. The common entry-price denominators make the response additive across the observation and holding windows.

Let \(d=\operatorname{sign}(D)\).

The response already realized before entry is

\[
R_{\mathrm{pre}}=
d\left[R(t_0,t_1)+R(t_1,E)\right].
\]

Given an estimated total pair-impact coefficient \(\widehat\lambda\), in bp per dollar of directional demand, define:

\[
\boxed{
\widehat R_{\mathrm{remaining}}=
\left[
\widehat\lambda D_{\mathrm{robust}}
-\max(0,R_{\mathrm{pre}})
\right]_+
}
\]

A price move against the predicted direction earns no additional forecast credit.

**[U3]** This is a conservative trading score, not a causally identified decomposition. The observed pair response can include other information and unrelated price movements. A dealer-specific impact estimate cannot be recovered exactly from these feeds.

### 1.6 Contrast with the 20-line baseline

The minimal touch-signed dollar-delta baseline is:

\[
D_{\mathrm{base}}=
\sum_i \widehat q_i s_i m_i S_i\Delta_i,
\qquad
d_{\mathrm{base}}=\operatorname{sign}(D_{\mathrm{base}}).
\]

For a controlled comparison, use identical eligible contracts, entry delay, holding periods and execution assumptions.

| Component | Baseline | Structural F2 |
|---|---|---|
| Exposure | Trade-time signed dollar delta | Inventory re-marked at entry |
| Ambiguous trades | Zero contribution | Adversarial exposure budget |
| Disguised packages | No adjustment | Gross-exposure contamination bound |
| Prior equity response | Ignored | Explicitly subtracted |
| Hedge completion | Implicitly assumes remaining opportunity | Explicit remaining-flow constraint |
| Trading decision | Direction of aggregate demand | Surviving residual impact exceeds costs |

The structural model must beat this baseline **after costs**, rather than merely demonstrate that signed options demand predicts equity returns.

---

## 2. Impossibility / Ceiling Check

### 2.1 Execution-cost floor

For IBKR Pro Fixed, let \(L\) be the per-leg dollar notional and \(n_U,n_B\) the respective whole-share quantities.

With one entry and one exit order per leg:

\[
C_{\mathrm{fixed}}=
\frac{10^4}{L}
\left[
2\max(1,0.005n_U)+
2\max(1,0.005n_B)
\right].
\]

At a hypothetical \(L=\$10,000\), the four-order commission minimum alone is **4 bp** per one-leg notional.

For Tiered, the verified additive per-share components sum to:

\[
0.0035+0.000003+0.00020
=\$0.003703/\mathrm{share}.
\]

The corresponding specified components are:

\[
C_{\mathrm{tiered}}=
\frac{10^4}{L}
\left[
2(0.003703)(n_U+n_B)
+0.0000206\,V_{\mathrm{sales}}
+\mathrm{pass\text{-}throughs}
\right].
\]

A complete Tiered cost cannot be established without the remaining fee amounts.

For aggressive equity execution, the quoted round-trip spread cost is approximately

\[
C_{\mathrm{spread}}=
10^4\sum_{\ell\in\{U,B\}}
\left[
\frac{a_{\ell,E}-b_{\ell,E}}{2M_{\ell,E}}
+
\frac{a_{\ell,T}-b_{\ell,T}}{2M_{\ell,T}}
\right].
\]

Add actual slippage, applicable borrow and financing, and allocate the $99 monthly data subscription when calculating net strategy profitability.

Alpaca's verified zero borrow and margin-interest rules apply only under their stated conditions. They cannot be transferred to IBKR execution.

**[U3]** The verified commissions do not establish an all-in equity execution cost. Retain **11.5–17.5 bp** as the supplied round-trip stress range, consistently expressed per one-leg notional. There is no verified basis for tightening it.

### 2.2 Maximum remaining impact

Define:

- \(J\): hypothetical maximum gross directional impact before package cancellation and hedge completion, in bp.
- \(\pi\): fraction of that directional impact eliminated by package netting.
- \(u\): maximum fraction of surviving impact executable after entry.
- \(\epsilon\): bound on unrelated signed pre-entry pair movement.

Under positive, linear, non-reversing hedge impact:

\[
J_{\mathrm{post}}\le u(1-\pi)J.
\]

Accounting also for the response already observed:

\[
\boxed{
J_{\mathrm{post}}\le
\left[
\min\left\{
u(1-\pi)J,\;
(1-\pi)J-[R_{\mathrm{pre}}-\epsilon]_+
\right\}
\right]_+
}
\]

The minimum avoids counting the same completed hedge impact twice.

**[U1, U3]** This is a conditional ceiling. For heterogeneous hedge-completion rates, \(J\) must bound gross target innovations rather than simply the absolute net signed exposure. Neither a finite empirical impact coefficient nor an unrelated-price-movement bound is verified.

There is therefore **no defensible numerical unconditional ceiling** from Gate 1 alone.

### 2.3 Attempted falsification: packages and rapid internalization

The table below uses a deliberately illustrative **24 bp pre-attenuation** impact budget. It is a stress calculation, not a finding that 24 bp of total impact actually exists.

**[U1, U3] All cells are hypothetical maximum remaining gross bp, before subtracting any additional observed price response.**

| Package cancellation \(\pi\) | 100% remains | 50% remains | 10% remains | 0% remains |
|---:|---:|---:|---:|---:|
| 0% | 24.0 | 12.0 | 2.4 | 0 |
| 25% | 18.0 | 9.0 | 1.8 | 0 |
| 50% | 12.0 | 6.0 | 1.2 | 0 |
| 75% | 6.0 | 3.0 | 0.6 | 0 |
| 100% | 0 | 0 | 0 | 0 |

At a 24 bp initial budget:

- **50% package cancellation alone** leaves at most 12 bp.
- **50% hedge completion alone** leaves at most 12 bp.
- Both together leave 6 bp, below even the optimistic cost assumption.
- **90% hedge completion** leaves at most 2.4 bp, absent package contamination.
- Complete internalization before entry eliminates the modeled edge.

The general break-even requirement, before statistical power, is

\[
\boxed{J>\frac{C}{u(1-\pi)}.}
\]

**[U1, U3] Required initial gross impact:**

| Scenario | At 11.5 bp cost | At 17.5 bp cost |
|---|---:|---:|
| No attenuation | 11.5 bp | 17.5 bp |
| 50% packages or 50% completed | 23 bp | 35 bp |
| 50% packages and 50% completed | 46 bp | 70 bp |
| 90% completed | 115 bp | 175 bp |
| 50% packages and 90% completed | 230 bp | 350 bp |

These requirements increase further once the confirmation wall is included.

### 2.4 Confirmation-wall MDE

Define, over matched opportunities including zero positions:

\[
X_j=P^{\mathrm{net}}_{\mathrm{F2},j},
\]

\[
Y_j=P^{\mathrm{net}}_{\mathrm{F2},j}
-P^{\mathrm{net}}_{\mathrm{base},j}.
\]

The two required endpoints are

\[
\frac{\mu_X}{\sigma_X}>
\frac{3.41}{\sqrt{N_{\mathrm{eff}}}},
\qquad
\frac{\mu_Y}{\sigma_Y}>
\frac{3.41}{\sqrt{N_{\mathrm{eff}}}}.
\]

| \(N_{\mathrm{eff}}\) | Required mean per endpoint |
|---:|---:|
| 25 | 0.682 SD |
| 50 | 0.482 SD |
| 90 | 0.359 SD |
| 180 | 0.254 SD |
| 360 | 0.180 SD |

These are arithmetic conversions of the supplied standard. Calendar days, underlying names and individual trades cannot automatically be counted as independent observations.

In bp, with all quantities expressed on the same sampling and capital basis, the gross ceiling must exceed

\[
\boxed{
\overline J_{\mathrm{post}}>
\overline C+
\max\left(
\frac{3.41\sigma_X}{\sqrt{N_{\mathrm{eff}}}},
\ \mu_{\mathrm{base}}+
\frac{3.41\sigma_Y}{\sqrt{N_{\mathrm{eff}}}}
\right)
}
\]

**[U1, U2, U3]** The actual bp threshold requires prospective estimates of costs, dispersion, baseline profitability and dependence.

If the proposed **18–24 bp is genuinely post-60s gross drift**, the available margin is:

| Post-delay gross drift | Net at 11.5 bp | Net at 17.5 bp |
|---:|---:|---:|
| 18 bp | 6.5 bp | 0.5 bp |
| 24 bp | 12.5 bp | 6.5 bp |

That margin must satisfy **both** MDE requirements. The 18–24 bp cannot simultaneously be treated as verified post-delay drift and as an initial impact budget subject to attenuation.

### 2.5 Ceiling verdict

**F2 is not mathematically disproven, but its economic premise remains unidentified.**

Two fully admissible failure cases produce zero remaining dealer impact:

1. All apparent directional flow is economically neutralized by packages or counterparty netting.
2. Dealers complete the relevant hedge before the mandated entry.

Conversely, Gate 1 does not exclude sufficiently persistent, genuinely directional inventory demand.

**Decision: conditional survival to prospective falsification only.** No profitability conclusion follows from the subscription capacity, condition-code dictionary or commission schedule.

---

## 3. Prospective Kill-Test Spec

### 3.1 Freeze the protocol before collecting data

The following are experimental choices necessary to make the test reproducible.

| Parameter | Pre-registered value |
|---|---|
| Technical gate | 48 consecutive hours containing two complete regular US equity sessions |
| Shadow run | Six subsequent trading weeks |
| OPRA universe | Frozen 960-contract roster |
| OPRA connection | One; explicit subscriptions; MsgPack |
| Equity feed | SIP underlying and corresponding ETF |
| Observation window | 5 minutes |
| Entry | Exactly 60 seconds after observation ends |
| Holding period | 5 minutes |
| Window starts | Every 15 minutes, 09:30–15:45 ET |
| Pair sizing | Equal-dollar, $10,000 intended per leg |
| Primary option conditions | `I`, `S` |
| Maximum quote age | 1 second |
| Timing sensitivity | Nominal alignment and ±1 second |
| Package-removal stresses | 0%, 25%, 50%, 100% |
| Primary pessimistic stress | 50% gross removal plus all ambiguous signs adverse |
| Cost stresses | 11.5 bp and 17.5 bp |
| Execution benchmark | IBKR Pro Fixed commissions plus observed crossed equity spreads |

The 100% contamination case is an identification boundary, not a requirement that a nonzero signal survive complete removal.

Freeze the pair mapping, contract-selection definition, multiplier inputs and expiration handling before collection. Do not retrospectively replace weaker names.

### 3.2 First 48 hours: technical falsification

#### Gate A — Feed integrity [U2]

Record the verified OPRA and SIP fields together with locally generated receive times and processing times. The latter are measurement instrumentation, not asserted vendor fields.

Require:

- Successful subscription to all 960 intended option quote symbols.
- Zero `407 slow client` disconnects.
- Zero `405` or `413` subscription failures.
- Zero unplanned stream disconnects or locally detected message drops.
- No sustained local processing backlog exceeding one second.
- At least 99% of eligible `I`/`S` traded contracts by reported contract volume having a preceding usable option quote and underlying SIP quote within the declared one-second age limit.

Measure event-time versus receive-time differences, quote ages and processing backlog at median, 95th and 99th percentiles, including the busiest observed one-minute interval.

Repeat signing and delta calculation with the declared timing perturbations using only data received by the decision time.

**Kill the implementation** if any hard health requirement fails or the primary directional conclusion reverses under the timing stresses.

Passing this test establishes observed feasibility over these sessions. It cannot prove exchange-clock synchronization or absence of undetectable upstream losses.

#### Gate B — Condition-code integrity [U1]

Produce this distribution for the full sample and separately by option exchange `x` and underlying:

| Bucket | Required measurements |
|---|---|
| `I` | Trade count, contract volume, absolute dollar delta |
| `S` | Same |
| `a`–`e` | Same |
| `f`–`j` | Same |
| `k`–`s` | Same |
| `A`–`G` | Count and contract volume |
| Other/missing | Count and contract volume |

Where delta cannot be computed, report the corresponding conservative exposure bound separately.

For each observation window calculate

\[
|D|,\quad G,\quad A,\quad
\frac{|D|}{G},\quad
\rho_{\mathrm{kill}}.
\]

Also report the fraction of windows retaining direction under each contamination stress.

The observed frequency of explicit multi-leg codes is **not** an estimate of the false-negative rate among `I`/`S` prints. Neither high nor low explicit-tag frequency establishes package completeness.

**Kill the directional premise** if no eligible window survives

\[
|D|>A+0.5G
\]

under every registered timing alignment.

#### Gate C — Remaining-impact falsification [U1, U2, U3]

Use the first session exclusively for calibration.

For each pair, calculate the underlying cohort's signed entry-marked demand \(D_j\), and estimate the nonnegative zero-intercept impact coefficient:

\[
\widehat\lambda_{\mathrm{total}}=
\max\left(
0,
\frac{\sum_j D_jR_j(t_0,T)}
{\sum_j D_j^2}
\right).
\]

Separately calculate

\[
\widehat\lambda_{\mathrm{post}}=
\max\left(
0,
\frac{\sum_j D_jR_j(E,T)}
{\sum_j D_j^2}
\right).
\]

A zero denominator generates no forecast.

These are empirical predictive coefficients, not identified dealer-impact parameters.

Freeze both coefficients after session one. On session two, calculate:

\[
D_{\mathrm{robust},j}
=(|D_j|-A_j-0.5G_j)_+,
\]

\[
\widehat J_j=
\min\left\{
\left[
\widehat\lambda_{\mathrm{total}}D_{\mathrm{robust},j}
-[R_{\mathrm{pre},j}]_+
\right]_+,
\widehat\lambda_{\mathrm{post}}D_{\mathrm{robust},j}
\right\}.
\]

Use the least favorable result across the timing stresses, requiring a common direction.

Enter a structural shadow position only when

\[
\widehat J_j>
\max(17.5,\widehat C_{\mathrm{entry},j}),
\]

where \(\widehat C_{\mathrm{entry},j}\) is the estimated round-trip Fixed commission and crossed-spread cost using entry-time quotes for both sides of the round trip.

At exit, replace estimated spread costs with observed entry and exit crossed-touch costs.

For the pessimistic evaluation use

\[
C_j=\max(17.5,C_{\mathrm{observed},j}).
\]

**[U3]** This remains a paper execution assumption. Displayed touches do not establish executable fills or realized slippage.

The second session must produce:

1. At least one qualifying structural opportunity.
2. Positive aggregate post-delay gross pair response on qualifying opportunities.
3. Positive pessimistic net P&L.
4. Positive incremental pessimistic net P&L versus the matched baseline.

Failure of any condition terminates F2 under this deliberately stringent screening protocol. A two-session rejection is a resource-allocation decision, not a statistically conclusive proof of impossibility.

### 3.3 Six-week pre-registered prospective shadow run

If all three 48-hour gates pass, freeze the calibration coefficients and all decision rules for six weeks.

For every scheduled pair-window, record the following derived quantities:

| Measurement | Purpose |
|---|---|
| Baseline signed dollar delta | Reference prediction |
| \(D,G,A,\rho_{\mathrm{kill}}\) | Directional identification |
| Observation-window pair return | Already-realized response |
| 60-second wait return | Hedge-speed falsification |
| Post-entry pair return | Remaining opportunity |
| Structural and baseline positions | Matched comparison |
| Crossed-touch execution costs | Cost falsification |
| Net and incremental net P&L | Confirmation endpoints |

Both strategies use the same price observations and execution conventions. Include zero-position windows. Allocate the actual subscription expenditure once in each standalone strategy ledger; common expenditure cancels in the incremental comparison.

Do not optimize the observation period, holding period, contamination stress, cost threshold, universe or timing alignment during the run.

#### Primary economic tests

**[U1, U2, U3]**

Calculate the three response components separately:

\[
R_{\mathrm{obs}}=dR(t_0,t_1),
\]

\[
R_{\mathrm{wait}}=dR(t_1,E),
\]

\[
R_{\mathrm{post}}=dR(E,T).
\]

The critical comparison is whether \(R_{\mathrm{post}}\), independently of the apparent response before entry, supports both net endpoints.

A strong observation-window or waiting-period response with insufficient post-entry return is evidence against the tradable hypothesis.

#### Dependence and confirmation-wall projection

Aggregate all matched pair opportunities into common daily portfolio P&Ls, preserving simultaneous cross-name dependence. Then form non-overlapping five-session blocks.

Use the six weekly blocks to estimate endpoint means and dispersions for screening. Do not count the underlying contracts, prints or simultaneous pairs as independent samples.

For each endpoint calculate the required effective sample size:

\[
N_{\mathrm{required},X}
=
\left(\frac{3.41s_X}{\bar X}\right)^2,
\qquad
N_{\mathrm{required},Y}
=
\left(\frac{3.41s_Y}{\bar Y}\right)^2,
\]

provided the corresponding mean is positive.

Project against the number of non-overlapping weekly blocks available in the 90–180-day confirmation period. For a calendar-day interpretation, the optimistic independent-week capacities are 12 and 25 complete weeks, respectively.

**[U3]** These are conditional power projections. Six weeks cannot reliably establish independence, long-run variance or stable execution costs.

### 3.4 Final prospective kill rules

| Failure | Decision |
|---|---|
| 407 disconnect, subscription failure or failed stream-health requirement | Kill implementation |
| Direction disappears under adverse ambiguous signs and 50% package removal | Kill identification |
| Direction reverses under registered timing stress | Kill timing premise |
| Post-60s gross response fails to cover pessimistic costs | Kill economics |
| Structural net P&L \(\le0\) | Kill absolute endpoint |
| Incremental net P&L \(\le0\) | Kill incremental endpoint |
| Either required effective sample size exceeds even the optimistic 180-day block capacity | Kill confirmation feasibility |
| Both endpoints survive, including pessimistic costs and contamination stress, with feasible projected power | Advance to the 90–180-day confirmation wall |

**Final disposition: F2 survives Gate 1 only as a falsifiable hypothesis. Its decisive quantity is pessimistically surviving, incremental post-60s net pair P&L—not observed options volume, apparent dollar delta, or contemporaneous underlying price response.**
