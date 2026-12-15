# Astra Run 1 · Phase 2 · Finalist 3 (Late Leveraged-ETF Reset Surprise)

- **Timestamp:** `2026-12-15 05:05 UTC` (`2026-12-15 00:05 EST`)
- **Harness & model:** `opencode run -m openai/gpt-6.3-astra#high` (offline isolated dir `/tmp/astra-p2-f3-leveraged-etf`, zero web search)
- **Grounded in:** [`2026-12-15-astra-run1-gate1-verification.md`](2026-12-15-astra-run1-gate1-verification.md)

---

## 1. Structural Model

**Finding:** The exact fund-level reset identity is derivable. The exact remaining stock-market order imbalance at 15:45 ET is not identifiable from Gate 1. The distinction is critical to F3.

### 1.1 Exact cross-issuer reset equation

For fund \(i\) referencing stock \(j\), define:

| Symbol | Definition |
|---|---|
| \(L_i\) | Signed target leverage: \(2,-1,-2\), as applicable |
| \(A_{i0}\) | Prior-close net assets |
| \(E_{i0}\) | Prior-close signed dollar exposure to the underlying |
| \(\beta_{i0}=E_{i0}/A_{i0}\) | Actual starting exposure ratio |
| \(R_j(t)\) | Underlying return from prior close through \(t\) |
| \(F_i(t)\) | Net creation/redemption capital recognized in the reset calculation |
| \(M_i(t)\) | NAV changes beyond starting linear exposure and net capital flows |
| \(K_i(t)\) | Exposure changes beyond passive appreciation of starting exposure |

These are accounting variables, not assertions that corresponding public data fields exist.

**[STILL UNVERIFIED]** Actual point-in-time AUM, exposure ratios, cash balances, swap exposures, reset adjustments and effective AP flows are not established by Gate 1.

Immediately before a hypothetical reset at \(t\):

\[
A_i^-(t)=A_{i0}+E_{i0}R_j(t)+M_i(t)+F_i(t)
\]

\[
E_i^-(t)=E_{i0}[1+R_j(t)]+K_i(t)
\]

The required signed dollar exposure adjustment is:

\[
B_i(t)=L_iA_i^-(t)-E_i^-(t)
\]

Therefore:

\[
\boxed{
B_i(t)=
A_{i0}(L_i-\beta_{i0})
+
A_{i0}\beta_{i0}(L_i-1)R_j(t)
+
L_i[M_i(t)+F_i(t)]
-
K_i(t)
}
\]

This is an exact accounting identity given the defined residuals.

- Cash contributes to NAV but does not automatically contribute underlying-stock delta.
- Swap fair value contributes to NAV; swap dollar exposure contributes to \(E\). They are not interchangeable.
- \(M\) captures residual valuation, financing and other NAV effects.
- \(K\) captures exposure-changing transactions, contractual resets and departures from passive linear exposure.
- Exposure already delivered through an in-kind creation must be reflected in \(K\), avoiding double counting.

The standard formula follows only when \(\beta_{i0}=L_i\) and \(M_i=F_i=K_i=0\):

\[
B_i(t)=A_{i0}L_i(L_i-1)R_j(t)
\]

### 1.2 The 15:25 versus 15:45 surprise

Let \(a=15{:}25\), \(b=15{:}45\), and

\[
r_{\mathrm{late},j}=\frac{P_j(b)}{P_j(a)}-1
\]

Then:

\[
R_j(b)-R_j(a)=[1+R_j(a)]r_{\mathrm{late},j}
\]

At each timestamp, the cross-issuer normalized reset is:

\[
S_j(t)=\frac{\sum_{i\in j}B_i(t)}{ADV_j^\$}
\]

Use dollar ADV for dimensional consistency.

The exact change in the reset requirement is:

\[
\boxed{
\Delta S_j=
\frac{
\sum_{i\in j}
\left[
A_{i0}\beta_{i0}(L_i-1)
[1+R_j(a)]r_{\mathrm{late},j}
+
L_i(\Delta M_i+\Delta F_i)
-\Delta K_i
\right]
}{ADV_j^\$}
}
\]

The naive baseline is:

\[
S_j^{N}=
\frac{
\sum_{i\in j}A_{i0}L_i(L_i-1)r_{\mathrm{late},j}
}{ADV_j^\$}
\]

For prior-close AUM weighting, the structural correction is therefore:

\[
\boxed{
\Delta S_j-S_j^N=
\frac{\sum_i
\left\{
A_{i0}(L_i-1)
[\beta_{i0}(1+R_j(a))-L_i]r_{\mathrm{late},j}
+L_i(\Delta M_i+\Delta F_i)-\Delta K_i
\right\}}
{ADV_j^\$}
}
\]

Two implications:

1. Starting leverage drift cancels as a constant when differencing, but actual exposure still determines sensitivity to the late return.
2. AP flows already known and incorporated at 15:25 do not constitute a new surprise at 15:45. The relevant quantity is the change in effective flow information and associated exposure.

**[STILL UNVERIFIED]** Neither calculation establishes how much of the exposure adjustment remains unhedged at 15:45. The verified closing valuation convention does not establish dealer execution timing.

### 1.3 Explicit observable AP-flow proxy and bound

**[STILL UNVERIFIED — proxy validity and required timely NAV information]**

Conditional on obtaining a valid prior-close per-share NAV \(n_{i0}\) and starting exposure ratio, construct the linear indicative NAV:

\[
\widetilde n_i(s)=n_{i0}[1+\beta_{i0}R_j(s)]
\]

This is a modeled intraday NAV, not an official NAV. It omits unobserved residual valuation effects.

For ETF trade price \(p_{ik}\), trade size \(v_{ik}\), and contemporaneous indicative NAV:

\[
d_{ik}=\frac{p_{ik}}{\widetilde n_i(k)}-1
\]

Define the observable signed-volume proxy:

\[
\widehat q_i(t)=
\sum_{k=09:30}^{t}v_{ik}\operatorname{sgn}(d_{ik})
\]

\[
\widehat F_i(t)=\widetilde n_i(t)\widehat q_i(t)
\]

Positive premiums indicate potential creation pressure; discounts indicate potential redemption pressure.

The proxy satisfies:

\[
|\widehat F_i(t)|\leq \widetilde n_i(t)V_i(t)
\]

where \(V_i(t)\) is cumulative ETF share volume.

**This bounds the proxy, not actual AP flows.** Secondary-market turnover can occur without creations, and AP orders need not correspond one-for-one to contemporaneous secondary-market volume. Gate 1 provides no defensible nontrivial bound on actual net creations from these observables alone.

The verified creation-unit sizes and fees do not resolve that identification problem. Nor do published opening baskets establish intraday order quantities.

### 1.4 Where naive multiplication fails

All examples below are synthetic accounting examples, not observed fund data.

#### Wrong ranking without AP flows

Assume equal \(A_0/ADV^\$\), exact starting leverage, and zero residuals.

| Stock | Leverage | Return by 15:25 | Late return | Naive reset / AUM | Exact surprise / AUM |
|---|---:|---:|---:|---:|---:|
| X | +2 | −5% | +0.50% | +1.00% | +0.95% |
| Y | +2 | 0% | +0.49% | +0.98% | +0.98% |

Naive ranking: **X > Y**.

Structural ranking: **Y > X**.

The naive formula misses the change in dollar exposure accumulated before 15:25.

#### Wrong sign from AP flows

**[STILL UNVERIFIED — synthetic flow shock, assuming no corresponding exposure already delivered]**

| Stock | Leverage | Late return | Naive reset / AUM | Net creation shock | Structural reset / AUM |
|---|---:|---:|---:|---:|---:|
| X | −2 | +0.20% | +1.20% | +1% | −0.80% |
| Y | +2 | +0.50% | +1.00% | 0% | +1.00% |

The naive model predicts buying X more aggressively than Y. The structural calculation predicts selling X.

The fundamental asymmetry is:

\[
L(L-1)>0
\]

for all three leverage types, whereas:

\[
LF
\]

changes sign with leverage and flow direction.

---

## 2. Impossibility / Ceiling Check

### 2.1 Can a 1%-of-AUM AP shock overwhelm the signal?

**[STILL UNVERIFIED — synthetic AP-flow sensitivity, not an empirical flow estimate]**

Assume starting leverage equals target, \(R(15{:}25)=0\), and no offsetting exposure adjustment.

The late return required merely to equal a 1%-of-AUM adverse flow shock is:

\[
|r_{\mathrm{late}}|_{\mathrm{critical}}
=
\frac{0.01|L|}{L(L-1)}
\]

| Leverage | \(L(L-1)\) | Reset from 50 bp late move | Exposure shock from 1% AP flow | Critical late move |
|---|---:|---:|---:|---:|
| +2 | 2 | 1.00% AUM | 2.00% AUM | 100 bp |
| −1 | 2 | 1.00% AUM | 1.00% AUM | 50 bp |
| −2 | 6 | 3.00% AUM | 2.00% AUM | 33.3 bp |

Thus a 1% adverse flow innovation can reverse a substantial mechanical reset signal.

For multiple issuers, define the independent adverse-shock radius:

\[
\boxed{
J_j=\frac{0.01\sum_{i\in j}|L_i|A_{i0}}{ADV_j^\$}
}
\]

Holding exposure offsets fixed, the structural score lies within the synthetic stress interval:

\[
[\widehat{\Delta S_j}-J_j,\widehat{\Delta S_j}+J_j]
\]

A ranking of X above Y survives every such independent shock only if:

\[
\boxed{
\widehat{\Delta S_X}-\widehat{\Delta S_Y}>J_X+J_Y
}
\]

This is a deterministic robustness test. It is not a statistical confidence interval.

### 2.2 Anticipatory hedging and closing liquidity

**[STILL UNVERIFIED — hedge timing, offsetting liquidity and price impact]**

Let:

- \(h\): fraction of the incremental predictable pressure already hedged before entry.
- \(o\): fraction of remaining pressure neutralized by offsetting liquidity or realized outside the trading window.

Under a linear attenuation scenario:

\[
g_{\mathrm{captured}}=(1-h)(1-o)g_{\mathrm{unattenuated}}
\]

| Pre-hedged \(h\) | Offset \(o\) | Capturable fraction |
|---:|---:|---:|
| 0% | 0% | 100% |
| 50% | 0% | 50% |
| 50% | 50% | 25% |
| 75% | 50% | 12.5% |
| 90% | 50% | 5% |
| 100% | Any | 0% |

These are stress scenarios, not measured frequencies.

The execution window creates a particularly serious identification problem:

- Daily rebalancing at or near the close does not establish buying or selling during 15:45–15:59.
- Direxion's NOCP convention establishes valuation timing, not hedge timing.
- A reset concentrated at the closing auction can generate substantial mechanical demand but zero capturable pre-15:59 return.
- A dealer can hedge anticipated AP activity before the strategy enters.

Gate 1 is consistent with **zero remaining tradable pressure**, even when the accounting reset is large.

### 2.3 Costs and confirmation hurdle

Use the supplied \(6.8–12\) bp cost range and \(16–23\) bp 90-day MDE as hurdle assumptions.

**[STILL UNVERIFIED]** Actual borrow availability, executable spreads and closing-window slippage are not established. The verified broker fee schedules alone cannot reconstruct the full cost range.

The confirmation threshold per endpoint is:

\[
m=\frac{3.41\sigma}{\sqrt{N_{\mathrm{eff}}}}
\]

| Horizon | \(N_{\mathrm{eff}}\) | Required standardized mean | Indicative net MDE |
|---|---:|---:|---:|
| 90 days | 35 | 0.576 SD | 23 bp |
| 90 days | 69 | 0.411 SD | 16 bp |
| 180 days | 70 | 0.408 SD | 16.3 bp |
| 180 days | 138 | 0.290 SD | 11.3 bp |

The 180-day figures assume effective sample size doubles and endpoint volatility remains stable.

The absolute gross return hurdle is therefore:

| Horizon | Gross hurdle including costs | Dollar equivalent per $20k leg |
|---|---:|---:|
| 90 days | 22.8–35.0 bp | $45.60–$70.00 |
| 180 days | 18.1–28.3 bp | $36.20–$56.60 |

The two endpoints must be treated separately. Let \(G_S,G_B\) denote structural and baseline gross P&L, and \(C_S,C_B\) their respective costs.

Confirmation requires:

\[
G_S-C_S\ge m_S
\]

and:

\[
(G_S-G_B)-(C_S-C_B)\ge m_D
\]

Equivalently:

\[
\boxed{
G_S\ge C_S+\max(m_S,G_B-C_B+m_D)
}
\]

If both strategies incur identical costs, the incremental endpoint requires the incremental MDE, not another full round of execution costs.

#### Required unattenuated edge

**[STILL UNVERIFIED — conditional attenuation scenarios]**

Using the 180-day hurdles:

| Capturable fraction | Required unattenuated absolute gross edge | Required unattenuated incremental edge, equal costs |
|---:|---:|---:|
| 100% | 18.1–28.3 bp | 11.3–16.3 bp |
| 50% | 36.2–56.6 bp | 22.6–32.6 bp |
| 25% | 72.4–113.2 bp | 45.2–65.2 bp |
| 12.5% | 144.8–226.4 bp | 90.4–130.4 bp |
| 5% | 362–566 bp | 226–326 bp |

At 50% anticipatory hedging and 50% offset, F3 needs an unattenuated incremental advantage of approximately **45–65 bp per observation** over the naive strategy, assuming equal costs and the supplied volatility-based hurdle.

No verified fact establishes that such an advantage exists.

### 2.4 A mathematical kill proof based on disagreement frequency

There is a stronger ceiling that does not require a price-impact estimate.

Let:

\[
D_d=P\&L_{S,d}^{net}-P\&L_{B,d}^{net}
\]

Suppose the two strategies produce identical positions, execution and costs on fraction \(1-q\) of scheduled observations. Then \(D_d=0\) on those observations.

By Cauchy–Schwarz:

\[
E[D]^2\le qE[D^2]
\]

Consequently:

\[
\frac{E[D]}{\sigma_D}\le\sqrt{\frac{q}{1-q}}
\]

Even under the best possible outcome, where every differing observation earns the same positive incremental return, confirmation requires:

\[
\sqrt{\frac{q}{1-q}}\ge\frac{3.41}{\sqrt{N_{\mathrm{eff}}}}
\]

Therefore:

\[
\boxed{
q\ge\frac{3.41^2}{N_{\mathrm{eff}}+3.41^2}
}
\]

| Effective observations | Minimum actionable disagreement frequency |
|---:|---:|
| 35 | 24.94% |
| 69 | 14.42% |
| 70 | 14.25% |
| 138 | 7.77% |

This assumes the confirmation endpoint includes scheduled zero-difference observations and uses the stated effective sample size convention.

**Conditional kill proof:** If structural corrections change executable positions on fewer than **7.77%** of observations, then even the optimistic \(N_{\mathrm{eff}}=138\) scenario cannot clear the incremental confirmation wall. At \(N_{\mathrm{eff}}=70\), the minimum rises to **14.25%**.

Actual required disagreement is higher whenever differing trades have variable or negative incremental outcomes.

Pairwise ranking changes that leave the selected trades unchanged do not count.

### 2.5 Verdict

**F3 is not mathematically killed by Gate 1 alone. It is also not established as profitable or confirmable.**

Four quantities prevent an unconditional ceiling calculation:

1. Actual frequency of actionable structural-versus-naive disagreement.
2. Unobserved AP-flow innovations and associated exposure offsets.
3. Remaining dealer hedge demand after 15:45.
4. Conversion of remaining pressure into executable pre-15:59 returns.

Gate 1 supplies no verified upper bound on the fourth quantity. Consequently, declaring that incremental headroom is necessarily below 11.3–16.3 bp would require inventing an impact coefficient or empirical return distribution.

The disagreement-frequency ceiling provides a valid prospective kill mechanism without doing so.

---

## 3. Prospective Kill-Test Spec

### 3.1 First 48 hours: static and prospective falsification

Start before the first of two consecutive ordinary full trading sessions.

Freeze the original universe, 20-line baseline, ADV convention, position selection, sizing, execution window and cost accounting before collecting observations.

#### Hours 0–6: cross-issuer reconciliation

| Required reconciliation | Pass condition |
|---|---|
| Target leverage | Each included fund's signed target is verified against its applicable disclosure. |
| AUM | Prior-close net assets are reconstructible from information available before the decision. |
| Actual starting exposure | Underlying exposure can be distinguished from derivative fair value and cash. |
| Swap reset | Exposure changes can be distinguished from accounting valuation changes. |
| Holdings freshness | Publication and effective dates establish what was observable at decision time. |
| AP treatment | Recognized flows, where observable, are distinguished from secondary-market turnover. |
| Cross-issuer aggregation | Each fund is included once, with consistent signed exposure and dollar units. |

**[STILL UNVERIFIED]** Gate 1 does not currently establish that this reconciliation is possible for both issuers.

Specific restrictions:

- Do not treat GraniteShares' daily holdings-file existence as proof of timely delivery.
- Do not assume a valid current Direxion holdings URL.
- Do not treat opening baskets as actual portfolio positions or executed AP orders.
- Do not assume GraniteShares accepts orders until 16:00.
- Do not infer missing swap notional from swap fair value.

**Kill condition:** If the actual-exposure model cannot be constructed prospectively across the required issuers from timely information, terminate F3 as specified.

#### Hours 6–48: two-session paired capture

At both 15:25 and 15:45 ET:

1. Freeze the contemporaneous SIP observations.
2. Calculate the naive score using the unchanged baseline.
3. Calculate the structural score using the reconciled information available at that timestamp.
4. Calculate the premium/volume AP proxy.
5. Preserve the timestamped inputs and both rankings before observing subsequent returns.

Measure three disagreement rates:

\[
q_{\mathrm{rank}}=
\frac{\text{reversed comparable stock pairs}}
{\text{comparable stock pairs}}
\]

\[
q_{\mathrm{sign}}=
\frac{\text{opposite-sign stock scores}}
{\text{comparable stock scores}}
\]

\[
q_{\mathrm{trade}}=
\frac{\text{observations with different executable positions}}
{\text{scheduled observations}}
\]

Only \(q_{\mathrm{trade}}\) directly supports the incremental confirmation ceiling.

#### Synthetic AP-flow falsification

**[STILL UNVERIFIED — synthetic stress only]**

For each issuer/fund, perturb the estimated late flow innovation by:

\[
\epsilon_i\in[-0.01A_{i0},+0.01A_{i0}]
\]

Recompute structural rankings using:

\[
\Delta S_j^{stress}
=
\widehat{\Delta S_j}
+
\frac{\sum_{i\in j}L_i\epsilon_i}{ADV_j^\$}
\]

Test:

- Zero AP-flow innovation.
- The specified premium/volume proxy.
- Independent adverse 1%-of-AUM creation/redemption shocks.

A structural ordering is shock-robust only when its score separation exceeds the combined adverse-shock radii. For selected trades, check all comparisons necessary to preserve their selection.

**48-hour advancement rule:** Require all three:

1. Successful cross-issuer point-in-time reconciliation.
2. At least one executable structural-versus-baseline disagreement.
3. At least one such disagreement surviving the independent 1% AP-flow shocks.

Otherwise stop under this conservative screening rule. Two sessions are insufficient to establish a population disagreement rate; this is an operational rejection gate, not a statistical proof.

### 3.2 Pre-registered prospective shadow run

**Duration:** Fixed six-week maximum, with a two-week operational checkpoint. No parameter changes or retrospective replacement of failed observations.

| Item | Pre-registration |
|---|---|
| Universe | Original F3 universe |
| Baseline | Unchanged 20-line \(L(L-1)\) implementation |
| Structural model | Section 1 equations and frozen AP proxy |
| Signal timestamps | 15:25 and 15:45 ET |
| Entry | First executable opportunity strictly after the 15:45 observation |
| Exit | By 15:59 ET |
| Sizing | $20,000 per leg |
| Borrow | Contemporaneous eligibility and applicable locate expense |
| Costs | Same accounting convention for both strategies; report 6.8 and 12 bp scenarios |
| Primary endpoint | Structural net P&L |
| Incremental endpoint | Structural net P&L minus baseline net P&L |
| Stress | Independent ±1%-of-AUM AP-flow innovations |

**[STILL UNVERIFIED]** Borrow eligibility, obtainable execution prices, slippage and AP-proxy validity must be measured prospectively. Missing execution information cannot be recorded as a zero-cost fill.

Record both strategies on the same scheduled observations, including identical-position days. Do not substitute closing-auction returns for returns executable by 15:59.

#### Two-week checkpoint

Terminate immediately for:

- Unresolved point-in-time holdings or exposure failures.
- Inability to establish executable short availability or paired execution.
- Evidence that structural calculations require information arriving after the decision timestamp.

Otherwise continue to the frozen six-week endpoint.

#### Six-week decision

Compute:

\[
\widehat z_S=\frac{\overline{P\&L_S^{net}}}{s_S}
\]

\[
\widehat z_D=\frac{\overline{P\&L_S^{net}-P\&L_B^{net}}}{s_D}
\]

Report actionable disagreement and shock-robust disagreement separately.

| Test | Reject F3 if |
|---|---|
| Absolute economics | Mean structural net P&L is nonpositive at 12 bp costs. |
| Incremental economics | Mean incremental net P&L is nonpositive under consistent cost accounting. |
| Disagreement ceiling | Observed actionable disagreement is below 7.77%, using the optimistic 180-day projection. |
| Confirmation feasibility | Either projected standardized endpoint is below \(3.41/\sqrt{138}=0.290\). |
| AP robustness | Positive incremental economics disappear under the specified adverse 1% flow stress. |

These are prospective screening decisions. The six-week estimates do not themselves prove that future disagreement rates or return distributions are bounded by the observed values.

**Advance only if every screen passes.** Reserve the actual 90–180-day confirmation for the joint positive net and incremental net P&L endpoints, each clearing \(3.41/\sqrt{N_{\mathrm{eff}}}\) standard deviations under the unchanged Confirmation Wall Standard.
