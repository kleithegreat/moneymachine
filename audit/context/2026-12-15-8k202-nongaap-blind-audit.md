# Rank #2 · 8-K Item 2.02 EX-99 recurring exclusions: price-blind Gate 1 and Hours 0–48 kill test

2026-12-15, worker W15 (Claude Opus 5.5). Spec: Astra Run 3 Rank #2, *"Recurring exclusions disguised as
adjustments"* ([run 3](2026-12-15-astra-run3-nonkalshi.md), ranking row 2 and the Hours 0–48 protocol). The
test reads accounting documents only. It uses no prices, returns, market caps or price feeds.

This file is written in two stages. §0 is the pre-registration, committed **before any 2026-filed document was
requested**. The sections that follow §0 were added after the frozen rule had been run.

## 0. Pre-registration (frozen 2026-12-15T15:39:05Z / 2026-12-15T10:39:05-05:00 EST)

**State at freeze.** No 2026-filed document had been requested by this job or by the earlier, unfinished run
(job `bd6b4b92`, whose 4,757 cached 2024–2025 filings this job reuses read-only via hard links). All 2026
queues are built from the manifest after this commit.

**Inputs.** Astra manifest zip `astra-run3-blind-edgar-index.zip`, SHA-256
`e35d7a36c62c09ca0910bf30e4e6cdd37bd0b1bec7fda48f7b1dcfc5118a7ec5` (matches Run 3). The four Item 2.02
manifests and both context indexes are byte-identical to the zip members.

**Frozen code and rules** (job scratch, not committed; OCaml, built against nixpkgs `8ce73368`):

| File | SHA-256 |
|---|---|
| `dict.ml` (component dictionary, label patterns, SIC→sector map) | `284f0fa66176057e7e597a87bbdfb23aef800747ade164f43afc0f988a5c3cbe` |
| `extract.ml` (EX-99 HTML → reconciliation candidates) | `dcdeb7393ff7cf7be1509dcb1f04ce36f0f46317c5193dcd98d9a9d5bc824ab6` |
| `analyze.ml` (chains, recurrence, baseline, structural, criteria, projections) | `41f4be2530bef0f1a886826a87e3a6e1b9e319b414d579b1b7088418ab759ad4` |
| `dune` | `f8751ee329fd0e0863e47b6fb806359422b713f1c5b62f5958f64fd6bd8cf62f` |
| `FREEZE.md` (the written rules, summarised below) | `daa672a437898a6489b9ce9272d0089d6dc8e745d2d0a1e9684cb5014f5a07e8` |
| `extract.exe` (built) | `816a33d846470db89c3346e7cfc87bf6143c8f069842978a7263e6a7c8ad1aa3` |
| `analyze.exe` (built) | `4c09e4e1a49b19d6303c43b9c7408da727945b98134835ca4eb407adae7fe8c5` |
| `fetch3.sh` (EDGAR fetcher, ≤ 3.81 req/s, refuses filing dates ≥ cutoff) | `6bcccf8c89c2085d02b2efea3ca8beedb4509acbc93ec80cb2cd787ae39258c8` |
| `oct_index.sh` (October 2026 daily form indexes, labels only) | `6ec7ec17f237dbb7788eb33af69074d226e57547f50ce1badc0bfddc522cb06d` |
| `sample300.tsv` (stratum, CIK, presence pattern, hash key) | `e4a3f9599684cda1fdd719ac8ce06220fb733dd3037cbd72fe0b5aeeb31e12e9` |
| `U.strata` (all 4,215 universe CIKs with stratum) | `95dc9dda71b3df508753b2dc56e2849ab2aef9891ddac977b622be361b08a274` |
| `dev_s300.out` (2025 development results below) | `6c197071f47ec6fa0a6b267945d1d5ff0099a3d78c8e4dab6a4e98e9db836c9f` |

**Sample.** Universe U = distinct CIKs across the four Item 2.02 manifests (4,215). Strata come from manifest
presence only, never from document content: a = all four windows (3,267); b = both 2026 windows but not both
2025 (277); c = exactly one 2026 window (320); d = no 2026 window (351). Allocation is proportional with largest
remainder: 232 / 20 / 23 / 25 = 300. Within each stratum the sample takes the first k CIKs by
`sha256("nongaap-v1|"+CIK)`. The earlier run used the same key on stratum a for its 200-issuer sample, so those
200 issuers (all already cached) are nested in the 300 by construction, not by selection. In-window sample sizes:
273 (2025/04-01), 274 (2025/07-01), 264 (2026/04-01), 263 (2026/07-01).

**Rules (abridged from `FREEZE.md`).**
- *Extraction:* every EX-99* exhibit (max 3). Target rows are Adjusted EBITDA **or** Adjusted / non-GAAP operating
  income, kept as separate families and never compared. GAAP operating income is only ever an anchor. The anchor is
  the nearest GAAP net income / operating income / pre-tax row above the target, or below it for reverse layouts.
  Components are the rows in between, with subtotals detected arithmetically. A block is reconciled iff
  |anchor + Σ components − target| ≤ ½·precision·(k+2), with fixed sign-convention retry variants.
- *Chains:* per (CIK, family). Priors = up to 4 releases filed 45–380 days earlier. Comparable = current window
  release + ≥ 3 priors.
- *Recurrence:* an exclusion recurs if its dictionary category (restructuring, integration, acquisition,
  litigation, compensation, impairment, gain/loss, non-operating, amortization, other…) is nonzero in ≥ 2 of the
  ≤ 4 priors. "Other" rows match across quarters by label-token Jaccard ≥ 0.5, which tracks renamed rows.
- *Predictors:* Structural S = (adjusted − recurring exclusions)/revenue. Baseline B1 = adjusted/revenue − median
  historical (adjusted − GAAP-basis)/revenue gap. Target y = next release's GAAP-basis family margin.
- *Decision rules (KILL unless all pass; decisive windows are 2026/04-01 and 2026/07-01):*
  1. Projected comparable histories (sample share × 3,704 manifest issuers, exact Clopper–Pearson CI) ≥ 1,450 in
     each 2026 window.
  2. ≥ 90% of ≥ 30 manually checked 2026 releases correct (16 per window, chosen by `sha256("check-v1|"+accession)`).
     The automated block reconciliation rate is reported as a diagnostic.
  3. ≥ 15% of ranked issuers with |percentile rank(ΔS) − rank(ΔB1)| ≥ 0.20 in each 2026 window.
  4. MdAE(S) ≤ 0.95·MdAE(B1) pooled over 2025 development **and** S better in each 2025 window **and**
     ≤ 0.95 pooled over 2026 validation. Labels are filed < 2026-11-01.
  5. Projected N_eff = N/(1 + 0.18k_i + 0.01k_d + 0.04k_s + 0.003k_f + 0.05k_b) ≥ 450 in each 2026 window,
     with k_d, k_s, k_f measured and k_i = k_b = 0.

**Development results (2024–2025 filings only, 300-issuer sample, logged at freeze):**

| Window | Sample issuers | Metric mentioned | Comparable | Projected C1 (95% CI) | C2 block rate | C3 material | C4 S/B1 (pairs) | Projected N_eff |
|---|---:|---:|---:|---|---:|---:|---|---:|
| 2025/04-01 | 273 | 145 | 98 | 1,365 (1,148–1,593) | 92.8% | 13.2% | 1.131 (82) | 314 |
| 2025/07-01 | 274 | 149 | 101 | 1,387 (1,171–1,613) | 93.6% | 16.2% | 0.884 (81) | 309 |
| pooled 2025 | | | | | | | 1.056 (163), CI 0.79–1.27 | |

Already on development data, Criterion 5 fails (earnings releases cluster far more than Astra's planning
vector assumed: measured k_d ≈ 115, k_s ≈ 23, k_f ≈ 450 against Astra's 82 / 10 / 60). Criterion 4 fails the
"improvement in both development windows" condition. Criterion 1 sits just below the line.

---

*Sections 1–7 were added after the frozen rule was run. Results computed 2026-12-15T15:52:12Z (10:52:12 EST).*

## 1. Verdict: **KILL**

Three of the five frozen criteria fail. Any one of them is enough.

| # | Criterion (decisive windows 2026/04-01, 2026/07-01) | 2026/04-01 | 2026/07-01 | Result |
|---|---|---|---|---|
| 1 | Projected comparable histories ≥ 1,450 | 1,557 (95% CI 1,334–1,787) | 1,549 (1,326–1,779) | PASS on point estimate; CI straddles the line |
| 2 | ≥ 90% of ≥ 30 manual spot-checks correct | 11/16 | 11/16 | **FAIL**: 22/32 = 68.8% (95% CI 50.0–83.9%) |
| 3 | ≥ 15% materially different structural rankings | 15.6% (15/96) | 20.4% (22/108) | PASS (narrowly in April) |
| 4 | MdAE(S) ≤ 0.95·MdAE(B1): pooled dev, each dev window, pooled validation | 0.887 (88 pairs) | 2.182 (20 pairs) | **FAIL**: dev pooled 1.056, dev 2025/04-01 1.131, validation pooled 1.118 |
| 5 | Projected N_eff ≥ 450 | 340 (291–390) | 359 (307–412) | **FAIL**, even at the upper CI bound |

**What the failures mean.** The project rules ask for failed machinery, inconclusive evidence and evidence
against the hypothesis to be kept apart:

- **Criterion 5 is evidence against the design, independent of the parser.** Item 2.02 releases cluster in a few
  earnings weeks. The measured cluster counts k_d ≈ 112–121, k_s ≈ 20–25 and k_f ≈ 465 are far above Astra's
  planning vector (82, 10, 60), so the variance-inflation denominator is 4.3–4.6, not 2.40. These counts grow in
  proportion to N, so under Astra's own formula N_eff levels off at N/(D−1): **434** (April) and **467** (July)
  as N → ∞. Even a perfect parser that turned every issuer mentioning the metric into a comparable history
  (projected N ≈ 2,175–2,183) would reach only about 362–384. A Gate 1 pass on this criterion needs a different
  dependence model or pooling across windows, not better extraction.
- **Criterion 2 is failed machinery.** All 10 wrong releases close arithmetically, so the rounding tolerance
  cannot detect them (§3). They are fixable in principle: segment columns, unit tags, guidance tables and
  period columns.
- **Criterion 4 is weak evidence against.** Restoring recurring exclusions did not forecast next-quarter
  GAAP-basis margins better than the historical-gap baseline in either year group. The bootstrap CIs are wide
  (validation pooled 0.83–1.66) and the inputs carry the Criterion 2 errors, so this is a negative point estimate
  rather than a precise null. It matches Astra's deadliest kill assumption: *structural normalisation adds no
  independent information.*
- **Criterion 1 passes only on the frozen count.** That count includes releases the spot-checks show are wrong
  about 31% of the time. Scaling by the measured 68.8% accuracy gives roughly 1,070 per window, below 1,450. This
  sensitivity figure is reported for information and is not part of the frozen rule.

## 2. Criteria detail (frozen output `val26.out`, `dev25.out`)

**Funnel per window (sampled issuers):**

| Window | In manifest | Metric mentioned | Reconciled release + revenue | ≥ 2 priors | ≥ 3 priors (comparable) | 4 priors |
|---|---:|---:|---:|---:|---:|---:|
| 2025/04-01 (dev) | 273 | 145 | 119 | 107 | 98 | 84 |
| 2025/07-01 (dev) | 274 | 149 | 122 | 111 | 101 | 83 |
| 2026/04-01 | 264 | 155 | 126 | 116 | 111 | 85 |
| 2026/07-01 | 263 | 155 | 123 | 111 | 110 | 93 |

**Criterion 1.** Projection = (comparable / sampled window issuers) × 3,704. April: 111/264 = 0.4205 (exact
Clopper–Pearson 0.3602–0.4825) → 1,557 (1,334–1,787). The stratified Horvitz–Thompson cross-check gives 1,561.
July: 110/263 = 0.4183 (0.3580–0.4804) → 1,549 (1,326–1,779), HT 1,547. An independent awk implementation
reproduces the intervals. Families among comparable releases: 81 Adjusted EBITDA + 30 Adjusted OI (April),
83 + 27 (July).

**Criterion 2, diagnostic block rate:** of candidate blocks in window filings, 92.8% (192/207) and 94.0% (189/201)
close within rounding. This measures blocks the parser found but could not close, which are then dropped. It
does not measure accuracy: the decisive manual check below finds that closing blocks are often the wrong block.

**Criterion 3:** Spearman between ΔS and ΔB1 percentile ranks is 0.775 (April) and 0.626 (July). Top/bottom-quintile
leg disagreements: 16/45 and 26/55.

**Criterion 4** (pairs = comparable releases with a next release 45–140 days later, filed < cutoff, |y| ≤ 1, |B2| ≤ 1):

| Window | Pairs | MdAE S | MdAE B1 | MdAE B2 (GAAP persistence) | S/B1 (bootstrap 95% CI) |
|---|---:|---:|---:|---:|---|
| 2025/04-01 | 82 | 0.02452 | 0.02169 | 0.02438 | 1.131 (0.80–1.40) |
| 2025/07-01 | 81 | 0.01934 | 0.02188 | 0.02504 | 0.884 (0.58–1.36) |
| **dev pooled** | 163 | 0.02295 | 0.02173 | | **1.056 (0.79–1.27)** |
| 2026/04-01 | 88 | 0.03292 | 0.03710 | 0.04002 | 0.887 (0.74–1.41) |
| 2026/07-01 | 20 | 0.03969 | 0.01819 | 0.03969 | 2.182 (0.53–4.06) |
| **validation pooled** | 108 | 0.03582 | 0.03205 | | **1.118 (0.83–1.66)** |

2026/07-01 has few pairs because its labels must be filed in August–October 2026. October 2026 Item 2.02
filings come from the daily indexes for 2026-10-01 to 2026-10-30 (94 filings for sampled issuers). Nothing filed
on or after 2026-11-01 was requested.

**Criterion 5** (projected to the universe; k = mean number of other comparable issuers sharing a cluster, scaled
by the inverse sampling share; k_i = k_b = 0):

| Window | N | k_d | k_s | k_f | Denominator | N_eff (95% CI) | Limit as N → ∞ |
|---|---:|---:|---:|---:|---:|---|---:|
| 2025/04-01 | 1,365 | 114.0 | 22.45 | 434.6 | 4.342 | 314 (265–367) | |
| 2025/07-01 | 1,387 | 117.7 | 22.84 | 463.3 | 4.481 | 309 (261–360) | |
| 2026/04-01 | 1,557 | 121.1 | 24.52 | 464.6 | 4.586 | 340 (291–390) | 434 |
| 2026/07-01 | 1,549 | 111.6 | 19.97 | 467.8 | 4.319 | 359 (307–412) | 467 |

**Recurring exclusions** (comparable 2026 releases): 358 of 417 exclusions recur (85.9%, April) and 363 of 416
(87.3%, July). 26 and 12 recurring rows were matched across a label change. Most frequent recurring categories:
stock compensation (90 / 88), restructuring (48 / 48), gain/loss (48 / 46), other (40 / 47), acquisition
(40 / 44), non-operating (45 / 44). Recurrence is the norm, not the exception, so "restore the recurring rows"
mostly re-adds stock compensation and restructuring for nearly everyone. That helps explain why the structural
and baseline rankings correlate at 0.63–0.78.

## 3. Criterion 2: manual spot-checks (32 releases, 2026 windows)

Selection: the first 16 comparable current releases per window by `sha256("check-v1|"+accession)`
(list SHA-256 `c3e974adcecae2e5ab7f83dc09781e628a619e1866f79b9103559e6e71f2fadc`). Each parser extraction was
compared against an **independent rendering** of the exhibit (w3m 0.5.6 text dump, not the parser's tokeniser):
target, anchor, current-period column, every component amount, table units and revenue. Amounts are in the
exhibit's own units.

| # | Window | Accession | CIK | Family | OK | Manual reconciliation note |
|---:|---|---|---:|---|:---:|---|
| 1 | 04-01 | 0001795586-26-000035 | 1795586 | EBITDA | ✓ | NI 53,456 + D&A 7,665 − other 7,748 + tax 455 + SBC 64,816 = 118,644; revenue 647,387 (thousands) |
| 2 | 04-01 | 0001213900-26-056619 | 1830081 | EBITDA | ✓ | Dollars. NI (30,270,370) + 9 rows incl. warrant FV (7,000,386), deal costs 4,847,007 = (20,972,225); revenue 25,459,796 |
| 3 | 04-01 | 0001437749-26-017605 | 746210 | EBITDA | ✓ | NI 1,697 − 6 − 2,198 − 52 + 0 + 84 = (475); revenue 707 (thousands) |
| 4 | 04-01 | 0001144215-26-000023 | 1144215 | Adj OI | ✓ | OP 133.0 + 24.0 + 13.1 + 0 + 0 + 5.9 = 176.0 ($M); revenue 1,055.7. The "percent of net sales" row (percent cells dropped) was taken as a zero component (harmless) |
| 5 | 04-01 | 0001193125-26-215679 | 910406 | Adj OI | ✓ | Op loss (42,131) + plant closure 594 + impairments 31,018 + 15,047 + transformation 4,066 + litigation 2,519 + integration 1,553 + 133 = 12,799; revenue 338,357 |
| 6 | 04-01 | 0001193125-26-210296 | 69488 | Adj OI | ✓ | 24,852 + 653 + 400 = 25,905; revenue 164,580 |
| 7 | 04-01 | 0000832428-26-000021 | 832428 | EBITDA | ✓ | NI (1,790) + 10 rows incl. gain on business sale (30,009) = 66,758; revenue 516,868 |
| 8 | 04-01 | 0001628280-26-033124 | 1842279 | EBITDA | ✗ | **Segment column**: took the first segment (NI (954)) from a segment-by-column table; consolidated NI is (5,591). Revenue is consolidated 73,375, so the margin mixes bases |
| 9 | 04-01 | 0001628280-26-030670 | 1290900 | Adj OI | ✗ | **Segment column**: first segment OI 16,782 vs total 14,713. Table is in thousands but tagged millions |
| 10 | 04-01 | 0001393052-26-000022 | 1393052 | Adj OI | ✓ | 273,112 + 119,259 + 3,005 = 395,376; revenue 882,948 |
| 11 | 04-01 | 0001193125-26-146436 | 1099160 | EBITDA | ✗ | Components and current column (ascending years, Q4 2025) correct, 810,632. But the table is in **dollars** and was tagged millions, as was revenue 53.1 ($M summary). Margin off by 10⁶ |
| 12 | 04-01 | 0001193125-26-206492 | 61986 | Adj OI | ✓ | Q1 2026 column of a five-column ROIC table: 3.1 + 0.8 + 0.8 + 0.8 = 5.5; revenue 494.6 |
| 13 | 04-01 | 0001193125-26-171882 | 1057060 | EBITDA | ✓ | NI (2,598) + 9 rows incl. weather recoveries (1,226) = 23,892; revenue 527,412 |
| 14 | 04-01 | 0001193125-26-205008 | 1520262 | EBITDA | ✗ | Reconciliation correct (NI (66,480) … 80,261 thousands), but **revenue taken from the 2026 guidance table** (1,730, low end of a range) instead of 392.9 |
| 15 | 04-01 | 0001084991-26-000041 | 1084991 | EBITDA | ✗ | **Wrong period**: five quarters oldest-first; read the Q1 2025 column (19,290) instead of Q1 2026 (24,263). The first two header years are equal, so the ascending-year rule did not fire |
| 16 | 04-01 | 0000109177-26-000018 | 109177 | EBITDA | ✓ | 22.5 + 14.3 + 7.3 + 13.9 + 10.3 + 6.0 + 0 + 3.8 + 2.4 + 0.7 + 2.8 = 84.0 ($M); revenue 708.9 |
| 17 | 07-01 | 0001104659-26-093400 | 1533924 | EBITDA | ✓ | NI 17,299 + 16 rows = 8,614; revenue 52,686. Amounts correct; "cash settlements … on derivatives" was classified as litigation (dictionary error) |
| 18 | 07-01 | 0001193125-26-318844 | 1520262 | EBITDA | ✗ | Same issuer as #14: reconciliation correct (501 … 139,218), **revenue from the guidance table** (1,730) instead of 496.0 |
| 19 | 07-01 | 0001517175-26-000026 | 1517175 | EBITDA | ✓ | 33,767 + 9,411 + 15,372 + 5,520 + 15,451 + 7,536 + 81 + 971 + 0 = 88,109; revenue 1,168,613 |
| 20 | 07-01 | 0000072331-26-000052 | 72331 | Adj OI | ✓ | NI 152,846 + tax 33,093 + interest 20,359 + other 16,794 + step-up 2,269 + deal 576 = 225,937; revenue 817,667 |
| 21 | 07-01 | 0001600641-26-000032 | 1600641 | EBITDA | ✓ | (1,023) + 368 + 3,002 − 1,074 + 34 + 0 = 1,307; revenue 23,317 (income statement, not the guidance line above it) |
| 22 | 07-01 | 0001104659-26-094042 | 1278027 | EBITDA | ✗ | Target 60,392 correct, but the table is in **thousands tagged millions** and revenue 383.3 is $M. Margin 1,000× too high |
| 23 | 07-01 | 0001628280-26-053803 | 1866757 | EBITDA | ✗ | Same unit failure: 842 + … = 5,770 (thousands) read as millions against revenue 115.1 ($M) |
| 24 | 07-01 | 0001683168-26-005989 | 1022652 | EBITDA | ✓ | Q2 2026 column of a six-quarter table: (8,438) + 3,049 + 341 + 2,102 [subtotal (2,946)] + 2,265 + 1,210 − 43 + 35 = 521. Table tagged millions though in thousands, but the frozen unit guard rescales it against revenue 43,984 (thousands), so the margin is right |
| 25 | 07-01 | 0001104659-26-092380 | 1040829 | EBITDA | ✓ | Adjusted EBITDAre: NI 102,079 + 11 rows [EBITDAre subtotal 251,375] = 258,311; revenue 748,978; margin % cells ignored |
| 26 | 07-01 | 0001507605-26-000020 | 1507605 | EBITDA | ✓ | NI (611,317) − 3,999 + 580 + 177,952 + 46,683 + 1,769 + 1,753 + 15,445 + 10,200 = (360,934); revenue 174,881 |
| 27 | 07-01 | 0001493594-26-000036 | 1493594 | Adj OI | ✓ | 77,115 + 3,335 + 24,511 + 2,753 = 107,714 (% of revenue columns ignored); revenue 342,237 |
| 28 | 07-01 | 0001104659-26-106331 | 1386301 | EBITDA | ✓ | Dollars: 665,556 + 96,035 + 23,312 + 80,784 + 310,080 + 253,977 = 1,429,744; revenue 12,080,560 |
| 29 | 07-01 | 0001628280-26-051951 | 1290900 | Adj OI | ✗ | Same issuer as #9: **segment column** (2,978 + 997 = 3,975 vs total 1,557 + 997 = 2,554) |
| 30 | 07-01 | 0001437749-26-030229 | 740664 | EBITDA | ✓ | 1,442 + 283 + 0 + 0 + 411 + 201 + 233 + 84 = 2,654; revenue 23,960 |
| 31 | 07-01 | 0001628280-26-053331 | 1579878 | Adj OI | ✓ | (117,289) + 147,554 + 308 + 3,486 + 2,034 + 0 = 36,093; revenue 370,083 |
| 32 | 07-01 | 0001514991-26-000086 | 1514991 | Adj OI | ✗ | **Wrong period**: a trailing-twelve-month table inside the net-debt section (313,045) taken as the quarter; quarterly revenue 547,495 |

**Error modes (10 of 32):** segment column instead of the consolidated total, 3 (#8, #9, #29); table unit tag wrong
with revenue on the same wrong tag, so the margin is off by 10³–10⁶, 3 (#11, #22, #23); revenue from a guidance
table, 2 (#14, #18); wrong period column, 2 (#15 ascending quarterly, #32 TTM). Consistent with the unit
failures, 21 of the 221 comparable 2026 releases (9.5%) have |adjusted margin| > 1. Dictionary misclassifications
that do not change amounts ("settlement" → litigation for derivative and pension settlements) appear in #17 and #20.

## 4. Data, blindness and requests

- **Prices:** none requested or used. Only accounting amounts disclosed in EX-99 exhibits.
- **Protected data:** `data/holdout/` and `~/embargo/` not accessed. Every filing loaded has `FILED AS OF DATE` between
  2024-03-01 and 2026-10-30. The fetcher refuses any index page whose filing date is ≥ 2026-11-01 (cutoff
  2026-01-01 for the development fetch); none were refused. The October daily indexes cover 2026-10-01 to 2026-10-30
  (2026-10-12 returned 403, a federal holiday with no index).
- **Order of events (UTC / EST):** development fetch 15:30:34–15:36:27Z (10:30:34–10:36:27); freeze 15:39:05Z
  (10:39:05), committed `66a50bad` at 15:39:55Z (10:39:55); first 2026 request 15:40:07Z (10:40:07); last
  15:51:25Z (10:51:25).
- **Requests** (all to `www.sec.gov`, ≤ 4 workers × 1 req/1.05 s ≈ 3.8 req/s, SEC user-agent from `.keys.env`, never
  printed): 1,255 for the 2024–2025 history of the 100 issuers not already cached (all 200); 1,905 for 865 sampled 2026
  filings (all 200); 22 October daily indexes; 375 for October 8-Ks, of which 94 list Item 2.02 and 159 were skipped
  after their index page. 4,757 2024–2025 filings from job `bd6b4b92` were reused read-only via hard links. No
  28,751-filing universe download was run.
- **Not committed:** filing bodies, renders, parser code and fetch logs stay in job scratch
  (`~/.claude/jobs/58ecd30a/tmp`).

**Result hashes (SHA-256):**

| File | SHA-256 |
|---|---|
| `val26.out` (2026 frozen output) | `a787c6b17ffff5d27b3c5cf9fc27be3b631e2089dc23bcb21d91c6e080bba341` |
| `val26.issuers.tsv` (per-issuer rows) | `71e24d3e36be092890aacf657675f8effdaa33e9a6c5c77b6f5e1dceda3d93bb` |
| `dev25.out` (2025 rerun on final extraction) | `083a37c4f576fa965ad73376ff9300fa95ef85e9e6ced51a21cf18d9158c0f2c` |
| `final.jsonl` (3,092 extracted filings) | `3c5bdfcfe538604fe65b65fa5c1e687b1290cb5b8ba3d181397024af6a6e9985` |
| `meta26.tsv` (manifest rows + 94 October rows) | `f3158f3e0a8b9bf5e30d5324601c48c27b8248917f40925ed3d9a3d194d51eca` |
| `checks.tsv` (spot-check list) | `c3e974adcecae2e5ab7f83dc09781e628a619e1866f79b9103559e6e71f2fadc` |
| fetch logs `postw0–3`, `octw0–3`, `octidx`, `prew0–3` | `ac57b36d…`, `bf359147…`, `b410ab70…`, `cad941d8…`; `b014b211…`, `7ee9981a…`, `74f6908c…`, `703c8ba9…`; `4d7ace1a…`; `0e4544cd…`, `d920e88d…`, `082de68e…`, `dfa40537…` |

Before the run, `run26.sh` verified the frozen source and binary hashes from §0 (`sha256sum -c`).

## 5. Reproducibility notes

- The 2025 rerun on the final extraction (`dev25.out`) matches the frozen development output line for line,
  with one exception: a non-decisive leg-flip diagnostic in 2025/04-01 (15/42 vs 13/41). Ties in Δ-margins are
  ordered by hash-table iteration, and `Array.sort` is not stable. The decisive 13.2% is identical.
- The 300-issuer sample gives about 263–274 issuers per window. Criterion 1 is therefore a projection with an exact
  binomial interval (±~230 issuers), not a census. The verdict does not depend on it: Criteria 2, 4 and 5 fail
  regardless of Criterion 1.

## 6. What would change the verdict

- Criterion 5 does not move with better parsing. Under Astra's coefficients N_eff saturates below or near 450 (§1).
  It would take a different, prospectively measured dependence model (Astra itself labels the coefficients
  [UNVERIFIED]) or a design that pools several earnings windows per decision.
- Criterion 2 needs four fixes: consolidated-column selection in segment-by-column tables, per-table unit
  detection, excluding guidance tables from revenue, and period detection for oldest-first and TTM tables. Each
  is visible in §3. Any fix would have to be developed on 2025 data and re-frozen before touching 2026 again.
- Criterion 4 would need a structural predictor that beats the aggregate-gap baseline in both 2025 windows. At
  present it beats it in one (0.884) and loses in the other (1.131).

## 7. Remaining uncertainty

- Criterion 4's confidence intervals are wide and its inputs carry the Criterion 2 errors. The forecast evidence
  is a negative point estimate, not a precise null.
- The k_s projection rests on small within-sample sector-day counts (mean ~1.4–1.8 other issuers). k_s
  contributes only about 0.8–1.0 of the 3.3–3.6 excess in the denominator; k_f alone (≈ 465 × 0.003 ≈ 1.4) and
  k_d (≈ 1.1–1.2) already push N_eff below 450 at the projected N.
- The October 2026 label filings were identified from the EDGAR daily form index plus the filing index page's
  item list. A release filed under another form type would be missed. This affects only 2026/07-01 labels.
