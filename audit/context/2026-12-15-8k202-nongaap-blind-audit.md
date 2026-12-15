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
