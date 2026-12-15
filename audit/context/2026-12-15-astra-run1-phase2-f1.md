# Astra Run 1 · Phase 2 · Finalist 1 (Sell-Program Exhaustion)

- **Timestamp:** `2026-12-15 05:05 UTC` (`2026-12-15 00:05 EST`)
- **Harness & model:** `opencode run -m openai/gpt-6.3-astra#high` (offline isolated dir `/tmp/astra-p2-f1-sell-exhaustion`, zero web search)
- **Grounded in:** [`2026-12-15-astra-run1-gate1-verification.md`](2026-12-15-astra-run1-gate1-verification.md)

---

## 1. Structural Model

**Hypothesis:** A ≥40 bp five-minute selloff contains a temporary, liquidity-driven component that becomes recoverable when the initiating sell program exhausts. The trade is long the affected stock and short its sector ETF after two minutes of stabilization.

The central identification problem is that SIP data observes transactions and displayed quotations, not parent orders, remaining inventory, trader identity, or fundamental value. Consequently, an exact **model-based exhaustion estimator** is possible; exact identification of actual parent-order completion is not.

All numerical model settings below are proposed pre-registration choices, not verified empirical findings.

### 1.1 Observable state

Let \(S\) denote the stock and \(H\) its sector hedge.

For each valid quote:

\[
m_i(t)=\frac{ap_i(t)+bp_i(t)}{2}
\]

\[
w_i(t)=10^4\frac{ap_i(t)-bp_i(t)}{m_i(t)}
\]

Use the most recent quote with timestamp strictly preceding the observation, subject to:

- \(0<bp<ap\).
- Positive `bs` and `as`.
- Quote age of at most one second.

These are proposed data-quality rules.

For each trade \(k\), infer direction using its price relative to the prevailing midpoint:

\[
\epsilon_k=
\begin{cases}
-1 & p_k<m_S(t_k^-)\\
+1 & p_k>m_S(t_k^-)\\
0 & p_k=m_S(t_k^-)
\end{cases}
\]

Unclassifiable trades receive zero signed volume.

This is a direction **proxy**, not an observed aggressor flag.

Use all valid `T="t"` messages meeting these rules. Retain `c` for audit; the verified facts do not establish condition-code semantics sufficient to justify a specific exclusion list. Corrections and cancels are not new trades. Preserve the original as-observed decision state rather than retrospectively improving signals with later messages.

**[STILL UNVERIFIED]** Actual classification accuracy, condition-related contamination, and the effect of corrections on measured flow.

### 1.2 Sector-residual displacement

Let \(t_0\) be the event time, \(a=t_0-300s\), and \(d=t_0+120s\).

The trigger is:

\[
10^4\left(\frac{m_S(t_0)}{m_S(a)}-1\right)\le-40
\]

Use approximately equal-dollar sector hedging. For target capital \(L\) per leg:

\[
n_i=\left\lfloor\frac{L}{m_i(a)}\right\rfloor
\]

Define positive residual displacement in basis points of one-leg capital:

\[
D(t)=\frac{10^4}{L}
\left[
n_S(m_S(a)-m_S(t))
-n_H(m_H(a)-m_H(t))
\right]
\]

The exact midpoint P&L of the long-stock/short-ETF position between times \(u,v\) is:

\[
G(u,v)=D(u)-D(v)
\]

This avoids confusing a broad sector decline with stock-specific recoverable displacement.

The stabilization condition is:

\[
0<D(d)\le D(t_0)
\]

The original 40 bp stock decline is **not** the available edge. The relevant quantity is residual displacement remaining at execution.

### 1.3 Signed flow, cadence and replenishment

Partition \([a,d]\) into 84 consecutive five-second bins.

#### A. Signed sell pressure

For bin \(j\):

\[
V_j^-=\sum_{k\in j}s_k\mathbf1(\epsilon_k=-1)
\]

\[
V_j^+=\sum_{k\in j}s_k\mathbf1(\epsilon_k=+1)
\]

\[
q_j=\frac{V_j^- - V_j^+}{\bar V}
\]

where \(\bar V\) is the stock's mean five-second classified volume over the preceding 20 sessions in the corresponding time-of-day window.

Positive \(q_j\) denotes net selling.

#### B. Clip-cadence proxy

\[
N_j=\sum_{k\in j}\mathbf1(\epsilon_k=-1)
\]

For a window \(W\):

\[
\nu(W)=\frac{\sum_{j\in W}N_j}{5|W|}
\]

Define:

- \(W_A=[t_0-60s,t_0)\)
- \(W_E=[d-60s,d)\)

Then:

\[
C_{\text{slow}}=
\frac{\nu(W_E)}{\nu(W_A)}
\]

A ratio below one indicates slowing sell-print arrivals.

Separate prints cannot be assumed to represent separate parent-order clips. This measures observable sell-print cadence only.

#### C. Bid replenishment

For the first classified sell in each five-second bin occurring at least one second before that bin ends, observe the subsequent one-second quote sequence.

Define:

\[
R_j=
\mathbf1\left\{
\begin{array}{l}
\text{bid price remains unchanged throughout the interval}\\
\text{and at least one consecutive quote update}\\
\text{increases displayed bid size}
\end{array}
\right\}
\]

Omit bins without an eligible sell or complete quote coverage from this statistic.

\[
R(W)=\frac{\sum_{j\in W}R_j}
{\#\text{eligible replenishment observations in }W}
\]

\[
\Delta R=R(W_E)-R(W_A)
\]

This deliberately uses relative changes in `bs`, avoiding an unverified conversion from round lots to executable shares.

**[STILL UNVERIFIED]** The empirical replenishment rate, accessible displayed liquidity, hidden liquidity, and whether replenishment survives an attempted execution.

### 1.4 Structural impact-decay model

Decompose observed displacement into permanent and temporary components:

\[
D_j=P_j+I_j
\]

\[
P_j=P_{j-1}+\kappa_{z_j}q_j+\eta_j
\]

\[
I_j=\rho I_{j-1}+\lambda_{z_j}q_j
\]

with:

\[
P_0=I_0=0
\]

\[
\rho=2^{-5/h}
\]

where \(h\) is the temporary-impact half-life in seconds.

The latent regime \(z_j\) is:

| Regime | Interpretation | Structural restrictions |
|---|---|---|
| \(A\) | Active sell program | Higher marginal temporary impact and sell cadence |
| \(E\) | Exhausted program | Lower marginal temporary impact, slower cadence, stronger replenishment |
| \(F\) | Fundamental repricing | Permanent displacement; zero modeled temporary impact |

Impose:

\[
\lambda_A>\lambda_E\ge0,\qquad \lambda_F=0
\]

\[
\kappa_A=\kappa_E=\kappa\ge0,\qquad\kappa_F\ge0
\]

The resulting price equation is:

\[
\Delta D_j=
(\kappa_{z_j}+\lambda_{z_j})q_j
-(1-\rho)I_{j-1}+\eta_j
\]

with:

\[
\eta_j\sim\mathcal N(0,\sigma_{z_j}^2)
\]

The observable decay-adjusted marginal-impact estimator is:

\[
\widehat M(W)=
\frac{
\sum_{j\in W:q_j>0}
q_j[\Delta D_j+(1-\rho)\widehat I_{j-1}]
}{
\sum_{j\in W:q_j>0}q_j^2
}
\]

Hence:

\[
C_{\text{impact}}=
\frac{\widehat M(W_E)}{\widehat M(W_A)}
\]

Declining marginal impact corresponds to:

\[
0\le C_{\text{impact}}<1
\]

An undefined or nonpositive denominator provides insufficient evidence.

### 1.5 Order-completion estimator

Model the supplementary observations as:

\[
N_j\mid z_j\sim\operatorname{Poisson}(\theta_{z_j})
\]

\[
R_j\mid z_j\sim\operatorname{Bernoulli}(r_{z_j})
\]

subject to:

\[
\theta_E<\theta_A,\qquad r_E>r_A
\]

Evaluate three competing hypotheses:

- \(H_A\): active throughout all 84 bins.
- \(H_F\): fundamental repricing throughout all 84 bins.
- \(H_{E,\tau}\): active until change point \(\tau\), exhausted thereafter.

Allow \(\tau\in\{60,\ldots,78\}\), requiring at least 30 seconds of post-completion observations.

For each hypothesis, recursively calculate its temporary-impact path and score:

\[
\ell(H)=\sum_{j=1}^{84}
\left[
\log\phi(\Delta D_j;\mu_j,\sigma_{z_j}^2)
+\log\operatorname{Pois}(N_j;\theta_{z_j})
+\log\operatorname{Bern}(R_j;r_{z_j})
\right]
\]

where:

\[
\mu_j=(\kappa_{z_j}+\lambda_{z_j})q_j-(1-\rho)I_{j-1}
\]

Omit missing replenishment terms.

Use equal prior weights across the three hypothesis classes and uniform weights across completion times:

\[
L_E=\frac1{19}\sum_{\tau=60}^{78}\exp[\ell(H_{E,\tau})]
\]

\[
\boxed{
\widehat p_E=
\frac{L_E}{L_E+\exp[\ell(H_A)]+\exp[\ell(H_F)]}
}
\]

This is a normalized model score. Its interpretation as an actual completion probability depends on the observation-model assumptions.

Fit the constrained parameters by maximum mixture likelihood on eligible events from the preceding 252 sessions, separately by pair, selecting \(h\) from:

\[
h\in\{30,60,120,300,600\}\text{ seconds}
\]

Freeze parameters before prospective observation. If the constrained fit cannot distinguish the regimes, the estimator has failed identification.

The conditional temporary-impact estimate is:

\[
\widehat I_E(d)=
\frac{
\sum_\tau e^{\ell(H_{E,\tau})}I_{84}^{(\tau)}
}{
\sum_\tau e^{\ell(H_{E,\tau})}
}
\]

Under completion and zero expected additional signed pressure, expected ten-minute recovery is:

\[
\boxed{
\widehat G_E=
\widehat p_E
\widehat I_E(d)
(1-\rho^{120})
}
\]

This forecast credits only the exhaustion hypothesis.

**Identification limit:** Fundamental news can generate declining sell cadence, declining marginal impact, and replenishing bids. An ongoing program can pause for two minutes. Neither behavior can be uniquely distinguished using these fields. The prospective test must determine whether the model separates economically different outcomes.

### 1.6 Twenty-line sector-residual baseline

The supplied facts do not contain existing baseline source code. The following freezes an explicit 20-line operational baseline using only the same displacement, stabilization, execution clock, hedge and holding period as the challenger.

```text
01  pairs = [(CAT,XLI), (JPM,XLF)]
02  L = 15000
03  hold = 600 seconds
04  delay = 1 second
05  for t0 in each scheduled minute:
06      for (S,H) in pairs:
07          if pair_locked(S,H,t0): continue
08          a = t0 - 300 seconds
09          if invalid_quotes(S,H,a,t0): continue
10          if 10000*(mid(S,t0)/mid(S,a)-1) > -40: continue
11          nS = floor(L/mid(S,a))
12          nH = floor(L/mid(H,a))
13          D(t) = 10000/L*(nS*(mid(S,a)-mid(S,t))
14                         - nH*(mid(H,a)-mid(H,t)))
15          d = t0 + 120 seconds
16          lock_pair_through(d + delay + hold)
17          if invalid_quotes(S,H,d): continue
18          if not (0 < D(d) <= D(t0)): continue
19          enter_long_S_short_H(nS,nH,d+delay)
20          exit_both(d+delay+hold)
```

The challenger uses the identical baseline opportunity set and trades only when:

\[
\boxed{
\widehat p_E\ge0.80,\quad
0\le C_{\text{impact}}<1,\quad
C_{\text{slow}}<1,\quad
\Delta R>0,\quad
\widehat I_E(d)>0
}
\]

All required diagnostics must be defined. There is no additional return predictor.

---

## 2. Impossibility / Ceiling Check

### 2.1 Maximum recoverable impact

Let:

- \(D_*=D(u)\): remaining displacement at actual entry.
- \(\pi\): permanent fraction of that remaining displacement.
- \(f=1-2^{-600/h}\): fraction of temporary impact decaying during the holding period.
- \(A\ge0\): expected additional adverse movement from continued selling or adverse selection.
- \(C\): all-in round-trip pair cost, in bp of one-leg capital.

Assuming no unrelated favorable drift and no overshoot beyond temporary-impact recovery:

\[
\boxed{
\mu_{\text{net}}\le
E[f(1-\pi)D_*^+]-E[A]-E[C]
}
\]

where \(D_*^+=\max(D_*,0)\).

This is a **strategy-specific structural ceiling**, not an unconditional mathematical bound on market returns.

The most optimistic possible ceiling is:

\[
\mu_{\text{net}}\le E[D_*^+]-E[C]
\]

If this is nonpositive, exhaustion cannot pay for execution even with zero permanent impact and instantaneous recovery.

For constant illustrative parameters:

\[
\boxed{\pi_{\max}=1-\frac{C+A}{fD_*}}
\]

If the actual permanent share exceeds this threshold, the trade cannot have positive expected net P&L.

### 2.2 Finite recovery horizon

The following values are mathematical consequences of the proposed decay model, not estimated half-lives.

| Temporary-impact half-life | Recovered in 10 minutes |
|---:|---:|
| 30 s | 99.9999% |
| 60 s | 99.90% |
| 120 s | 96.88% |
| 300 s | 75.00% |
| 600 s | 50.00% |

Waiting two minutes for stabilization also consumes potential recovery. If exhaustion actually occurred at \(t_0\), only:

\[
2^{-120/h}
\]

of its then-existing temporary displacement survives until the decision.

For a 60-second half-life, only 25% remains. A perfectly identified exhaustion event can therefore be economically worthless by entry.

### 2.3 Execution-cost floor

All costs below use \(L\), not \(2L\), as the denominator to remain consistent with residual-return measurement.

#### IBKR Pro Fixed

For four executions—two entries and two exits—the verified commission formula gives:

\[
C_{\text{fixed}}=
\frac{10^4}{L}
\sum_{k=1}^{4}
\min\left(
0.005V_k,\,
\max(1,0.005n_k)
\right)
\]

where \(V_k\) is executed dollar value.

When all four executions incur the $1 minimum:

| Capital per leg | Gross exposure | Round-trip commission | Cost |
|---:|---:|---:|---:|
| $10,000 | $20,000 | $4 | 4.00 bp |
| $15,000 | $30,000 | $4 | 2.67 bp |
| $20,000 | $40,000 | $4 | 2.00 bp |

These are commission floors for the relevant order sizes, not all-in cost estimates. Orders exceeding 200 shares can incur higher commissions.

#### IBKR Pro Tiered

Within the verified monthly volume tier, let \(Q\) be total shares across four executions and \(V_{\text{sell}}\) total sale proceeds.

The listed components sum to:

\[
C_{\text{tiered}}=
\frac{10^4}{L}
\left[
0.0035Q(1+0.000175+0.00056)
+0.000003Q
+0.00020Q
+0.0000206V_{\text{sell}}
+F_{\text{exchange}}
\right]
\]

or:

\[
C_{\text{tiered}}=
\frac{10^4}{L}
\left[
0.0037055725Q+
0.0000206V_{\text{sell}}+
F_{\text{exchange}}
\right]
\]

For approximately \(2L\) in total sale proceeds, the SEC component alone is approximately **0.412 bp**.

**[STILL UNVERIFIED]** Exchange add/remove fees prevent an exact all-in Tiered calculation. The verified components do not establish any additional applicable minimum or maximum for this schedule.

#### Alpaca

For confirmed ETB securities liquidated intraday:

\[
C_{\text{borrow}}=0,\qquad C_{\text{overnight interest}}=0
\]

However:

**[STILL UNVERIFIED]** Specific hedge ETB status and exact FINRA TAF/CAT rates. EOD rounding also prevents an exact isolated per-trade regulatory calculation without the account's daily fee accruals.

Alpaca's verified ETB terms cannot be transferred to an IBKR execution-cost calculation.

### 2.4 Spread and slippage

For entry \(u\) and exit \(v\), the exact quoted-touch crossing cost is:

\[
\begin{aligned}
C_{\text{spread}}=\frac{10^4}{L}\big[
&n_S(ap_S(u)-m_S(u))\\
+&n_H(m_H(u)-bp_H(u))\\
+&n_S(m_S(v)-bp_S(v))\\
+&n_H(ap_H(v)-m_H(v))
\big]
\end{aligned}
\]

For approximately equal-dollar legs:

\[
C_{\text{spread}}\approx
\frac{
w_S(u)+w_H(u)+w_S(v)+w_H(v)
}{2}
\]

Full execution cost is:

\[
\boxed{
C=C_{\text{spread}}+
C_{\text{slippage}}+
C_{\text{commission}}+
C_{\text{regulatory}}+
C_{\text{borrow}}
}
\]

**[STILL UNVERIFIED]** Every numerical spread, capacity, queue, slippage and all-in cost estimate depends on missing execution evidence.

SIP top-of-book quotes alone cannot prove that $10,000–$20,000 per leg was executable at those prices. No defensible finite upper bound on realized slippage is available from the verified facts.

### 2.5 Permanent-impact kill surface

The following is a **hypothetical sensitivity calculation [STILL UNVERIFIED]**, assuming full temporary recovery, zero additional adverse selection and the stated hypothetical all-in costs.

Entries show the maximum tolerable permanent-impact share for positive nominal net P&L.

| Remaining displacement \(D_*\) | Cost 4 bp | Cost 6 bp | Cost 10 bp | Cost 15 bp |
|---:|---:|---:|---:|---:|
| 5 bp | 20% | Impossible | Impossible | Impossible |
| 10 bp | 60% | 40% | Impossible | Impossible |
| 15 bp | 73.3% | 60% | 33.3% | Impossible |
| 20 bp | 80% | 70% | 50% | 25% |
| 30 bp | 86.7% | 80% | 66.7% | 50% |
| 40 bp | 90% | 85% | 75% | 62.5% |

Equality is break-even, not profitability.

For example, if only 10 bp remains after stabilization and execution costs 6 bp, at least 60% of the remaining displacement must be temporary.

If the half-life is 300 seconds:

\[
\pi_{\max}=1-\frac{6}{0.75(10)}=20\%
\]

The strategy then requires at least 80% temporary displacement.

### 2.6 Confirmation-wall impossibility

The verified confirmation standard requires both endpoints to clear:

\[
\operatorname{MDE}_j=
\frac{3.41\sigma_j}{\sqrt{N_{\text{eff},j}}}
\]

where \(j\) denotes:

1. Challenger net P&L.
2. Incremental net P&L over the risk-matched baseline.

Equivalently:

\[
N_{\text{required},j}=
\left\lceil
\left(\frac{3.41\sigma_j}{\mu_j}\right)^2
\right\rceil
\]

| Effective observations | MDE in endpoint SDs |
|---:|---:|
| 20 | 0.763 |
| 30 | 0.623 |
| 45 | 0.508 |
| 90 | 0.359 |
| 180 | 0.254 |
| 360 | 0.180 |
| 720 | 0.127 |

Let \(r_{\text{eff},j}\) denote effective independent observations per confirmation day after selection and dependence adjustments.

For \(T\) confirmation days:

\[
N_{\text{eff},j}=Tr_{\text{eff},j}
\]

The nominal endpoint cannot attain the specified power if:

\[
\boxed{
f(1-\pi)D_*-A-C
<
\frac{3.41\sigma_+}{\sqrt{Tr_{\text{eff},+}}}
}
\]

The permanent-impact ceiling for confirmability becomes:

\[
\boxed{
\pi_{\max,\text{confirm}}=
1-
\frac{
C+A+3.41\sigma_+/\sqrt{Tr_{\text{eff},+}}
}{
fD_*
}
}
\]

For the incremental endpoint, let \(\mu_B^{RM}\) denote baseline net P&L normalized to challenger risk:

\[
\boxed{
f(1-\pi)D_*-A-C-\mu_B^{RM}
<
\frac{3.41\sigma_\Delta}
{\sqrt{Tr_{\text{eff},\Delta}}}
}
\]

Either inequality is sufficient to fail the required confirmation design.

#### Incidence sensitivity

The following scenario is **[STILL UNVERIFIED]**: assume endpoint SD = 20 bp, all-in cost = 6 bp, remaining displacement = 20 bp, immediate full recovery of temporary impact and zero further adverse selection.

| Effective episodes/day | 90-day MDE | 180-day MDE | Max permanent share, 180 days |
|---:|---:|---:|---:|
| 0.25 | 14.38 bp | 10.17 bp | 19.2% |
| 0.50 | 10.17 bp | 7.19 bp | 34.1% |
| 1.00 | 7.19 bp | 5.08 bp | 44.6% |
| 2.00 | 5.08 bp | 3.59 bp | 52.0% |
| 4.00 | 3.59 bp | 2.54 bp | 57.3% |

At a 50% permanent share:

\[
\mu_+\le20(1-0.5)-6=4\text{ bp}
\]

\[
N_{\text{required},+}
=
\left\lceil(68.2/4)^2\right\rceil
=291
\]

That requires:

- **3.23 effective observations/day** over 90 days.
- **1.62 effective observations/day** over 180 days.

If the risk-matched baseline earns 2 bp and incremental SD is also 20 bp:

\[
\mu_\Delta\le2\text{ bp}
\]

\[
N_{\text{required},\Delta}=1,163
\]

That requires **6.46 effective observations/day** over 180 days.

The baseline comparison can therefore kill an apparently profitable strategy.

### 2.7 Ceiling verdict

**F1 is not mathematically disproved by the verified facts, but its economic viability is entirely unresolved.**

Kill it if empirical evidence establishes any of the following:

1. Remaining temporary displacement cannot cover all-in costs.
2. The permanent-impact share exceeds the applicable break-even ceiling.
3. The optimistic nominal edge cannot clear the 180-day MDE at observed effective incidence.
4. The incremental edge cannot clear its separate 180-day MDE.
5. The exhaustion estimator cannot distinguish the regimes prospectively.

The $99/month data subscription is an additional fixed operating expense. Over \(M\) billed months and \(N\) completed trades, its standalone per-trade equivalent is:

\[
C_{\text{data}}=\frac{10^4(99M)}{LN}
\]

At $15,000 per leg and 100 trades per billed month, this is 0.66 bp per trade. It should be charged once to standalone strategy economics, not twice to the incremental comparison.

---

## 3. Prospective Kill-Test Spec

### 3.1 Frozen protocol

| Parameter | Pre-registered specification |
|---|---|
| Universe | CAT/XLI and JPM/XLF only |
| Data | Alpaca SIP trades and quotes |
| Primary notional | $15,000 per leg |
| Cost sensitivity | $10,000 and $20,000 per leg |
| Screening clock | Every whole minute, 10:00–15:45 ET |
| Trigger | Stock return ≤−40 bp over preceding 300 seconds |
| Stabilization | Exactly 120 seconds; \(0<D(d)\le D(t_0)\) |
| Entry | First scheduled observation at \(d+1s\) |
| Exit | Exactly 600 seconds after scheduled entry |
| Hedge | Equal-dollar sector hedge, quantities fixed as in baseline |
| Baseline | Section 1.6 |
| Challenger | Baseline plus frozen Section 1.6 exhaustion rule |
| Primary commission model | IBKR Pro Fixed |
| Execution model | Marketable quoted-touch shadow execution, with additional execution costs separately identified |
| Signal fitting | Frozen before first prospective event |
| Event reuse | No overlapping positions or duplicate triggers within a pair's lock interval |

Signals must use messages received by the decision clock. Exchange timestamps alone must not create artificial hindsight availability.

CAT/XLI and JPM/XLF remain candidate instruments, not verified shortable instruments.

**[STILL UNVERIFIED]** Actual borrow availability, execution capacity, slippage and complete applicable fee treatment.

### 3.2 Exact 48-hour falsification gate

Start at 09:30 ET on the first preselected date for which the next 48 hours contain two complete regular trading sessions.

Freeze the model before the first session. No parameter changes during the gate.

#### Required observations

For each qualifying episode, record or derive:

| Metric | Definition |
|---|---|
| Trigger displacement | \(D(t_0)\) |
| Stabilized displacement | \(D(d)\) |
| Executable-clock displacement | \(D(u)\) |
| Remaining fraction | \(D(d)/D(t_0)\), where defined |
| Marginal-impact ratio | \(C_{\text{impact}}\) |
| Sell-cadence ratio | \(C_{\text{slow}}\) |
| Bid replenishment change | \(\Delta R\) |
| Exhaustion score | \(\widehat p_E\) |
| Estimated remaining impact | \(\widehat I_E(d)\) |
| Gross outcome | \(D(u)-D(v)\) |
| Quoted crossing cost | \(C_{\text{spread}}\) |
| Fixed commission | \(C_{\text{fixed}}\) |
| Optimistic shadow net | \(Y^\circ=G-C_{\text{spread}}-C_{\text{fixed}}\) |
| Cost headroom | \(Y^\circ\), available to absorb remaining costs |

The optimistic result assumes no additional slippage or unresolved charges. It is not verified realizable P&L.

#### Distinct episodes

For the minimum-count gate, merge overlapping \([a,v]\) intervals across both pairs into a single time cluster.

Multiple CAT and JPM declines during the same overlapping market shock count as one distinct episode for this purpose.

Require:

- At least **6 distinct baseline-eligible episodes**.
- At least **3 distinct challenger-selected episodes**.
- At least **2 distinct baseline episodes rejected by the challenger**.

These are operational screening thresholds, not statistically powered sample sizes.

#### Immediate kill thresholds

Kill F1 at the end of 48 hours if **any** condition holds:

| Test | Kill threshold |
|---|---|
| Incidence | Any minimum distinct-episode count fails |
| Identifiability | Frozen constrained model cannot produce distinct regime estimates |
| Measurement | Fewer than 95% of triggered events have complete required decision and execution observations |
| Physical ceiling | \(\overline{D_*^+-C_{\text{spread}}-C_{\text{fixed}}}\le0\) among selected events |
| Nominal economics | Mean challenger \(Y^\circ\le0\) |
| Incremental economics | Risk-matched challenger improvement in \(Y^\circ\le0\) |
| Borrow feasibility | No observed eligible episode has verified short availability for its hedge |
| Execution feasibility | Required quote-size and execution-cost observations cannot support a defensible capacity assessment |

**[STILL UNVERIFIED]** The last two tests require evidence beyond the currently established Gate 1 execution facts. Missing evidence cannot be counted as successful verification.

The gate is deliberately aggressive. Failure constitutes a capital-allocation kill decision, not proof that the population expected return is negative.

Passing authorizes only the longer shadow run.

### 3.3 Pre-registered 2–6 week shadow run

Start a fresh prospective sample immediately after the 48-hour gate. Do not reuse gate observations.

- First interim decision: end of calendar week 2.
- Final decision: end of calendar week 6.
- No early promotion.
- No refitting, threshold optimization, universe expansion or holding-period changes.

#### A. Net outcome

For baseline-eligible episode \(e\):

\[
Y_e=
G_e-C_{\text{spread},e}
-C_{\text{slippage},e}
-C_{\text{commission},e}
-C_{\text{regulatory},e}
-C_{\text{borrow},e}
\]

The same cost methodology applies to both strategies.

**[STILL UNVERIFIED]** Slippage and other unresolved charges must either be measured or covered by a justified conservative bound before an all-in promotion decision. A quoted-touch shadow run alone cannot establish them.

#### B. Risk-matched baseline

Let:

\[
J_e=\mathbf1(\text{challenger selects episode }e)
\]

Estimate \(v_e\), the ex-ante residual-risk scale, as the sample standard deviation of ten-minute equal-dollar sector-residual returns at the same scheduled entry time over the preceding 20 sessions.

Use only information available before the episode.

Let:

\[
n_C=\sum_e J_e
\]

\[
k=\frac{\sum_e J_ev_e}{\sum_e v_e}
\]

The baseline trades every eligible episode. For evaluation, scale its aggregate supplied risk to the challenger's aggregate ex-ante risk.

The nominal endpoint is:

\[
\boxed{
\widehat\mu_+=
\frac{\sum_eJ_eY_e}{n_C}
}
\]

The incremental endpoint is:

\[
\boxed{
\widehat\mu_\Delta=
\frac{
\sum_eJ_eY_e-k\sum_eY_e
}{
n_C
}
}
\]

Both are expressed in bp per challenger trade.

This matching is an evaluation normalization, not a future-informed baseline trading rule.

**Primary metric:** \(\widehat\mu_\Delta\), subject to the mandatory positive nominal endpoint \(\widehat\mu_+\).

#### C. Effective sample size

Account for repeated episodes, cross-pair dependence and serial clustering.

Define:

\[
\widehat\theta_B=
\frac{\sum_eY_e}{\sum_ev_e}
\]

Endpoint contributions:

\[
X_{+,e}=J_e(Y_e-\widehat\mu_+)
\]

\[
X_{\Delta,e}=
J_e(Y_e-\widehat\theta_Bv_e-\widehat\mu_\Delta)
-k(Y_e-\widehat\theta_Bv_e)
\]

Aggregate by trading date:

\[
U_{j,d}=\sum_{e\in d}X_{j,e}
\]

Use a fixed five-session Bartlett-weighted autocovariance adjustment:

\[
V_j=
\sum_dU_{j,d}^2+
2\sum_{\ell=1}^{5}
\left(1-\frac{\ell}{6}\right)
\sum_dU_{j,d}U_{j,d-\ell}
\]

Then:

\[
\widehat\sigma_j^2=
\frac{\sum_eX_{j,e}^2}{n_C}
\]

\[
\boxed{
N_{\text{eff},j}=
n_C\min\left(
1,\frac{\sum_eX_{j,e}^2}{V_j}
\right)
}
\]

Undefined or degenerate variance estimates cannot qualify for promotion.

Both endpoints require:

\[
\boxed{N_{\text{eff},j}\ge30}
\]

This is a minimum shadow-run screening requirement, not the confirmation-wall sample requirement.

#### D. Week-2 stop rules

Stop immediately if any of the following holds:

1. Fewer than 10 distinct challenger-selected episodes.
2. Mean optimistic nominal P&L is nonpositive.
3. Mean optimistic risk-matched incremental P&L is nonpositive.
4. Observed remaining displacement cannot cover measured crossing costs and verified commissions, even under full recovery.
5. Extrapolated effective incidence cannot produce 30 effective observations by week 6.
6. Borrow or execution feasibility remains unverified.

Otherwise continue unchanged through week 6.

#### E. Week-6 promotion rules

Let \(T_s\) be elapsed shadow-run calendar days. Estimate:

\[
r_{\text{eff},j}=\frac{N_{\text{eff},j}}{T_s}
\]

For each endpoint:

\[
N_{\text{required},j}=
\left\lceil
\left(
\frac{3.41\widehat\sigma_j}{\widehat\mu_j}
\right)^2
\right\rceil
\]

\[
T_{\text{required},j}=
\frac{N_{\text{required},j}}{r_{\text{eff},j}}
\]

Promote to the independent confirmation wall only if **all** conditions hold:

- Verified executable borrow and defensible all-in cost treatment.
- At least 95% required observation completeness.
- \(N_{\text{eff},+}\ge30\).
- \(N_{\text{eff},\Delta}\ge30\).
- Positive standalone challenger net P&L after allocated data expense.
- Positive risk-matched incremental net P&L.
- Both endpoint projections satisfy the confirmation requirement within 180 days:

\[
\boxed{
\max(T_{\text{required},+},T_{\text{required},\Delta})
\le180
}
\]

Select the confirmation duration before opening its independent sample:

\[
T_{\text{confirm}}=
\max\left(
90,\,
\left\lceil
\max_j T_{\text{required},j}
\right\rceil
\right)
\]

Otherwise kill F1.

**Final disposition: CONDITIONAL SURVIVOR — eligible for the 48-hour falsification gate, with profitability, execution feasibility and confirmation power still unverified.**
