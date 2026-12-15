# Astra Run 2 Phase 2 · Form 4 Economic-Intent Reconstruction (Insider Selling)

- **Timestamp:** `2026-12-15 10:58 UTC` (`2026-12-15 05:58 EST`)
- **Base revision:** `main` after landing W14-B (`audit/context/2026-12-15-form4-selling-blind-audit.md`)
- **Harness & model:** `opencode run -m openai/gpt-6.3-astra#high` (offline isolated dir `/tmp/astra-p2-form4-selling`, `task-641`)
- **Disposition:** **HOLD at `$0` structural audit** — reject standalone Side A (mechanical relief); prioritize `$0` Item 408 prior-disclosure + Oct 26–30 off-peak audit on Side B (fresh 91–96d cooling-off first trades).

---

## 1. Structural Model & Economic Mechanism Analysis

**Verdict: retain the structural model, but reclassify the investment hypothesis.** W14-B establishes meaningful classification improvement. It does not establish tradable alpha. The dominant prospective opportunity is fresh-plan execution surprise, rather than mechanical-sale relief.

| | Side A — Long mechanical relief | Side B — Short fresh-plan execution |
|---|---|---|
| Blind incidence vs. V1 | 7/150 (4.7%) | 16/150 (10.7%) |
| Economic hypothesis | Investors mistake compulsory or economically insignificant dispositions for distribution | Investors systematically disregard informative selling because it carries a 10b5-1 designation |
| Required mispricing | Initial overreaction followed by reversal | Incremental negative information followed by underreaction |
| Principal failure | Sophisticated investors already recognize withholding and exposure | Plan adoption was already public; execution is anticipated |
| Structural weakness | Sell-to-cover regex absorbs much of the opportunity | September cooling-off concentration may inflate incidence |

The incidences are percentages of **all audited bundles**, not of the 44 V1 alerts. Furthermore, avoiding an erroneous short is economically different from initiating a profitable long.

### The Item 408 problem

Under the amended SEC rules, the officer/director cooling-off period ends at the later of:

- 90 days following adoption or qualifying modification; and
- Two business days following disclosure of the relevant quarter's financial results.

The period is capped at 120 days. Consequently, 91–96 days is suggestive of immediate eligibility, but eligibility must be reconstructed individually.

Item 408(a) generally discloses the insider, adoption date, duration and aggregate securities covered, excluding pricing terms. Quarterly disclosure can therefore precede execution substantially. Form 4 subsequently identifies actual execution through its transaction information, plan checkbox and adoption-date disclosure.

| Information available before Form 4 | Remaining potential information |
|---|---|
| Adoption, duration and total quantity already disclosed | Actual execution, realized quantity, timing and possible satisfaction of undisclosed price conditions |
| Adoption disclosed, immediate execution predictable | Little incremental surprise |
| No matched earlier public disclosure | Potentially substantial information, subject to verification |
| Execution already anticipated and absorbed | No informational trading edge |

**The surviving Side B hypothesis is execution surprise conditional on prior disclosure.** A fresh plan may embody discretionary intent at adoption while its subsequent execution is entirely mechanical. The 180-day cutoff is a research heuristic, not an SEC distinction.

### Reconstruction and lookahead controls

- Apply W14-B fixes: date-before-verb (`DXCM`), `<remarks>` (`BNTX`), `MM-DD-YYYY`, net-shares-issued treatment (`ZIM`) and bare `\bgift` recognition. Require transaction-specific linkage before suppressing sales.
- Deduplicate joint/group filings; reconstruct direct, indirect and derivative economic exposure without double-counting underlying shares.
- Absorb linked M/X/C/vesting activity within ±5 transaction days **only from filings already received at decision time**.
- Establish first observed execution and plan age using point-in-time information. Treat incomplete history as unknown. Never retroactively apply amendments or subsequently received filings.

The frozen audit's zero detected lookahead is encouraging, but prospective cross-filing reconstruction still requires an explicit receipt-time cutoff.

## 2. Explicit Impossibility / Ceiling Check

### Break-even economics

Let \(g\) be expected gross directional return in basis points and \(c\) round-trip friction.

\[
E[\text{net}]=g-c,\qquad c\in[27,50]\text{ bp}.
\]

| Strategy | Gross break-even | Simple annualized gross hurdle, 1/2/3 sessions |
|---|---:|---:|
| Long vetoes | 27–50 bp | 68.04–126% / 34.02–63% / 22.68–42% |
| Short fresh plans | 27–50 bp | Same |
| Combined, per dollar of gross exposure | 27–50 bp | Same |

Annualization assumes continuous full deployment, \(252c/h\) bp for \(h\) holding sessions. Actual portfolio annualization requires turnover and capital utilization. A simultaneous equal-dollar long/short pair costs 54–100 bp per dollar on **one** side.

### Statistical ceiling

Using the supplied Run 2 calibration:

\[
K=0.097\sqrt{1238}=3.413,
\qquad
N_{\min}=\left\lceil\left(\frac{3.413\sigma}{g-c}\right)^2\right\rceil.
\]

For \(g\le c\), no finite sample establishes positive expected profitability. At the original \(0.097\sigma\) net target, each independently tested strategy requires approximately **1,238 effective observations**.

The following projections assume 619 effective **candidate bundles** per 90 days, proportional incidence and no additional clustering or eligibility losses. This interpretation of 619 is conditional; its underlying population was not specified.

| Strategy | \(N_{\rm eff}\) 90d / 180d | MDE 90d / 180d | Required gross bp 90d / 180d |
|---|---:|---:|---:|
| A: long vetoes | 29 / 58 | .635σ / .449σ | 191–246 / 143–189 |
| B: short fresh plans | 66 / 132 | .420σ / .297σ | 135–180 / 104–142 |
| A+B pooled | 95 / 190 | .350σ / .248σ | 117–158 / 91–127 |

Gross hurdles scale the supplied 25–30 bp net MDE by the inverse square root of sample size, then add costs. They are **detectability hurdles**, not forecasts or accounting break-even returns.

At the original target effect, the required candidate-bundle populations over the confirmation window are:

- **A:** 26,529.
- **B:** 11,607.
- **Combined:** 8,074.

Borrow exclusions, V2 improvements, disclosure filtering and correlated issuer events can reduce effective counts further. The pooled calculation assumes independent event trades, not matched simultaneous pairs.

### Explicit kill proofs

**A — Mechanical vetoes:** If identifying mechanical sales merely eliminates negative information and produces zero subsequent directional drift, buying loses exactly 27–50 bp in expectation. Avoiding the baseline short can nevertheless save its transaction costs. Classification value therefore does not imply long alpha.

**B — Prior disclosure:** Let \(d\) be the fraction of eligible fresh executions already disclosed, with gross short returns \(g_D,g_U\) for disclosed and undisclosed events.

\[
(1-d)g_U+dg_D>c.
\]

If prior disclosure completely absorbs the signal (\(g_D=0\)):

| Previously disclosed | Required gross return on undisclosed events if trading all |
|---|---:|
| 50% | 54–100 bp |
| 75% | 108–200 bp |
| 90% | 270–500 bp |
| 100% | Impossible |

Trading only undisclosed events restores ordinary break-even costs but multiplies available Side B observations by \(1-d\), before borrow exclusions.

**Combined:** At the observed incidence weights and equal trade notionals,

\[
7g_A+16g_B>23c.
\]

If mechanical relief has zero gross drift, Side B must earn **38.8–71.9 bp gross** merely to subsidize the combined strategy.

**Conclusion:** The supplied facts disprove adequate power at the original effect size under proportional candidate thinning. They cannot disprove arbitrarily large alpha without returns or an independently established upper bound. Side A is particularly unattractive as a standalone strategy. Side B survives narrowly as an execution-surprise hypothesis.

## 3. Pre-Registered Prospective Kill-Test Spec

### A. Immediate $0 pre-window overturn audit

**Price-blind; frozen cutoff 2026-11-01.** The actual Item 408 match count is unknown from the supplied evidence.

1. Reconstruct all 16 fresh-plan switches using the corrected parser.
2. For each, inspect earlier public Item 408 disclosures, including narrative disclosures and applicable annual filings. Match issuer, insider, adoption/modification date, duration and covered quantity.
3. Record disclosure acceptance, execution and Form 4 acceptance separately. Classify:
   - **D:** disclosed before execution.
   - **I:** disclosed between execution and Form 4 receipt.
   - **U:** verified absence of matching earlier disclosure.
   - **?:** unresolved identity, history or applicability.
4. Report \(D/16\), \((D+I)/16\), \(U/16\), unresolved count, disclosure lead times and executed fraction of disclosed quantity. Independently establish first-trade status and actual cooling-off eligibility.
5. Repeat the identical price-blind sampling and adjudication on 150 issuer-week bundles from **2026-10-26..30**, against corrected V2.

**Frozen structural gate:** Require ≥17/150 defensible V2 switches off-peak, zero demonstrated lookahead, and separate additions/vetoes counts. Failure kills the generalization claim. Complete prior disclosure kills the *undisclosed-adoption* thesis, but does not independently kill execution surprise.

### B. Prospective equity test — conditional on passing

**Clock and universe**

- Decision timestamp \(t\): first successful live receipt of a qualifying public Form 4/4A. Freeze all evidence at \(t\).
- Execute at the first regular-session whole minute at least 60 seconds later, between 09:35 and 15:55 ET; otherwise next eligible session. Exit at the corresponding time two sessions later.
- US common stocks; predefined IWM hedge, equal stock notionals, identical execution conventions. Require contemporaneous executable borrow for shorts; exclude hard-to-borrow and unavailable names.
- One decision per issuer-week at first actionable divergence. Record rejected opportunities.

**Frozen V2 comparator — 20-line pseudocode** (conceptual operations, not assumed API fields):

```text
01 Receive filing and freeze information at t
02 Resolve issuer, reporting owner and amendment
03 Reject ineligible securities
04 Parse transactions with corrected parser
05 Read transaction-linked notes and remarks
06 Identify Rule 10b5-1 checkbox
07 Identify corresponding plan references
08 Select non-derivative transactions
09 Retain disposition code S
10 Exclude code F withholding
11 Exclude checkbox-designated plan sales
12 Exclude footnote-designated plan sales
13 Exclude same-filing same-day M+S
14 Exclude explicit sell-to-cover dispositions
15 Exclude explicit automatic tax-sale dispositions
16 Calculate remaining sale consideration
17 Calculate baseline ownership percentage sold
18 Alert if value >= $500,000
19 Or if percentage >= 20% and value >= $100,000
20 Return SHORT if alert, otherwise FLAT
```

**Challenger:** Apply structural group deduplication, linked forced-sale exclusions, receipt-safe ±5-day absorption and total economic-exposure sizing. Preserve the audited `<180d` fresh-plan rule, with officer/director eligibility verified. Freeze first-trade 91–96-day and broader eligible fresh-plan cohorts separately. Seasoned and undated plans remain mechanical.

**Portfolio comparison:** Common signals receive identical positions. Incremental A trades reverse V2 shorts into longs; incremental B trades initiate shorts where V2 is flat. Also score veto-to-flat separately to isolate avoided losses from genuine long alpha.

**Primary metric:** Paired incremental net P&L per eligible issuer-week, including zeros:

\[
\Delta_i=
P^{net}_{challenger,i}-P^{net}_{V2,i}.
\]

Use identical capital conventions, realized hedge returns and execution costs. Report standalone leg returns, turnover, borrow rejection, disclosure strata, and 27/50 bp cost scenarios. Preserve receipt-time evidence for replay through `Live_eval` without assuming unverified interfaces.

### Frozen stop/promote gates

| Window | Decision |
|---|---|
| First 48h | Shadow execution only. Stop on lookahead, duplicate positions, unreproducible classifications or missing decision-time borrow evidence for executed shorts. |
| Week 2 | Stop for operational failure or insufficient projected 180-day effective sample at the registered target. Report incidence and attrition independently by leg. |
| Week 6 | Promote to extended paper confirmation only if pooled incremental net P&L is positive at 50 bp, standalone challenger net is positive, and the predeclared one-sided 95% issuer/time-cluster-aware lower bound on incremental performance exceeds zero. Otherwise stop or classify as underpowered. |
| Day 180 | Require the registered effective sample and positive cost-stressed confirmation on untouched observations before capital promotion. |

No retrospective threshold changes, horizon selection or winning-subgroup promotion.

**Final disposition: HOLD at $0 structural audit.** Reject standalone mechanical-relief deployment at present. Prioritize the fresh-plan disclosure/execution decomposition; the current evidence establishes classification value but neither sufficient statistical capacity nor incremental tradable returns.
