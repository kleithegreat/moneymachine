# Rank 3 · Blind 150-bundle Form 4 kill test ("mechanical versus discretionary insider selling")

2026-12-15, worker W14 (Claude Opus 5.5). Rules frozen in commit `1ec8732a` at `2026-12-15T06:07:56Z`
(`2026-12-15T01:07:56-05:00` EST), before the first EDGAR request. EDGAR fetches ran in two sessions:
`06:09:19Z` to `06:23:07Z` (`01:09:19` to `01:23:07` EST) and `10:33:52Z` to `10:35:53Z` (`05:33:52` to `05:35:53`
EST). The final judge run finished at `10:36:00Z` (`05:36:00` EST). This report was written from `10:46:18Z`
(`05:46:18` EST). Spec: Astra Run 2, Rank 3 ([high-N run](2026-12-15-astra-run2-high-n.md), line 31): *"$0:
independently classify 150 issuer-week bundles; compare economic-intent labels against the baseline. Reject if fewer
than **11%** produce actionable disagreement, or if explanations depend on information arriving later."*

**Bottom line:**

- **Frozen criterion: PASS against both baselines.** 11% of 150 is 16.5, so passing needs at least 17 defensible
  switches.
  - Against the **strong 20-line baseline**, 23 of 150 switches are defensible (15.3%). There were 24 raw switches,
    of which 1 is a rule artifact.
  - Against the **naive baseline**, 28 of 150 are defensible (18.7%). There were 32 raw switches: 3 are artifacts
    and 1 is contestable.
  - No explanation uses later information (§6).
- **Recommendation: PASS. Rank 3 advances.** Unlike Rank 5, there is no case for overriding the frozen result.
  - The frozen strong baseline already goes beyond Astra's own baseline (codes, size, role, 10b5-1 checkbox). It
    also drops footnoted 10b5-1 rows, `F` withholding and same-filing exercise-and-sell.
  - A post-hoc V2 adds the cheapest remaining screen, a sell-to-cover keyword regex. V2 still leaves **18**
    defensible switches (§5), above the line by 1. The parser fixes in §4 would make it 20.
  - Absorbing the rest needs a screen that reads 10b5-1 plan adoption dates. That is the "prior plan disclosures"
    headroom Astra named as the hypothesis, not a baseline screen.
- **What the pass rests on.** 16 of the 23 strong-baseline switches come from one mechanism:
  - The structural rule keeps sales under a 10b5-1 plan adopted less than 180 days before the sale as
    discretionary. The strong baseline drops every plan sale.
  - Every one of those plans was adopted in March to June 2026. In 11 of the 16 bundles the first fresh-plan sale
    comes 91 to 96 days after adoption, which is the first trades after the statutory 90-day cooling-off.
  - Whether those first trades carry bearish intent is untested here, because no prices were used.
  - Mid-September is likely a seasonal peak for such first trades, so this week may overstate their incidence (§7).
- **Evidence class: the frozen gate passed; nothing here bears on returns.** The machinery mostly worked: 458
  filings parsed with 0 failures. Manual review found 1 rule defect that produced a switch and 3 plan-date parser
  misses that hid fresh plans (§4).

## 1. Blindness and protected data

- Equity prices, returns, volumes and quote feeds were never requested. The only dollar figures are the transaction
  prices insiders reported on Form 4.
- Every bundle filing was filed `2026-09-14` to `2026-09-18`. The latest acceptance is `2026-09-18 20:46:46` ET.
  The driver runs `Form4_sell.guard` on every loaded file and aborts on a filing outside the window or any
  acceptance at or after `2026-11-01`. All 1,302 loaded files passed.
- No filing dated in `[2026-11-01, 2027-01-31)` was requested. `data/holdout/` and `~/embargo/` were not
  accessed. There was no spend, no proxy and no push.
- Fetched bodies sit only in job scratch directories (`~/.claude/jobs/5a59d7d0/tmp/edgar/`,
  `~/.claude/jobs/ec6cd88d/tmp/new/`). They are not committed.

## 2. Method

**Frozen rules.** `ingest/ocaml/form4_sell.ml` (SHA-256 `c805c8838952ceeea775e162faae997a1ff2cb78f4fa705db5da04bc14e7c322`),
`form4_sell.mli` (`8fbf6d4acd1b8a53523b50bd4005d8835096adb37baf17e895d319f600cb1e52`) and the parser
`ingest/ocaml/form4.ml` (`88a97c8908450ed2dc8d5e266d8b7aa184d2049f096e8bfab75999da68481673`). All are byte-identical
to `1ec8732a`, and **no rule file changed after the freeze**. All three rules share one alert: at least $500,000
counted, or one unit selling at least 20% of its position with at least $100,000 of its own.

- *Naive:* every non-derivative `S` row, gross dollars, % of the person's post-transaction shares on that line.
- *Strong 20-line baseline:* the naive rule, minus:
  - every 10b5-1 row (the checkbox, or any footnote naming Rule 10b5-1);
  - same-filing, same-date `S` shares up to the shares acquired by a non-derivative `M`, scaled out.

  `F` withholding is never a sale in any rule.
- *Structural* (`Form4_sell.judge`):
  1. Economic groups and duplicate reports (same group, same row in another filing) collapsed.
  2. Forced-sale and sell-to-cover footnote text set aside.
  3. 10b5-1 rows split on the plan's adoption or modification date. A plan adopted under 180 days before the sale
     is kept as a *fresh* discretionary decision. Older or undated plans count as mechanical.
  4. Same-group `M`/`X`/`C`/vesting acquisitions within 5 days absorb the remaining sales.
  5. Units are sized by % of total group exposure: direct, indirect and derivative.

  Labels are SIGNAL (alert), MECHANICAL (no alert, and mechanical legs are at least half the gross) and BELOW.
- *Switch* (`switch_naive`, `switch_strong`): the structural alert differs from that baseline's alert.
  - In every switch here the naive rule alerts, so each switch flips Astra's trade decision. Astra's trade is
    "long after apparently negative but mechanically explained dispositions".
  - A *veto* moves a headline bearish alert into the mechanical (long-candidate) set.
  - An *addition* removes a plan-explained sale from the strong baseline's long-candidate set.

**Sample.** The frozen `Form4_sell.sample ~n:150 ~first:"20260914" ~last:"20260918"` does the following:

- The frame is every issuer with a non-derivative `S` row in a Form 4 or 4/A filed in the window, ordered by its
  earliest such acceptance time.
- The first 150 issuers are the bundles.
- Each bundle is every Form 4 or 4/A of that issuer filed Monday `2026-09-14` to Friday `2026-09-18`.

The window is the "Monday in mid-September 2026" week suggested in [Rank 5 §7](2026-12-15-rank5-form4-blind-audit.md).
How the frame was filled:

- Monday's 600 unique accessions gave only 122 frame issuers. All 511 Tuesday accessions were also fetched, which
  gave 243 frame issuers.
- Issuer #150 (`1735707`) is first accepted Tuesday `16:12:32` ET.
- No daily index lists a filing dated earlier than its own day, and any Wednesday-or-later filing is accepted after
  Tuesday 22:00. So the first 150 are fully determined by the Monday and Tuesday fetches.
- The Wednesday-to-Friday Form 4 filings listed under the 150 issuers' CIKs (191 accessions) were then fetched.
- No filtering by size, role or footnote happened before judging.

**Requests.**

- Sequential `curl` calls with a 0.3 s pause (`fetch.sh`, SHA-256 `0fbd950b9fe99969b3ee90967d5e8193b979d4c781ea7e8c1c9b62a066b4f601`).
- The `User-Agent` came from `SEC_USER_AGENT` in `.keys.env` and is not reproduced here. Requests also sent
  `Accept-Encoding: identity`.
- Only `https://www.sec.gov/Archives/edgar/` paths were requested.
- The peak was 2 request starts in one second (SEC limit: 10).

In total there were 1,307 requests, all HTTP 200:

- 5 daily indexes;
- 600 Monday and 511 Tuesday submissions (session 1, job `5a59d7d0`, which built the frame);
- 191 Wednesday-to-Friday submissions for the sample (session 2, this job).

The submission bodies came to 21,548,261 bytes. A recomputed SHA-256 of every body on disk matches the hash logged
at fetch time (1,302 of 1,302).

- The SHA-256 manifest of all 1,302 loaded bodies has SHA-256
  `cd9aac7f0d2adebd178604ecb11d1216e7fe7e227b85c1c7f27c988e5ed0b9a0`.
- The manifest of the 458 bundle filings (listed one by one in §9) has SHA-256
  `129b1f6f0cb14ed7706985f1c32c239cc8d2c384d1833c6bb68a86694abd2018`.
- Each manifest line is `sha256sum` output (`<hash>  <accession>.txt`), and lines are sorted by file name.

**Driver.** A scratch OCaml program linking the committed modules. It is not committed, because it sits outside this
worker's owned paths.

- Session 1 build: `drv.ml` `71bf9f04…bbe3690`, binary `5cc11b4d84f486f1ec41ff0adabe0676332f358f547e8c405a68422c6df69385`.
- Session 2 adds only the post-hoc `v2` command: `drv.ml` `a9898ae405c74738baaab6c27d759acd32d9e77e51713e2eca27e97db69d0069`,
  binary `286a8698315f7351b14ff9b0583bb524690c33f90e87fde57855e6a5000a4b51`.
- Both builds produce byte-identical verdicts (`verdicts.tsv`, SHA-256
  `699cd4983aacc23076d2affac1657c99aff8cb92cec647e29ef4b78bc0f35e76`).
- Commands: `judge DIR 150 OUT`, `detail DIR 150 CIK` and `v2 DIR 150`.

**Disclosure.**

- Before fetching Wednesday to Friday, this worker ran `judge` once on the incomplete Monday-and-Tuesday bundles
  (267 filings). It showed 21 switches against the strong baseline.
- Nothing was changed in response. The sample definition and rules are mechanical and frozen, and the run only
  revealed that the earlier session had not fetched the rest of the week.

| Index | Retrieved (UTC) | EST | HTTP | Bytes | SHA-256 |
|---|---|---|---:|---:|---|
| `edgar/daily-index/2026/QTR3/form.20260914.idx` | `2026-12-15T06:09:19Z` | `01:09:19-05:00` | 200 | 775,388 | `c2061c7247124295e90f1c63096f126d5c3a8a120b6a3afa9ef0071f4d09dfa9` |
| `edgar/daily-index/2026/QTR3/form.20260915.idx` | `2026-12-15T06:09:21Z` | `01:09:21-05:00` | 200 | 839,025 | `7a63ffdaa007a2f16faa6259fb38b96f7c64d1042cf1d71f1f1806f58638512f` |
| `edgar/daily-index/2026/QTR3/form.20260916.idx` | `2026-12-15T06:09:22Z` | `01:09:22-05:00` | 200 | 704,731 | `d0118ed09cd808d38ed9e04a4b24f4d244ee7e9f38f5e55d9db1a3a6a70d0f9c` |
| `edgar/daily-index/2026/QTR3/form.20260917.idx` | `2026-12-15T06:09:23Z` | `01:09:23-05:00` | 200 | 808,298 | `181548f6e46d9cd78c87a3e415dd07c53c7ed96760e5e3084ea4eca6e015c272` |
| `edgar/daily-index/2026/QTR3/form.20260918.idx` | `2026-12-15T06:09:24Z` | `01:09:24-05:00` | 200 | 744,263 | `2cb2440b94581054a84645c9f7e3347fcf20e1ef581aa6e36ed5cb05323e94d9` |

## 3. Counts

| Quantity | Value |
|---|---:|
| Form 4 / 4/A accessions filed 09-14 / 09-15 / 09-16 / 09-17 / 09-18 | 600 / 511 / 623 / 707 / 435 |
| Frame issuers (Monday only / Monday and Tuesday) | 122 / 243 |
| Bundles judged | 150 |
| Filings in the bundles (4 / 4/A) | 458 (454 / 4) |
| Parse failures | 0 |
| Alerts: naive / strong / structural | 84 / 44 / 52 |
| Structural labels: SIGNAL / MECHANICAL / BELOW | 52 / 48 / 50 |
| Raw switches vs naive | 32 (32 vetoes, 0 additions) |
| Raw switches vs strong | 24 (8 vetoes, 16 additions) |
| **Defensible switches vs naive** | **28** (18.7%) |
| **Defensible switches vs strong** | **23** (15.3%) |
| Naive vs strong disagree (for scale) | 40 |
| Long-candidate sets: strong (naive alert, strong silent) / structural (naive alert, MECHANICAL) | 40 / 31 |

Dollars by structural leg kind, summed over the 150 bundles:

| Kind | Bundles | Dollars |
|---|---:|---:|
| discretionary, open market | 81 | 2,605,222,258 |
| discretionary, fresh 10b5-1 plan (< 180 d) | 34 | 205,325,909 |
| seasoned or undated 10b5-1 plan | 39 | 187,270,829 |
| exercise, conversion or vesting linked | 13 | 314,810,917 |
| sell-to-cover text | 14 | 43,116,351 |
| forced-sale text | 1 | 430,760 |
| duplicate report | 5 | 1,981,390,913 |

Most of the duplicate dollars come from two bundles that alert under every rule:

- **Diamondback (FANG):** about $1.86B in jointly filed sponsor reports.
- **Chime (CHYM):** DST Global's paired filings.

Neither switches.

## 4. Manual review of the switches

Every filing, row, footnote and leg of all 48 switched bundles was read (`drv detail`), plus the raw XML where the
detail was ambiguous. A switch counts as *defensible* when the filing's own text supports the structural decision.
An *artifact* is a switch that the structural rule would not make if it had read the text correctly.

### 4a. Vetoes against both baselines (8)

| # | Issuer | Strong | Structural | Filing text | Review |
|---:|---|---|---|---|---|
| 1 | AMLX (1658551) | alert $2,944,962 | MECH $0 | Five officers, 09-10: "shares required to be sold … to cover tax withholding obligations in connection with the vesting of performance stock units. Such sales were automatic and not at the discretion of the Reporting Person." | **Defensible** (sell-to-cover) |
| 2 | BKSY (1753539) | alert $1,771,469 | MECH $0 | GC, CFO, CEO, 09-11: "sold to cover the statutory tax withholding obligations … and does not represent a discretionary sale". | **Defensible** |
| 3 | GMRS (1898718) | alert $28,193,261 | MECH $0 | Six officers including the CEO (1,457,102 sh), 09-14: "As part of broader sell-to-cover transactions by Issuer employees, these shares were sold to cover tax withholding obligations … settlement of restricted stock units and performance-based restricted stock units." | **Defensible** |
| 4 | MIRM (1759425) | alert $978,093 | MECH $0 | CFO, 09-14: "Shares sold to cover tax withholding obligations associated with the vesting of restricted stock units." | **Defensible** |
| 5 | QUIK (882508) | alert $935,109 | MECH $15,660 | CEO, CFO, CTO, 09-10 and 09-17: "sold to cover the taxes from restricted stock units that vested on September 2 / 13, 2026". | **Defensible** |
| 6 | TFSL (1381668) | alert: $169,400 = 20.5% of the direct line | BELOW: 11.9% of exposure | One officer sold 10,000 sh. The same filing reports 38,720 direct, 8,497 ESOP, 10,000 family trust, 26,467 RSUs and 1,800 options. | **Defensible** (remaining exposure, an Astra headroom item). Marginal, because unvested RSUs count as exposure. |
| 7 | NTSK (2063196) | alert: $316,506 = 100% of a line | MECH $0 | Lightspeed Management Co. sold, on 09-11, the 10,621 sh it received in a pro rata in-kind fund distribution on 09-10. The sale is reported identically in two joint Lightspeed filings 71 s apart. | **Defensible** (duplicate report, and a 10.6k-share sale against a fund complex holding ~57M Class B). The leg is mislabeled "exercise-linked" via the same filing's Class B conversion; the decision holds without that link, because sizing by exposure gives ~0%. |
| 8 | ZIM (1654126) | alert $931,838 | MECH (disc $123,818) | One EVP footnoted that a net exercise of 22,396 options "result[ed] in the issuance of 3,877 shares, all of which were sold". A second, unfootnoted sale of 22,670 sh ($676,610) came from existing holdings. | **Artifact.** The exercise budget uses the gross option count (22,396), not the net shares issued (3,877), so 18,519 sh of the second sale were absorbed. Read correctly, $676,610 stays discretionary and the structural rule alerts too. |

### 4b. Additions against the strong baseline (16)

All 16 are naive alerts that the strong baseline drops because they sold under a 10b5-1 plan. In every case the
row's own footnote says "Rule 10b5-1 trading plan adopted … on ⟨date⟩", and `plan_dates` extracted that date
correctly.

| # | Issuer | Seller(s) | Plan adopted | Days to sale | Fresh-plan $ (structural) | Review |
|---:|---|---|---|---:|---:|---|
| 9 | SMWB (1842731) | CEO | June 1, 2026 | 101–108 | 2,269,128 | **Defensible.** A same-day duplicate filing and a 4/A were correctly collapsed ($1,358,472). |
| 10 | HNGE (1673743) | Exec. Chairman | June 12, 2026 | 91–94 | 36,224,879 | **Defensible** |
| 11 | AMD (2488) | Chair/CEO; EVP | June 8 / May 20, 2026 | 94–118 | 56,828,822 | **Defensible** |
| 12 | MRNA (1682852) | CFO; President | June 9 / June 15, 2026 | 91–93 | 16,376,514 | **Defensible** |
| 13 | AMPL (1866692) | CEO (spouse's plan) | June 11, 2026 | 91 | 2,275,611 | **Defensible** |
| 14 | LOGI (1032975) | CLO | June 12, 2026 | 91 | 1,648,449 | **Defensible** |
| 15 | DBX (1467623) | Co-CEOs, CFO, CAO | June 4–12, 2026 | 91–103 | 17,953,357 | **Defensible** |
| 16 | EGHT (1023731) | director; CLO | June 12, 2026 | 91 | 211,383 (41% of position) | **Defensible** (fraction leg) |
| 17 | RVMD (1628171) | two officers | June 11 / June 12, 2026 | 91 | 21,878,574 | **Defensible.** Sales under 10b5-1 "instruction letters … to satisfy … tax withholding" were correctly set aside as sell-to-cover ($6,785,640). |
| 18 | PACS (2001184) | CEO | May 18, 2026 | 115–119 | 886,570 | **Defensible**, marginal ($887k against the $500k line). Two March 2026 plans (187–188 d) were correctly called seasoned ($14.8M). |
| 19 | HTFL (1464521) | CFO | June 4, 2026 | 99–106 | 2,982,353 | **Defensible.** The CEO's September 2025 plan is seasoned. |
| 20 | RYTM (1649904) | CEO | June 15, 2026 | 91 | 5,133,442 | **Defensible** |
| 21 | CLOV (1801170) | segment CEO | June 8, 2026 | 99 | 1,416,000 | **Defensible** |
| 22 | SE (1703399) | COO, CPO, GC (via BVI entities) | Mar 26 / May 21 / June 10, 2026 | 93–174 | 21,710,948 | **Defensible** |
| 23 | CRDO (1896237) | CEO | June 10, 2026 | 96 | 2,532,209 | **Defensible.** The CTO's trust plan of September 5, 2025 is seasoned. |
| 24 | CSTL (1447362) | CEO; CCO | June 2 / May 28, 2026 | 101–110 | 687,491 | **Defensible** |

### 4c. Vetoes against the naive baseline only (24)

The strong baseline already agrees with the structural rule on these. They mostly measure the 10b5-1 screen.

| Mechanism | Bundles | Review |
|---|---|---|
| Seasoned plan, dated in the footnote | P (245–349 d), HOOD (Nov 2025 / Aug 2025 plans), IBTA (188 d), WDAY (282–287 d), OMDA (180–181 d), PCOR (275 d), CDNS (183–290 d), UTHR (pre-arranged exercise-and-sell plans of Aug and Nov 2025, 308–402 d) | **8 defensible.** OMDA and CDNS sit within 3 days of the 180-day line. |
| Undated plan (checkbox, or a footnote with no date) | HSY, PATH, VG, CRVL, FLYW, ESNT, LSCC | **7 defensible.** Raw XML was checked, and none carries an adoption date except LSCC. LSCC's `02-18-2026` (MM-DD-YYYY) is not parsed, but it is about 208 d old and so seasoned either way. ESNT is left with $332k and 18.4%, under both cutoffs. |
| Seasoned plan with a wrong "forced" label | SPT | **Defensible decision, wrong label.** "Gift Trust" in a holdings footnote trips `\bgift`. The sale is under a plan adopted September 12, 2025 (364 d), so it is mechanical anyway. |
| Same-filing exercise and sell | DGICA (CEO and CFO), MOD, SCSC (CEO, 2017 options), PGNY (director, `M`+`F`+`S`), PHVS ("scheduled exercise and sale from 10b5-1 trading plan", plus one same-day `M`+`S`) | **5 defensible.** PGNY's 4/A re-reports the original with a corrected price, and every rule counts both (§7). |
| **Plan-date parser miss** | DXCM | **Artifact.** "On June 10, 2026, Mr. Augustinos adopted a 10b5-1 Plan" puts the date *before* the keyword, so the plan reads as undated and therefore mechanical. Read correctly, two sellers are on fresh plans (92–97 d, $982,705), so the bundle is a SIGNAL and should have been an addition against the strong baseline. |
| **Plan-date parser miss** | BNTX | **Artifact.** The CEO's adoption date ("established … on June 3, 2026") appears only in `<remarks>`, which `plan_dates` does not read. Read correctly, it is fresh (100–107 d, $19,400,383), a SIGNAL, and should have been an addition against the strong baseline. |
| Ambiguous plan date | KRRO | **Contestable, not counted.** "Shares were sold pursuant to a Rule 10b5-1 trading plan on April 8, 2026" has no adoption verb. If April 8 is the adoption date, the plan is 156 d old, $686,177, and the bundle is a SIGNAL. |

The 8 vetoes in 4a are also naive switches. Naive totals: 32 raw; 3 artifacts (ZIM, DXCM, BNTX); 1 contestable
(KRRO); **28 defensible**.

**Probably missed switches, not counted:** DXCM and BNTX, and possibly KRRO, are additions against the strong
baseline that the parser hid. With those plan dates read correctly, the strong-baseline count would be 25 or 26.

**Other structural effects that did not switch** (they show the machinery working):

- **Duplicate reports:** SMWB, FANG and CHYM collapsed duplicate reports.
- **Exercise links:** DELL linked Silver Lake's sales to same-day option exercises across its own earlier filings.
  It still alerts.
- **Sell-to-cover inside a fresh-plan bundle:** RVMD and CLOV each split sell-to-cover rows out of a bundle that
  still alerts on its fresh-plan sales.

## 5. Stronger baselines (post-freeze sensitivity)

| Variant | Switches | Defensible | Which |
|---|---:|---:|---|
| V0 naive (frozen) | 32 | 28 | 32 vetoes (§4a, §4c) |
| **V1 strong 20-line (frozen)** | **24** | **23** | 8 vetoes, 16 fresh-plan additions |
| V2 = V1 + drop `S` rows whose footnotes match the sell-to-cover regex (`drv v2`) | 19 | 18 | 16 additions, TFSL, NTSK, ZIM (artifact). With DXCM and BNTX read correctly: 20. |
| V3 = V2 + keep 10b5-1 rows with a footnoted adoption date under 180 d | ~2 | ~2 | TFSL, NTSK (by construction, not run) |

V3 is not a baseline. Its extra screen is the structural rule's plan-age reading, which is the "prior plan
disclosures" headroom Astra lists as the hypothesis. Both V2 and V3 were specified after the switch reasons were
seen.

Dollar-only sensitivity (the fraction leg dropped, raw switches, no manual review), switches against the strong
baseline:

| Dollar cutoff | Raw switches |
|---:|---:|
| $100k | 30 |
| $250k | 27 |
| $500k | 21 |
| $1M | 16 |
| $2M | 14 |

Against the naive baseline the same cutoffs give 37, 33, 29, 18 and 16.

Fresh-plan threshold sensitivity, from the leg ages in §4b:

- All 16 additions survive at 120 days, the longest statutory cooling-off for officers. At that line SE loses only
  its 169–174-day legs and still alerts.
- **None survive at 90 days**, because no plan sale in the sample is under 90 days old (the youngest, 90 d, is a
  TMUS sale below the cutoffs).

So the fresh-plan class is in substance "trades in a plan's first quarter after cooling-off".

## 6. Lookahead and post-freeze checks

- **Same-filing explanations.** Every explanation behind the 23 defensible strong-baseline switches is in the same
  filing as the sale it explains: plan dates, sell-to-cover text, and holdings for exposure. The NTSK duplicate is
  set aside on the *later* of the two filings (`…-001177`); the earlier one keeps the sale.
- **Exercise links.** The rule's ±5-day window could in principle let a later filing explain an earlier sale. Every
  exercise-linked leg in all 150 bundles was traced:
  - each one matches an `M`, `C` or derivative `M` row in its own filing;
  - DELL's one cross-filing link uses a filing accepted 4 minutes *earlier*;
  - no switched packet depends on a cross-filing link.
- **Plan dates.** `plan_dates` keeps only dates on or before the transaction date, and every extracted date is
  before the sale. No footnote refers to an event after its filing's acceptance.
- **Episode timing.** A bundle is judged at the end of its week (latest acceptance `2026-09-18 20:46:46` ET). That
  is the issuer-episode design Astra asked for, not lookahead.
- **No changes after the freeze:**
  - `form4_sell.{ml,mli}`, `form4_sell_test.ml`, `form4.ml` and `dune` are unchanged since `1ec8732a`;
  - the 90 synthetic checks pass;
  - the committed checks were rerun after this report: `nix build --builders '' --cores 1 --max-jobs 1 --no-link
    .#checks.x86_64-linux.ingest-ocaml` and `nix run --builders '' .#guard -- check`, both exit 0.
- **Reproducibility:** the two driver builds give byte-identical verdicts, and every body on disk matches its
  fetch-time hash.

## 7. Limitations and what would overturn this

- **One week, at a seasonal peak for fresh-plan first trades.** Plans adopted in the May–June open window clear the
  90-day cooling-off in early-to-mid September. In 11 of the 16 additions the first fresh-plan sale comes 91–96 days
  after adoption. Without the
  fresh-plan mechanism only 7 switches remain against the strong baseline. A week with half as many fresh-plan
  first trades would sit near the 17 line.
- **The economics of "fresh plan = discretionary" are unverified.** The rule records that an exposure-reduction
  decision was made at most six months earlier. It does not show that the decision was informed. Under the 2023
  rules the first trade can never come within 90 days of adoption.
- **Parser gaps** (none changed the frozen count upward):
  - plan dates written before the adoption verb (DXCM);
  - plan dates in remarks (BNTX);
  - `MM-DD-YYYY` dates (LSCC);
  - net-exercise footnotes (ZIM);
  - `\bgift` matching trust names in holdings footnotes (SPT);
  - amendments counted alongside their originals (PGNY, SMWB's 4/A collapsed only because rows matched exactly).
- **"Defensible" was judged by one reviewer** (this worker) from filing text. There was no second blind reviewer.
- **Overturn test ($0, about 20 minutes of fetching):**
  1. Freeze the fixes above (date before the verb, remarks, `MM-DD-YYYY`, net shares issued, drop the bare
     `\bgift`) together with V2 as the baseline.
  2. Draw a fresh 150-bundle frame from a pre-`2026-11-01` week away from the cooling-off peak, for example Monday
     `2026-10-26` to Friday `2026-10-30`.
  3. Rank 3's gate result is overturned (KILL) if fewer than 17 defensible switches against V2 remain.
- **Next stage if it holds:** a frozen returns test of fresh-plan versus seasoned-plan versus sell-to-cover
  dispositions. That is the first point where prices enter, so its exposure window must be fixed before any
  return is read.

## 8. Bundles (frozen rules)

`SW` marks a switch. Dollars are each rule's counted dollars. The last column is `Form4_sell.reasons`.

| # | Issuer CIK | Ticker | Naive $ | Naive | Strong $ | Strong | Structural $ | Structural | Label | vs naive | vs strong | Structural deltas |
|---:|---|---|---:|---|---:|---|---:|---|---|---|---|---|
| 1 | 2019505 | HIT | 21450 | – | 10716 | – | 21450 | – | BELOW |  |  | fresh plan (kept) $10734 |
| 2 | 4977 | AFL | 9495154 | alert | 1180133 | alert | 1180400 | alert | SIGNAL |  |  | exercise-linked $377494; seasoned/undated plan $7937260 |
| 3 | 1842731 | SMWB | 3627600 | alert | 0 | – | 2269128 | alert | SIGNAL |  | **SW** | duplicate $1358472; fresh plan (kept) $2269128 |
| 4 | 928876 | TSEM | 49894 | – | 49894 | – | 49894 | – | BELOW |  |  |  |
| 5 | 1864843 | ECAT | 4067168 | alert | 4067168 | alert | 4067168 | alert | SIGNAL |  |  |  |
| 6 | 1756908 | PDX | 879142 | alert | 879142 | alert | 879142 | alert | SIGNAL |  |  |  |
| 7 | 76282 | PKOH | 92427 | – | 92427 | – | 92427 | – | BELOW |  |  |  |
| 8 | 1034957 | CRESY | 122900 | – | 122900 | – | 122900 | – | BELOW |  |  |  |
| 9 | 1432133 | KLTR | 48730 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $48730 |
| 10 | 1259429 | OXSQ | 6775 | – | 6775 | – | 6775 | – | BELOW |  |  |  |
| 11 | 1922641 | ENLT | 495708 | – | 495708 | – | 495708 | – | BELOW |  |  |  |
| 12 | 106532 | WEYS | 82083 | – | 82083 | – | 82083 | – | BELOW |  |  |  |
| 13 | 1591588 | GOLD | 4529752 | alert | 4071414 | alert | 4071414 | alert | SIGNAL |  |  | exercise-linked $458338 |
| 14 | 1830487 | PHVS | 4967724 | alert | 53439 | – | 54938 | – | MECHANICAL | **SW** |  | exercise-linked $1716188; seasoned/undated plan $3196598 |
| 15 | 800457 | DGICA | 865170 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | exercise-linked $865170 |
| 16 | 860413 | FIBK | 1029476 | alert | 1029476 | alert | 1029476 | alert | SIGNAL |  |  |  |
| 17 | 914208 | IVZ | 97320 | – | 97320 | – | 97320 | – | BELOW |  |  |  |
| 18 | 2026478 | NMAX | 4083771 | alert | 4083771 | alert | 4083771 | alert | SIGNAL |  |  |  |
| 19 | 1094972 | UGP | 681600 | alert | 681600 | alert | 681600 | alert | SIGNAL |  |  |  |
| 20 | 67347 | MOD | 776372 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | exercise-linked $776372 |
| 21 | 1332551 | ACR | 20002 | – | 20002 | – | 0 | – | MECHANICAL |  |  | sell-to-cover $20002 |
| 22 | 1658551 | AMLX | 2944962 | alert | 2944962 | alert | 0 | – | MECHANICAL | **SW** | **SW** | sell-to-cover $2944962 |
| 23 | 1842827 | BZ | 6570922 | alert | 6118209 | alert | 6118209 | alert | SIGNAL |  |  | sell-to-cover $452712 |
| 24 | 1840706 | SOPH | 183163 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $183163 |
| 25 | 88941 | SMTC | 987190 | alert | 877978 | alert | 877978 | alert | SIGNAL |  |  | seasoned/undated plan $109212 |
| 26 | 47111 | HSY | 8644376 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $8644376 |
| 27 | 1093557 | DXCM | 1125573 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $1125573 |
| 28 | 1281761 | RF | 23 | – | 23 | – | 23 | – | BELOW |  |  |  |
| 29 | 882508 | QUIK | 950769 | alert | 935109 | alert | 15660 | – | MECHANICAL | **SW** | **SW** | sell-to-cover $935109; fresh plan (kept) $15660 |
| 30 | 1120193 | NDAQ | 105998 | – | 0 | – | 105998 | – | BELOW |  |  | fresh plan (kept) $105998 |
| 31 | 1703647 | KRRO | 686245 | alert | 0 | – | 69 | – | MECHANICAL | **SW** |  | seasoned/undated plan $686177; fresh plan (kept) $69 |
| 32 | 1477449 | TDOC | 108682 | – | 108682 | – | 0 | – | MECHANICAL |  |  | sell-to-cover $108682 |
| 33 | 1539838 | FANG | 3744043302 | alert | 3744043302 | alert | 1880349211 | alert | SIGNAL |  |  | duplicate $1863694090 |
| 34 | 57131 | LZB | 154233 | – | 154233 | – | 154233 | – | BELOW |  |  |  |
| 35 | 1023128 | LAD | 27805 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $27805 |
| 36 | 2027317 | CURB | 93939 | – | 93939 | – | 93939 | – | BELOW |  |  |  |
| 37 | 1157647 | WNEB | 47499 | – | 47499 | – | 47499 | – | BELOW |  |  |  |
| 38 | 1673743 | HNGE | 36224879 | alert | 0 | – | 36224879 | alert | SIGNAL |  | **SW** | fresh plan (kept) $36224879 |
| 39 | 1968915 | PHIN | 668822 | alert | 668822 | alert | 668822 | alert | SIGNAL |  |  |  |
| 40 | 1002910 | AEE | 26171 | – | 26171 | – | 26171 | – | BELOW |  |  |  |
| 41 | 2488 | AMD | 56828822 | alert | 0 | – | 56828822 | alert | SIGNAL |  | **SW** | fresh plan (kept) $56828822 |
| 42 | 1397911 | LPLA | 153049 | – | 153049 | – | 153049 | – | BELOW |  |  |  |
| 43 | 1047335 | NHC | 2147363 | alert | 2147363 | alert | 2147363 | alert | SIGNAL |  |  |  |
| 44 | 1070680 | CFBK | 14144 | – | 14144 | – | 14144 | – | BELOW |  |  |  |
| 45 | 1835963 | GLBE | 469841 | – | 0 | – | 469841 | – | BELOW |  |  | fresh plan (kept) $469841 |
| 46 | 1451809 | SITM | 1875000 | alert | 1875000 | alert | 1875000 | alert | SIGNAL |  |  |  |
| 47 | 1639691 | LIVN | 273032 | alert | 273032 | alert | 273032 | alert | SIGNAL |  |  |  |
| 48 | 1682852 | MRNA | 16376514 | alert | 0 | – | 16376514 | alert | SIGNAL |  | **SW** | fresh plan (kept) $16376514 |
| 49 | 1078075 | NTCT | 266000 | – | 0 | – | 266000 | – | BELOW |  |  | fresh plan (kept) $266000 |
| 50 | 1474432 | P | 16152223 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $16152223 |
| 51 | 1437107 | WBD | 1007007 | alert | 1007007 | alert | 1007007 | alert | SIGNAL |  |  |  |
| 52 | 1002047 | NTAP | 9685266 | alert | 1159547 | alert | 9500526 | alert | SIGNAL |  |  | seasoned/undated plan $184740; fresh plan (kept) $8340979 |
| 53 | 1596993 | LPG | 1245200 | alert | 1245200 | alert | 1245200 | alert | SIGNAL |  |  |  |
| 54 | 1734722 | PATH | 2985252 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $2985252 |
| 55 | 1369290 | MYO | 19684 | – | 19684 | – | 19684 | – | BELOW |  |  |  |
| 56 | 918965 | SCSC | 4612747 | alert | 174000 | – | 174000 | – | MECHANICAL | **SW** |  | exercise-linked $4438747 |
| 57 | 1743905 | RVSN | 4000 | – | 0 | – | 4000 | – | BELOW |  |  | fresh plan (kept) $4000 |
| 58 | 1897762 | INGM | 410368875 | alert | 410368875 | alert | 410368875 | alert | SIGNAL |  |  |  |
| 59 | 1460329 | FLNT | 89764 | – | 89764 | – | 82382 | – | BELOW |  |  | duplicate $7382 |
| 60 | 1487197 | BRFH | 35337 | – | 35337 | – | 35337 | – | BELOW |  |  |  |
| 61 | 1783879 | HOOD | 6223279 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $6223279 |
| 62 | 1889539 | CRBG | 305760 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $305760 |
| 63 | 1753539 | BKSY | 1771469 | alert | 1771469 | alert | 0 | – | MECHANICAL | **SW** | **SW** | sell-to-cover $1771469 |
| 64 | 1403568 | ULTA | 322388 | – | 322388 | – | 322388 | – | BELOW |  |  |  |
| 65 | 1795586 | CHYM | 281935002 | alert | 278537396 | alert | 165762286 | alert | SIGNAL |  |  | duplicate $116172716; fresh plan (kept) $3397606 |
| 66 | 1538379 | IBTA | 1609724 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $1609724 |
| 67 | 1327811 | WDAY | 37272548 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $37272548 |
| 68 | 1082554 | UTHR | 28032743 | alert | 49575 | – | 49586 | – | MECHANICAL | **SW** |  | exercise-linked $65752; seasoned/undated plan $27917405 |
| 69 | 1835830 | KVYO | 37085 | – | 0 | – | 37085 | – | BELOW |  |  | fresh plan (kept) $37085 |
| 70 | 1776985 | BNTX | 19400383 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $19400383 |
| 71 | 1327688 | OOMA | 1867005 | alert | 1822201 | alert | 1867005 | alert | SIGNAL |  |  | fresh plan (kept) $44804 |
| 72 | 886163 | LGND | 342000 | alert | 342000 | alert | 342000 | alert | SIGNAL |  |  |  |
| 73 | 1866692 | AMPL | 2275611 | alert | 0 | – | 2275611 | alert | SIGNAL |  | **SW** | fresh plan (kept) $2275611 |
| 74 | 1038773 | SMBK | 11972 | – | 11972 | – | 11972 | – | BELOW |  |  |  |
| 75 | 1042046 | AFG | 183971 | – | 183971 | – | 183971 | – | BELOW |  |  |  |
| 76 | 1001316 | TGTX | 274800 | – | 274800 | – | 274800 | – | BELOW |  |  |  |
| 77 | 1818644 | LIDR | 10146 | – | 10146 | – | 10146 | – | BELOW |  |  |  |
| 78 | 1468642 | AUGO | 11636933 | alert | 11636933 | alert | 5418432 | alert | SIGNAL |  |  | exercise-linked $6218501 |
| 79 | 2007855 | VG | 14003794 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $14003794 |
| 80 | 1611115 | OMDA | 564043 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $564043 |
| 81 | 1177609 | FIVE | 1573029 | alert | 1573029 | alert | 1573029 | alert | SIGNAL |  |  |  |
| 82 | 1448893 | ESNT | 709342 | alert | 0 | – | 332372 | – | MECHANICAL | **SW** |  | seasoned/undated plan $376970; fresh plan (kept) $160622 |
| 83 | 1032975 | LOGI | 1648449 | alert | 0 | – | 1648449 | alert | SIGNAL |  | **SW** | fresh plan (kept) $1648449 |
| 84 | 1360442 | CBDS | 5010 | – | 5010 | – | 5010 | – | BELOW |  |  |  |
| 85 | 821189 | EOG | 1085728 | alert | 1085728 | alert | 1085728 | alert | SIGNAL |  |  |  |
| 86 | 1467623 | DBX | 17953357 | alert | 0 | – | 17953357 | alert | SIGNAL |  | **SW** | fresh plan (kept) $17953357 |
| 87 | 1528396 | GWRE | 175044 | – | 0 | – | 0 | – | MECHANICAL |  |  | sell-to-cover $175044 |
| 88 | 1069183 | AXON | 488618 | – | 0 | – | 488618 | – | BELOW |  |  | fresh plan (kept) $488618 |
| 89 | 1593275 | HG | 1972764 | alert | 1972764 | alert | 1972764 | alert | SIGNAL |  |  |  |
| 90 | 1323885 | ATRC | 288071 | – | 288071 | – | 288071 | – | BELOW |  |  |  |
| 91 | 1551306 | PGNY | 633216 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | exercise-linked $633216 |
| 92 | 1878057 | SGHC | 321307 | alert | 321307 | alert | 321307 | alert | SIGNAL |  |  |  |
| 93 | 1023731 | EGHT | 211383 | alert | 0 | – | 211383 | alert | SIGNAL |  | **SW** | fresh plan (kept) $211383 |
| 94 | 43920 | GEF, GEF-B | 166290 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $166290 |
| 95 | 1628171 | RVMD | 28664214 | alert | 0 | – | 21878574 | alert | SIGNAL |  | **SW** | sell-to-cover $6785640; fresh plan (kept) $21878574 |
| 96 | 1474627 | NEGG | 1154438 | alert | 1154438 | alert | 1154438 | alert | SIGNAL |  |  |  |
| 97 | 1538716 | OPRT | 55240 | – | 55240 | – | 0 | – | MECHANICAL |  |  | sell-to-cover $55240 |
| 98 | 1576280 | GH | 3347293 | alert | 3182443 | alert | 3182443 | alert | SIGNAL |  |  | seasoned/undated plan $164850 |
| 99 | 1552033 | TRU | 1891936 | alert | 1793099 | alert | 1793099 | alert | SIGNAL |  |  | seasoned/undated plan $98837 |
| 100 | 1232524 | JAZZ | 289128 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $289128 |
| 101 | 2001184 | PACS | 15656585 | alert | 0 | – | 886570 | alert | SIGNAL |  | **SW** | seasoned/undated plan $14770015; fresh plan (kept) $886570 |
| 102 | 813672 | CDNS | 605632 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $605632 |
| 103 | 1464521 | HTFL | 4801957 | alert | 0 | – | 2982353 | alert | SIGNAL |  | **SW** | seasoned/undated plan $1819605; fresh plan (kept) $2982353 |
| 104 | 1590895 | CZR | 835250 | alert | 835250 | alert | 835250 | alert | SIGNAL |  |  |  |
| 105 | 849146 | LFVN | 55649 | – | 55649 | – | 55649 | – | BELOW |  |  |  |
| 106 | 1661053 | NVNO | 123 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $123 |
| 107 | 858877 | CSCO | 304720 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $304720 |
| 108 | 1283699 | TMUS | 137671 | – | 0 | – | 137671 | – | BELOW |  |  | fresh plan (kept) $137671 |
| 109 | 788920 | PDEX | 45412 | – | 0 | – | 45412 | – | BELOW |  |  | fresh plan (kept) $45412 |
| 110 | 1090012 | DVN | 344218 | – | 344218 | – | 344218 | – | BELOW |  |  |  |
| 111 | 1649904 | RYTM | 5133442 | alert | 0 | – | 5133442 | alert | SIGNAL |  | **SW** | fresh plan (kept) $5133442 |
| 112 | 899460 | MNKD | 127856 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $127856 |
| 113 | 70318 | THC | 5801530 | alert | 5801530 | alert | 5801530 | alert | SIGNAL |  |  |  |
| 114 | 1156375 | CME | 140055 | – | 140055 | – | 140055 | – | BELOW |  |  |  |
| 115 | 2063196 | NTSK | 316506 | alert | 316506 | alert | 0 | – | MECHANICAL | **SW** | **SW** | duplicate $158253; exercise-linked $158253 |
| 116 | 1699350 | SI | 187706 | – | 0 | – | 0 | – | MECHANICAL |  |  | exercise-linked $187706 |
| 117 | 1082324 | VHC | 232293 | – | 0 | – | 232293 | – | BELOW |  |  | fresh plan (kept) $232293 |
| 118 | 1611052 | PCOR | 3001357 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $3001357 |
| 119 | 1801170 | CLOV | 1619717 | alert | 103200 | – | 1519200 | alert | SIGNAL |  | **SW** | sell-to-cover $91758; seasoned/undated plan $8760; fresh plan (kept) $1416000 |
| 120 | 1023024 | ANIP | 490325 | – | 0 | – | 454930 | – | BELOW |  |  | seasoned/undated plan $35395; fresh plan (kept) $454930 |
| 121 | 1419951 | DTST | 10238 | – | 10238 | – | 0 | – | MECHANICAL |  |  | sell-to-cover $10238 |
| 122 | 1641614 | PMTS | 54900786 | alert | 54900786 | alert | 54900786 | alert | SIGNAL |  |  |  |
| 123 | 1898718 | GMRS | 28711761 | alert | 28193261 | alert | 0 | – | MECHANICAL | **SW** | **SW** | sell-to-cover $28711761 |
| 124 | 1703399 | SE | 21710948 | alert | 0 | – | 21710948 | alert | SIGNAL |  | **SW** | fresh plan (kept) $21710948 |
| 125 | 1862044 | ZKH | 774703 | alert | 774703 | alert | 774703 | alert | SIGNAL |  |  |  |
| 126 | 1956166 | PMA | 128868 | alert | 128868 | alert | 128868 | alert | SIGNAL |  |  |  |
| 127 | 1381668 | TFSL | 169400 | alert | 169400 | alert | 169400 | – | BELOW | **SW** | **SW** |  |
| 128 | 1654126 | ZIM | 931838 | alert | 931838 | alert | 123818 | – | MECHANICAL | **SW** | **SW** | exercise-linked $808020 |
| 129 | 894405 | ARCB | 115502 | – | 115502 | – | 115502 | – | BELOW |  |  |  |
| 130 | 1412502 | NONE | 26 | – | 26 | – | 26 | – | BELOW |  |  |  |
| 131 | 855658 | LSCC | 679991 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $679991 |
| 132 | 1046025 | HFWA | 37134 | – | 37134 | – | 37134 | – | BELOW |  |  |  |
| 133 | 729580 | BELFB | 235150 | – | 235150 | – | 235150 | – | BELOW |  |  |  |
| 134 | 903419 | ALRS | 19779 | – | 19779 | – | 19779 | – | BELOW |  |  |  |
| 135 | 874866 | CRVL | 11103358 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $11103358 |
| 136 | 879526 | WNC | 122500 | – | 122500 | – | 122500 | – | BELOW |  |  |  |
| 137 | 1580560 | FLYW | 659728 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | seasoned/undated plan $659728 |
| 138 | 1807794 | CRDO | 7007394 | alert | 0 | – | 2532209 | alert | SIGNAL |  | **SW** | seasoned/undated plan $4475185; fresh plan (kept) $2532209 |
| 139 | 1169561 | CVLT | 201440 | – | 201440 | – | 201440 | – | BELOW |  |  |  |
| 140 | 1845338 | MNDY | 75643 | – | 75643 | – | 0 | – | MECHANICAL |  |  | sell-to-cover $75643 |
| 141 | 1517375 | SPT | 430760 | alert | 0 | – | 0 | – | MECHANICAL | **SW** |  | forced $430760 |
| 142 | 821483 | PARR | 322368 | – | 322368 | – | 322368 | – | BELOW |  |  |  |
| 143 | 1350102 | ASTI | 64103 | – | 64103 | – | 64103 | – | BELOW |  |  |  |
| 144 | 1076930 | NOVT | 97859 | – | 0 | – | 97859 | – | BELOW |  |  | fresh plan (kept) $97859 |
| 145 | 1571996 | DELL | 322530127 | alert | 27459549 | alert | 24422968 | alert | SIGNAL |  |  | exercise-linked $298107160 |
| 146 | 1447362 | CSTL | 687491 | alert | 0 | – | 687491 | alert | SIGNAL |  | **SW** | fresh plan (kept) $687491 |
| 147 | 1759425 | MIRM | 978093 | alert | 978093 | alert | 0 | – | MECHANICAL | **SW** | **SW** | sell-to-cover $978093 |
| 148 | 1001250 | EL | 10049063 | alert | 10049063 | alert | 10049063 | alert | SIGNAL |  |  |  |
| 149 | 1355790 | ISCO | 10497 | – | 10497 | – | 10497 | – | BELOW |  |  |  |
| 150 | 1735707 | GTX | 4984 | – | 0 | – | 0 | – | MECHANICAL |  |  | seasoned/undated plan $4984 |

## 9. Filings (458)

Acceptance times are `ACCEPTANCE-DATETIME` from the SEC header, in US Eastern time (EDT in September), converted to
UTC. Fetch times are request times (session 1 for Monday and Tuesday filings, session 2 for Wednesday to Friday).
Bytes and SHA-256 are for the full-submission `.txt` as received; rows are sorted by issuer CIK, then acceptance.

| Issuer CIK | Accession | Form | Filed | Accepted (ET) | Accepted (UTC) | Fetched (UTC) | Bytes | SHA-256 |
|---|---|---|---|---|---|---|---:|---|
| 2488 | `0000002488-26-000178` | 4 | 2026-09-14 | `2026-09-14 16:19:52` | `2026-09-14T20:19:52Z` | `2026-12-15T06:12:03Z` | 52877 | `df0cf644688932366dc68234e96633bc0c0f6406580727b7189842630bd91841` |
| 2488 | `0000002488-26-000180` | 4 | 2026-09-17 | `2026-09-17 16:21:30` | `2026-09-17T20:21:30Z` | `2026-12-15T10:35:28Z` | 23967 | `b8cd64b0bb181bbe8ac4c6491373fc2f1842b34830c42ef085ea45b909a36abf` |
| 4977 | `0001104659-26-107303` | 4 | 2026-09-14 | `2026-09-14 09:00:14` | `2026-09-14T13:00:14Z` | `2026-12-15T06:14:59Z` | 8920 | `f0145719bb70b907c0db44111be3c35453047cfdc5b16345d3412210e80c5c90` |
| 4977 | `0001104659-26-107732` | 4 | 2026-09-15 | `2026-09-15 09:00:16` | `2026-09-15T13:00:16Z` | `2026-12-15T06:20:54Z` | 8920 | `aedb910cb99778ff737ac6dfb7b2d535f2a206912a9e641a1ed9338c61b3778a` |
| 4977 | `0001104659-26-108107` | 4 | 2026-09-16 | `2026-09-16 09:00:19` | `2026-09-16T13:00:19Z` | `2026-12-15T10:35:33Z` | 8920 | `71ae44237b8f5fd90f443918db0d545e0441ebb842db1c703ebc2a4362db4317` |
| 4977 | `0001104659-26-108452` | 4 | 2026-09-17 | `2026-09-17 09:00:29` | `2026-09-17T13:00:29Z` | `2026-12-15T10:35:33Z` | 8920 | `143aa352fcf379453518bcd05745bcd23e3d0bef5a5f885da36d83bdf1c7e8b1` |
| 4977 | `0000004977-26-000102` | 4 | 2026-09-17 | `2026-09-17 16:22:54` | `2026-09-17T20:22:54Z` | `2026-12-15T10:35:32Z` | 5345 | `6f558578ccc206f6a8151b8ca7c5f77e2ae0f57967de944249ab9f550a53915f` |
| 4977 | `0001104659-26-108798` | 4 | 2026-09-18 | `2026-09-18 10:44:44` | `2026-09-18T14:44:44Z` | `2026-12-15T10:35:34Z` | 8921 | `f23ac43941baad5b20f1f4df1dfa55720630d2ba6c5d50a2f0cb5f673cd28618` |
| 4977 | `0000004977-26-000104` | 4 | 2026-09-18 | `2026-09-18 16:45:42` | `2026-09-18T20:45:42Z` | `2026-12-15T10:35:32Z` | 9902 | `5696a53e4cc56e751fcbf7a07560796574c377365ff45bf06ca9c4f08e064d75` |
| 43920 | `0000043920-26-000132` | 4 | 2026-09-14 | `2026-09-14 18:03:20` | `2026-09-14T22:03:20Z` | `2026-12-15T06:13:58Z` | 5409 | `fdf00b8c5afba09e3807430e4a439cf83ee444902972be1a797445f5401a8ced` |
| 47111 | `0000950142-26-002543` | 4 | 2026-09-14 | `2026-09-14 16:02:17` | `2026-09-14T20:02:17Z` | `2026-12-15T06:16:34Z` | 21559 | `e87c2167bfd756acd031a28a0f970a6bf2106ef54dd27130385261d9389f1b8d` |
| 47111 | `0000950142-26-002557` | 4 | 2026-09-16 | `2026-09-16 17:15:39` | `2026-09-16T21:15:39Z` | `2026-12-15T10:35:31Z` | 32864 | `69ccecd9da6028860eb45e06373f98d2a96b45599ab819ebcc87c4ed6712e56c` |
| 47111 | `0000047111-26-000240` | 4 | 2026-09-17 | `2026-09-17 16:20:51` | `2026-09-17T20:20:51Z` | `2026-12-15T10:35:29Z` | 4603 | `997f6f2273ebe5b7822c97d9c831569ae597ce16ce48884f9a1f6f45433396e6` |
| 47111 | `0000047111-26-000241` | 4 | 2026-09-17 | `2026-09-17 16:22:51` | `2026-09-17T20:22:51Z` | `2026-12-15T10:35:30Z` | 4602 | `e703713ff6787c5342dab86c60d8e236bd29e25bfab5173ecfbc328445c9d1ab` |
| 47111 | `0000047111-26-000242` | 4 | 2026-09-17 | `2026-09-17 16:24:21` | `2026-09-17T20:24:21Z` | `2026-12-15T10:35:30Z` | 4634 | `a1a43cd86a50c892a8a6ee9004b42a4852c4cd861fee9dfe272ba2fe6534e4b3` |
| 57131 | `0001945571-26-000005` | 4 | 2026-09-14 | `2026-09-14 16:08:05` | `2026-09-14T20:08:05Z` | `2026-12-15T06:15:54Z` | 5122 | `94b06d64c950013063f19aabe55cb0bd4c976934b2e0aebabc7c8a5be9abc89e` |
| 67347 | `0001729366-26-000012` | 4 | 2026-09-14 | `2026-09-14 15:03:18` | `2026-09-14T19:03:18Z` | `2026-12-15T06:14:43Z` | 15372 | `2dca77f698e67c76439acbd8f19e49ad18beb33186fce94b6d6e9135b58e26f5` |
| 70318 | `0001193125-26-391004` | 4 | 2026-09-14 | `2026-09-14 20:00:05` | `2026-09-15T00:00:05Z` | `2026-12-15T06:10:33Z` | 5157 | `f9985dc304ac3300ce9390af8575bdfed5d75164758b0ccccf92c7a95b44cb0c` |
| 70318 | `0001193125-26-393422` | 4 | 2026-09-16 | `2026-09-16 20:00:03` | `2026-09-17T00:00:03Z` | `2026-12-15T10:35:35Z` | 8278 | `4fb748893dd4315f918d5fb14a45e7feefe19db2afdb9113a64e6c2237ba42c9` |
| 76282 | `0001628280-26-061722` | 4 | 2026-09-14 | `2026-09-14 09:43:40` | `2026-09-14T13:43:40Z` | `2026-12-15T06:10:41Z` | 6167 | `97b9ffd03a041badc663f5fb3b2492a15bf0ac2c3cb7514214a2fcc99da4a19e` |
| 88941 | `0001514954-26-000033` | 4 | 2026-09-14 | `2026-09-14 16:01:25` | `2026-09-14T20:01:25Z` | `2026-12-15T06:13:01Z` | 8964 | `73cc3594ceaa5f9d1ef4d43fd7490f9926131d6bdd3030e5a6030934188a3a6f` |
| 88941 | `0001994152-26-000018` | 4 | 2026-09-14 | `2026-09-14 16:01:50` | `2026-09-14T20:01:50Z` | `2026-12-15T06:16:03Z` | 9740 | `8acbf7ee45d4755f73b2c37a65ffd74821cf7b51aa0973d18dbc6c48d36c4dfc` |
| 88941 | `0001189923-26-000023` | 4 | 2026-09-14 | `2026-09-14 16:02:37` | `2026-09-14T20:02:37Z` | `2026-12-15T06:10:33Z` | 8329 | `fe6136f216aa961479e48e96b0b9c12f0fcc00e734767b26879dfc9382aea123` |
| 88941 | `0001801730-26-000016` | 4 | 2026-09-14 | `2026-09-14 16:02:58` | `2026-09-14T20:02:58Z` | `2026-12-15T06:15:02Z` | 8308 | `96b456cc9bbd0732c12d8cd2b4c403114f4cff8e7444553378fd07e0613458a6` |
| 88941 | `0001156899-26-000033` | 4 | 2026-09-14 | `2026-09-14 16:03:27` | `2026-09-14T20:03:27Z` | `2026-12-15T06:10:21Z` | 8335 | `9bab143035f19898369f30dcc994f5ffc8946dc17308b53752917124c70fc5dc` |
| 88941 | `0001753689-26-000005` | 4 | 2026-09-18 | `2026-09-18 16:01:10` | `2026-09-18T20:01:10Z` | `2026-12-15T10:35:53Z` | 4816 | `279de6e37ce0bcfbda2b032d75a0c2d03b66983dcdc667f99185ed89ef8b38c8` |
| 106532 | `0001692581-26-000008` | 4 | 2026-09-14 | `2026-09-14 11:18:31` | `2026-09-14T15:18:31Z` | `2026-12-15T06:09:54Z` | 7648 | `82000642674d06710e42b91f59b116169c3797f83df5604a43b34c32cde53dd7` |
| 106532 | `0001312596-26-000014` | 4 | 2026-09-15 | `2026-09-15 13:43:41` | `2026-09-15T17:43:41Z` | `2026-12-15T06:17:18Z` | 9106 | `72de6144a1b619cff0a6f94c3436ef314a8402a59dd09453e0b4779a4545c5c4` |
| 729580 | `0001437749-26-030431` | 4 | 2026-09-15 | `2026-09-15 14:54:05` | `2026-09-15T18:54:05Z` | `2026-12-15T06:20:20Z` | 4926 | `9bf8c4da9b4e8829dae64cee97c57dc63ca57ac6dad25a9baed0c231d010bfd0` |
| 788920 | `0001079973-26-001259` | 4 | 2026-09-14 | `2026-09-14 19:30:03` | `2026-09-14T23:30:03Z` | `2026-12-15T06:13:31Z` | 7679 | `6e5fbe5367c67c3d693133e287e5d957d8eb95b8176b298effbf15fc310dd501` |
| 800457 | `0001527106-26-000006` | 4 | 2026-09-14 | `2026-09-14 13:05:16` | `2026-09-14T17:05:16Z` | `2026-12-15T06:13:05Z` | 8706 | `f7b9d33e18cd0cb7bfe0082c2b15cd4dadee12b8c987a74cacb323bf53c1cf19` |
| 800457 | `0001327749-26-000006` | 4 | 2026-09-14 | `2026-09-14 13:08:55` | `2026-09-14T17:08:55Z` | `2026-12-15T06:11:32Z` | 9963 | `de9582d9db015f41cf3dd1bc66fc184b9d77b3fe9e548106cc0b2a6cc8f9deb4` |
| 800457 | `0000935596-26-000026` | 4 | 2026-09-14 | `2026-09-14 13:11:33` | `2026-09-14T17:11:33Z` | `2026-12-15T06:16:34Z` | 6726 | `b28569170048cf0eed0561499d9489b2528d4d1ad3b220690054d7f1971744da` |
| 813672 | `0000813672-26-000099` | 4 | 2026-09-14 | `2026-09-14 18:41:33` | `2026-09-14T22:41:33Z` | `2026-12-15T06:12:45Z` | 11140 | `7d0263acbc9abf83e19506992bbce96f27243f63a51415a22fc26343d1703387` |
| 813672 | `0000813672-26-000100` | 4 | 2026-09-17 | `2026-09-17 17:41:53` | `2026-09-17T21:41:53Z` | `2026-12-15T10:35:35Z` | 10013 | `8ea5e1065b0735eb69f7a9c2694fd68e1bd48c3d2fb9cb43d3dc4d3a31a55a52` |
| 813672 | `0000813672-26-000101` | 4 | 2026-09-17 | `2026-09-17 17:41:58` | `2026-09-17T21:41:58Z` | `2026-12-15T10:35:36Z` | 4842 | `7f494531e501c2626ad5810ea22a0afdd0a36c50402749312168c363806d2b2d` |
| 813672 | `0000813672-26-000102` | 4 | 2026-09-17 | `2026-09-17 17:42:04` | `2026-09-17T21:42:04Z` | `2026-12-15T10:35:36Z` | 4853 | `6c75ee0fd0afeef00bfc1e856ba2eb2638a95c225e7203645fe22fe16290cd5c` |
| 813672 | `0000813672-26-000103` | 4 | 2026-09-17 | `2026-09-17 17:42:10` | `2026-09-17T21:42:10Z` | `2026-12-15T10:35:37Z` | 4850 | `9676540adf5aa131bf643fbbf2751e3fd55a2466980bb31a5c28901474110b79` |
| 821189 | `0000821189-26-000174` | 4 | 2026-09-14 | `2026-09-14 17:22:06` | `2026-09-14T21:22:06Z` | `2026-12-15T06:11:44Z` | 6613 | `342ae222dbc2522e41ad6d9ff447681bb3f85838cbdf6d3b967ea001661075b2` |
| 821189 | `0000821189-26-000177` | 4 | 2026-09-17 | `2026-09-17 11:37:47` | `2026-09-17T15:37:47Z` | `2026-12-15T10:35:37Z` | 8368 | `603545358b7aec369fbfa43232778e7f2d8b389687d20d86a4198b6c883a2bbc` |
| 821189 | `0000821189-26-000179` | 4 | 2026-09-17 | `2026-09-17 11:44:22` | `2026-09-17T15:44:22Z` | `2026-12-15T10:35:38Z` | 6774 | `0ad265fe2763385ff876a8051711522a4115908334197364e4e83e39ee77ab03` |
| 821189 | `0000821189-26-000181` | 4 | 2026-09-17 | `2026-09-17 11:48:09` | `2026-09-17T15:48:09Z` | `2026-12-15T10:35:39Z` | 4665 | `100e7936fbac794bafae132e8e1fefe9c1a63dfdcdc5b5b0d994309d25537b2f` |
| 821189 | `0000821189-26-000183` | 4 | 2026-09-17 | `2026-09-17 11:51:16` | `2026-09-17T15:51:16Z` | `2026-12-15T10:35:40Z` | 4671 | `2973bcc257626663b7682db24732e74f2f8d7a9bda5928f6d9ced8db17d8021d` |
| 821189 | `0000821189-26-000185` | 4 | 2026-09-17 | `2026-09-17 11:56:26` | `2026-09-17T15:56:26Z` | `2026-12-15T10:35:41Z` | 4698 | `d690502298536e263640351de9a00ca43cf4ad3885f80ab49c2c848cde6ed29e` |
| 821483 | `0001437749-26-030443` | 4 | 2026-09-15 | `2026-09-15 16:03:15` | `2026-09-15T20:03:15Z` | `2026-12-15T06:22:48Z` | 4749 | `48056a6a1f99b7f2a5fe4f329f1ca91d1cc92d6ebdc3cd166599427a64d149cf` |
| 849146 | `0001193125-26-390923` | 4 | 2026-09-14 | `2026-09-14 18:55:59` | `2026-09-14T22:55:59Z` | `2026-12-15T06:15:53Z` | 7992 | `29b659a07c6f1f2a822b3deb8d2020a114a8549e07c639be6a0f0d1792e1243b` |
| 849146 | `0001193125-26-390924` | 4 | 2026-09-14 | `2026-09-14 18:56:13` | `2026-09-14T22:56:13Z` | `2026-12-15T06:15:41Z` | 4893 | `de71063c1050acafabbdb75aa2068402e318c063fa8e15dda6665ebe3cd93323` |
| 849146 | `0001193125-26-394331` | 4 | 2026-09-17 | `2026-09-17 16:05:16` | `2026-09-17T20:05:16Z` | `2026-12-15T10:35:41Z` | 4625 | `6fd496e8512fa2cc58c8fc93dab66ac80641a8fb777452f09f59351c90c3cade` |
| 855658 | `0001437749-26-030427` | 4 | 2026-09-15 | `2026-09-15 14:07:46` | `2026-09-15T18:07:46Z` | `2026-12-15T06:22:24Z` | 9461 | `23b98e44ccc502218a498221d8046b1ba92b910396e51115912a7335ee10317d` |
| 855658 | `0001437749-26-030535` | 4 | 2026-09-16 | `2026-09-16 15:31:00` | `2026-09-16T19:31:00Z` | `2026-12-15T10:35:42Z` | 8790 | `2176b5ae4972ba2cf38bd1117041e3ed500cd3d0ba2a25c986b16618e2e681c7` |
| 858877 | `0000858877-26-000137` | 4 | 2026-09-14 | `2026-09-14 19:11:11` | `2026-09-14T23:11:11Z` | `2026-12-15T06:16:27Z` | 6809 | `403cf4186407288c987ee5e0e7126e9039685c1889f1258457bf4c7f3ab120f9` |
| 858877 | `0000858877-26-000138` | 4 | 2026-09-14 | `2026-09-14 19:11:30` | `2026-09-14T23:11:30Z` | `2026-12-15T06:16:24Z` | 6809 | `d2fbd6fc424df33f044c6ad8fc556661482456df7cb6a6acee40cc1736dc510e` |
| 858877 | `0002015287-26-000020` | 4 | 2026-09-14 | `2026-09-14 19:13:02` | `2026-09-14T23:13:02Z` | `2026-12-15T06:16:13Z` | 6856 | `f6a21643085a7dcbc604448c8730711b58838b1efadb9abb9f8ecec408aadcd4` |
| 858877 | `0001784171-26-000005` | 4 | 2026-09-17 | `2026-09-17 16:39:57` | `2026-09-17T20:39:57Z` | `2026-12-15T10:35:47Z` | 5128 | `89417a58bd04d97c3dd9d206fe3b5e8bb271077b09a26dec39947453b461c34a` |
| 858877 | `0001116268-26-000015` | 4 | 2026-09-17 | `2026-09-17 16:40:12` | `2026-09-17T20:40:12Z` | `2026-12-15T10:35:47Z` | 5198 | `e076fa90f2b9ec2e88d73556348147c9eed411850fc0d4ca44bee24d48e8319d` |
| 858877 | `0000858877-26-000140` | 4 | 2026-09-17 | `2026-09-17 16:40:32` | `2026-09-17T20:40:32Z` | `2026-12-15T10:35:43Z` | 6005 | `092a06a68763aa6fdeda80d3be491e0fbc71e6e34b5146c1f747e8fe120785b8` |
| 858877 | `0000858877-26-000147` | 4 | 2026-09-18 | `2026-09-18 18:58:33` | `2026-09-18T22:58:33Z` | `2026-12-15T10:35:43Z` | 5050 | `4b76ff923140bc8c0f32f9e8e77dd47645be5745d1e83cff441e3b59de58075b` |
| 858877 | `0000858877-26-000148` | 4 | 2026-09-18 | `2026-09-18 18:58:43` | `2026-09-18T22:58:43Z` | `2026-12-15T10:35:44Z` | 5232 | `c4df6efed468e2735497e2e16356442c87d7cada3a1217536587116dc11bbdcb` |
| 858877 | `0002015287-26-000022` | 4 | 2026-09-18 | `2026-09-18 18:58:57` | `2026-09-18T22:58:57Z` | `2026-12-15T10:35:48Z` | 5282 | `25a738fba82408a58930f6758d6485979037fdc6c83707b39e935ea99cf0eef9` |
| 858877 | `0000858877-26-000149` | 4 | 2026-09-18 | `2026-09-18 18:59:11` | `2026-09-18T22:59:11Z` | `2026-12-15T10:35:44Z` | 5465 | `752aec85f69c4cfbfb439cab03fc455dd3c94b5b6741ce8ace3eeb690b17dbb8` |
| 858877 | `0000858877-26-000150` | 4 | 2026-09-18 | `2026-09-18 18:59:23` | `2026-09-18T22:59:23Z` | `2026-12-15T10:35:45Z` | 5319 | `2c34f7c2d4fc0a450d61cc36d5a74585d5895daed275d318e31d150f7e53eddf` |
| 858877 | `0000858877-26-000151` | 4 | 2026-09-18 | `2026-09-18 19:00:59` | `2026-09-18T23:00:59Z` | `2026-12-15T10:35:45Z` | 5229 | `14f5ce4efa6f20772de3d9fcc036baa2be95188e77a7b0c10fa8b6a0b9acd37a` |
| 858877 | `0000858877-26-000152` | 4 | 2026-09-18 | `2026-09-18 19:01:10` | `2026-09-18T23:01:10Z` | `2026-12-15T10:35:46Z` | 5928 | `3f3b7a9991b498bddd56f1bbd33470016da71770f71caaecbe8ee4193a81ae77` |
| 860413 | `0001493152-26-042536` | 4 | 2026-09-14 | `2026-09-14 13:31:56` | `2026-09-14T17:31:56Z` | `2026-12-15T06:11:40Z` | 15381 | `bd2e3b80dff1b295ffb601959adf5cccd762093e2c30a89d75fcdeae75680f6b` |
| 860413 | `0001493152-26-042633` | 4 | 2026-09-14 | `2026-09-14 19:21:32` | `2026-09-14T23:21:32Z` | `2026-12-15T06:11:40Z` | 15380 | `5ea095dc640f8915351d6b8692657701abae65c4411dfafcaaaf721592c9eaeb` |
| 860413 | `0002154828-26-000005` | 4 | 2026-09-16 | `2026-09-16 13:16:07` | `2026-09-16T17:16:07Z` | `2026-12-15T10:35:50Z` | 5114 | `d74ad0ff79fffe72adddc0fedf2cb3c191afc6ccfc3490d249b402f39f4addf0` |
| 860413 | `0001493152-26-042992` | 4 | 2026-09-16 | `2026-09-16 19:04:11` | `2026-09-16T23:04:11Z` | `2026-12-15T10:35:49Z` | 13184 | `49fbd823a418b6b1f7328b2e495dde23e9966021bcf31a1113027367c8e22de7` |
| 874866 | `0001256520-26-000004` | 4 | 2026-09-15 | `2026-09-15 15:31:08` | `2026-09-15T19:31:08Z` | `2026-12-15T06:18:19Z` | 6060 | `7d5c2d267652b11a09559a304d062cac29f324adf1bd751f6617cc0564a3c60c` |
| 879526 | `0000879526-26-000095` | 4 | 2026-09-15 | `2026-09-15 15:32:56` | `2026-09-15T19:32:56Z` | `2026-12-15T06:20:41Z` | 4537 | `2ca4431ef3c2c1b6276030f99277c2a61f44d9adda1df8adc5dd3c2a51c74375` |
| 882508 | `0001571322-26-000004` | 4 | 2026-09-14 | `2026-09-14 16:05:05` | `2026-09-14T20:05:05Z` | `2026-12-15T06:13:30Z` | 9259 | `ccbb196432a6f54dcc83fb56c183a76342a840faa019aa634c884667b0097c31` |
| 882508 | `0001242025-26-000002` | 4 | 2026-09-14 | `2026-09-14 16:05:07` | `2026-09-14T20:05:07Z` | `2026-12-15T06:11:01Z` | 9195 | `ef99e2e41a6898533001599e3bacd83344795250b752b9f51391eed77c9fe443` |
| 882508 | `0001518884-26-000003` | 4 | 2026-09-14 | `2026-09-14 16:05:09` | `2026-09-14T20:05:09Z` | `2026-12-15T06:13:04Z` | 9243 | `1131464443b4f81d00a8370c0fbdf54b4655eed8107e9e74061cf50a69f81caf` |
| 882508 | `0001261838-26-000004` | 4 | 2026-09-16 | `2026-09-16 16:19:43` | `2026-09-16T20:19:43Z` | `2026-12-15T10:35:51Z` | 4892 | `5341a501f160af815987e7952c505dcb53f43502ceb575c328b6dd1180850ecc` |
| 882508 | `0001242025-26-000003` | 4 | 2026-09-18 | `2026-09-18 16:05:07` | `2026-09-18T20:05:07Z` | `2026-12-15T10:35:51Z` | 5399 | `85fb382c8cc44463d43460d34633a797fa62f4fad971eaa39bfce03c2c3a12d6` |
| 882508 | `0001518884-26-000004` | 4 | 2026-09-18 | `2026-09-18 16:05:11` | `2026-09-18T20:05:11Z` | `2026-12-15T10:35:52Z` | 5447 | `12904fd48873679f2c0a465f2444988eebc4e8fa11f3a30d29022eb1c3870cfb` |
| 882508 | `0001571322-26-000005` | 4 | 2026-09-18 | `2026-09-18 16:05:15` | `2026-09-18T20:05:15Z` | `2026-12-15T10:35:52Z` | 5463 | `42c1fdea693534b3f062ec802593825b481485b5ecf3739506a7c180ae8e608a` |
| 886163 | `0002001011-26-000140` | 4 | 2026-09-14 | `2026-09-14 16:59:28` | `2026-09-14T20:59:28Z` | `2026-12-15T06:16:02Z` | 4579 | `ed7d1c838a0ccae7373864cf7cf89c4489db83d1bbccc80b7ef4c35f736a5152` |
| 894405 | `0001967606-26-000005` | 4 | 2026-09-15 | `2026-09-15 12:50:04` | `2026-09-15T16:50:04Z` | `2026-12-15T06:22:19Z` | 5417 | `826f17edfdc869c555dcb250c5a929d7403236e7f2fdf78bcf8ec39d7d1f35ff` |
| 899460 | `0001193125-26-391003` | 4 | 2026-09-14 | `2026-09-14 20:00:03` | `2026-09-15T00:00:03Z` | `2026-12-15T06:14:41Z` | 4966 | `b075fb5429c068cf4502942c111b9a041678f2f353732e462e16358c1c419fd8` |
| 903419 | `0001437749-26-030437` | 4 | 2026-09-15 | `2026-09-15 15:26:43` | `2026-09-15T19:26:43Z` | `2026-12-15T06:22:23Z` | 5481 | `725eb2f5bdb962fd9599d92eaf1fc420995d54b19381fbd5c1975a80dedb92cd` |
| 914208 | `0001197233-26-000004` | 4 | 2026-09-14 | `2026-09-14 13:37:27` | `2026-09-14T17:37:27Z` | `2026-12-15T06:10:39Z` | 4810 | `1d418077b0907796991f76ef953b8ab4f101794ae5b1670b59278b133393afc9` |
| 918965 | `0001193125-26-390648` | 4 | 2026-09-14 | `2026-09-14 16:30:04` | `2026-09-14T20:30:04Z` | `2026-12-15T06:11:01Z` | 19589 | `a6cc81e5b9c04c722119e0a081ddbdd47994016d3377f3d4619c392e708c717e` |
| 918965 | `0001193125-26-390649` | 4 | 2026-09-14 | `2026-09-14 16:30:06` | `2026-09-14T20:30:06Z` | `2026-12-15T06:12:14Z` | 4429 | `f2caa161be27cb7ca2316e1a50a15af94490d287b47a56f1a03701b1dfbab469` |
| 928876 | `0001976408-26-000839` | 4 | 2026-09-14 | `2026-09-14 09:11:48` | `2026-09-14T13:11:48Z` | `2026-12-15T06:16:00Z` | 5220 | `6e14d171736f5b0243c40eeb675490e758841d81a45275da80f374b0050db8ba` |
| 1001250 | `0001070938-26-000018` | 4 | 2026-09-15 | `2026-09-15 16:10:55` | `2026-09-15T20:10:55Z` | `2026-12-15T06:16:48Z` | 11954 | `ebe5d07ee2f03961caf72a051d13ab8d609db6aa8b9c73383ec5d426118c1f7f` |
| 1001250 | `0001145766-26-000008` | 4 | 2026-09-16 | `2026-09-16 16:46:28` | `2026-09-16T20:46:28Z` | `2026-12-15T10:33:56Z` | 5694 | `82f0901779f80e7dc01a61663fb384a826d3a9fc6539f22ae38c9a7fc04606bb` |
| 1001250 | `0001267621-26-000014` | 4 | 2026-09-16 | `2026-09-16 16:46:34` | `2026-09-16T20:46:34Z` | `2026-12-15T10:33:57Z` | 7848 | `9e26165406106ecd9144423f807e4bd85332d139126f05641368dcd393bbf962` |
| 1001250 | `0001737388-26-000007` | 4 | 2026-09-16 | `2026-09-16 16:46:39` | `2026-09-16T20:46:39Z` | `2026-12-15T10:33:59Z` | 5670 | `a4582e92e73acfd4a0467ae4dad0fb34c4e35733704d37fc6272963da2f3ee66` |
| 1001250 | `0001070938-26-000020` | 4 | 2026-09-16 | `2026-09-16 16:46:45` | `2026-09-16T20:46:45Z` | `2026-12-15T10:33:55Z` | 7826 | `bb5f8d679d3fc8f2de8f8a5d608269158bfefb89cec882bd771aef9392ac5e50` |
| 1001250 | `0001662661-26-000006` | 4 | 2026-09-16 | `2026-09-16 16:46:50` | `2026-09-16T20:46:50Z` | `2026-12-15T10:33:58Z` | 5689 | `4f0ea4aceecbf02ee89eee98f4fd7ba60b4b4e9e37b8309149a4473439e8e38d` |
| 1001250 | `0001034657-26-000012` | 4 | 2026-09-16 | `2026-09-16 16:46:56` | `2026-09-16T20:46:56Z` | `2026-12-15T10:33:55Z` | 7874 | `c747ad857635e64ad8b440e6b7271f2220727e9db62f35b0781009e6d4efcaf3` |
| 1001250 | `0001008091-26-000010` | 4 | 2026-09-16 | `2026-09-16 16:52:14` | `2026-09-16T20:52:14Z` | `2026-12-15T10:33:54Z` | 10965 | `367e843f4f5b596125851d74baab7f785dbd17c6a6b6ab5e9f00ae527d13fc5f` |
| 1001250 | `0001008088-26-000006` | 4 | 2026-09-16 | `2026-09-16 16:52:51` | `2026-09-16T20:52:51Z` | `2026-12-15T10:33:53Z` | 5693 | `a6e79eda7a964870b46525c0ce5f3f609efc6bc7b3b56452eb0611514b976bad` |
| 1001250 | `0001008082-26-000006` | 4 | 2026-09-16 | `2026-09-16 16:52:56` | `2026-09-16T20:52:56Z` | `2026-12-15T10:33:52Z` | 5821 | `9ea348e51d212c14e634a43569a15fb05245ff9bdc3df23435bc999899fbc222` |
| 1001250 | `0001189770-26-000010` | 4 | 2026-09-16 | `2026-09-16 16:53:02` | `2026-09-16T20:53:02Z` | `2026-12-15T10:33:56Z` | 8127 | `0ce815f51985b426cab05a61fee5e0ae3a07e42564507cd86e653f84123b9546` |
| 1001250 | `0001923467-26-000006` | 4 | 2026-09-16 | `2026-09-16 16:53:10` | `2026-09-16T20:53:10Z` | `2026-12-15T10:34:00Z` | 5677 | `f68f5c1df35d7cf6db2199ec4508e37e6e595f361444481cd0991933fa496930` |
| 1001250 | `0001846224-26-000006` | 4 | 2026-09-16 | `2026-09-16 16:53:15` | `2026-09-16T20:53:15Z` | `2026-12-15T10:33:59Z` | 5671 | `0bcda5b092dc04a863f27600ff41613c995cb4d055481e783b725cbbbd69002b` |
| 1001250 | `0001736979-26-000015` | 4 | 2026-09-16 | `2026-09-16 16:53:20` | `2026-09-16T20:53:20Z` | `2026-12-15T10:33:58Z` | 5668 | `a52c352de04f54079668b843143a9f15aacc97c3d0b3b31d09a3a979ba764221` |
| 1001316 | `0001437749-26-030343` | 4 | 2026-09-14 | `2026-09-14 17:00:42` | `2026-09-14T21:00:42Z` | `2026-12-15T06:09:35Z` | 5524 | `fefaaf2f5731a75033e48717abed197958c89ea7c11da12ebc88ca2b301f0c71` |
| 1002047 | `0001193125-26-390642` | 4 | 2026-09-14 | `2026-09-14 16:28:59` | `2026-09-14T20:28:59Z` | `2026-12-15T06:09:35Z` | 4795 | `ed17795024918fe891eca4d4575af0a9567dde72ab1c652566d75d61de11cd31` |
| 1002047 | `0001193125-26-390659` | 4 | 2026-09-14 | `2026-09-14 16:31:23` | `2026-09-14T20:31:23Z` | `2026-12-15T06:09:36Z` | 5065 | `803b7d1d7d0894d66cb420e7b7b8742a300c1c4245bddd18f3fcc53e1a9a6cb2` |
| 1002047 | `0001193125-26-393227` | 4 | 2026-09-16 | `2026-09-16 17:07:47` | `2026-09-16T21:07:47Z` | `2026-12-15T10:34:00Z` | 12275 | `be44da96438f869b1b7c1aceb773070cc3167d6b7129fd0d9849678920730abb` |
| 1002047 | `0001193125-26-393231` | 4 | 2026-09-16 | `2026-09-16 17:08:20` | `2026-09-16T21:08:20Z` | `2026-12-15T10:34:01Z` | 4710 | `05b7553dc567c1ef534dca984451a03e4b77bec5d3e09238e26bfd0130cefedb` |
| 1002910 | `0001656999-26-000008` | 4 | 2026-09-14 | `2026-09-14 16:18:20` | `2026-09-14T20:18:20Z` | `2026-12-15T06:09:37Z` | 4868 | `e1c8145f3f73be11ea42dfcde16786bb4eb612da5ece96e4715f7bd53f05753f` |
| 1023024 | `0001938861-26-000026` | 4 | 2026-09-14 | `2026-09-14 20:56:53` | `2026-09-15T00:56:53Z` | `2026-12-15T06:09:40Z` | 5143 | `a450f48765c3646e8fe06cc1dc643fc08fc09b8e9995fdb89c49b28c25aaaeb9` |
| 1023024 | `0001819879-26-000006` | 4 | 2026-09-14 | `2026-09-14 20:57:19` | `2026-09-15T00:57:19Z` | `2026-12-15T06:09:39Z` | 5142 | `7fe3f4320f3c718ab6adecf810945048652e76b3b99eb5c46690d5172af20511` |
| 1023024 | `0001822629-26-000016` | 4 | 2026-09-16 | `2026-09-16 16:20:52` | `2026-09-16T20:20:52Z` | `2026-12-15T10:34:01Z` | 5270 | `a19b6f6de365b41b1f2c4d0f56b1a55733c83c402eea6e362cb2b846d30ce61f` |
| 1023128 | `0001382319-26-000008` | 4 | 2026-09-14 | `2026-09-14 16:08:16` | `2026-09-14T20:08:16Z` | `2026-12-15T06:09:40Z` | 4557 | `7fe2cdf15603b682666252746eae5085b67428de60e7aea827826540ee08de46` |
| 1023731 | `0001023731-26-000151` | 4 | 2026-09-14 | `2026-09-14 18:01:17` | `2026-09-14T22:01:17Z` | `2026-12-15T06:09:41Z` | 5411 | `ae57d1d3bf6955f0c7a5f05707d9bb63cda92686cb2eb6178a84263b26a3b2e4` |
| 1023731 | `0001023731-26-000153` | 4 | 2026-09-14 | `2026-09-14 18:03:43` | `2026-09-14T22:03:43Z` | `2026-12-15T06:09:41Z` | 5467 | `035ffc04c92dc35bf3d69f3992238707dbfd86f0a4b2d3f0803b0bf84ff562d9` |
| 1023731 | `0001444731-26-000006` | 4 | 2026-09-16 | `2026-09-16 17:11:42` | `2026-09-16T21:11:42Z` | `2026-12-15T10:34:04Z` | 5408 | `e295dc158843793bf6953d21ed90f8fc7d9764b0a6be2f31b040de7f41214ccd` |
| 1023731 | `0001023731-26-000156` | 4 | 2026-09-16 | `2026-09-16 17:12:50` | `2026-09-16T21:12:50Z` | `2026-12-15T10:34:02Z` | 5164 | `05f0e0689e08cba80ad251d5aea3f81f188204da39b447ad630a9d00d994b63a` |
| 1023731 | `0001023731-26-000158` | 4 | 2026-09-16 | `2026-09-16 17:14:01` | `2026-09-16T21:14:01Z` | `2026-12-15T10:34:02Z` | 5151 | `183f0205bcfdc954b8a0d9c926acea6fed0935a3e1565abef5a4b48da1d9b0ed` |
| 1023731 | `0001023731-26-000160` | 4 | 2026-09-16 | `2026-09-16 17:14:52` | `2026-09-16T21:14:52Z` | `2026-12-15T10:34:03Z` | 5131 | `51fcadcb87e79c86b2ed98f8f08af319f61d915c6eebfeb6a54db7c3a2a52f61` |
| 1023731 | `0001023731-26-000162` | 4 | 2026-09-16 | `2026-09-16 17:16:09` | `2026-09-16T21:16:09Z` | `2026-12-15T10:34:04Z` | 5137 | `7cea8b24b6834d2b5fe663ba0fafdb6ac3681e8b0d60f1f6873549efb9ee778b` |
| 1032975 | `0001475223-26-000004` | 4 | 2026-09-14 | `2026-09-14 17:17:50` | `2026-09-14T21:17:50Z` | `2026-12-15T06:09:43Z` | 10999 | `b78dc378e7900e4fd9679333bdd3655c46d22fe9a216760326bb657d6bd2eb5a` |
| 1034957 | `0001034957-26-000067` | 4 | 2026-09-14 | `2026-09-14 10:05:41` | `2026-09-14T14:05:41Z` | `2026-12-15T06:09:44Z` | 7352 | `aebaca1af14c89057a18463778260cb9725b8086c2d13053346226e037349748` |
| 1038773 | `0001652739-26-000012` | 4 | 2026-09-14 | `2026-09-14 17:00:06` | `2026-09-14T21:00:06Z` | `2026-12-15T06:09:44Z` | 4900 | `c379bbe45a6f2d4d555ab928bb128000a0a381a177acd74196d5b69810683012` |
| 1042046 | `0001193125-26-390735` | 4 | 2026-09-14 | `2026-09-14 17:00:15` | `2026-09-14T21:00:15Z` | `2026-12-15T06:09:45Z` | 4636 | `fb30e13471a42cbd98a3c5a29526e12731f56008659fa755f1c8e4848c6837c5` |
| 1042046 | `0001193125-26-395612` | 4 | 2026-09-18 | `2026-09-18 16:30:10` | `2026-09-18T20:30:10Z` | `2026-12-15T10:34:05Z` | 8420 | `37e1ac078238d722a99613be7830b908ce4ec9bf1208051008a00eb9f3c925c8` |
| 1046025 | `0001628280-26-062015` | 4 | 2026-09-15 | `2026-09-15 14:21:24` | `2026-09-15T18:21:24Z` | `2026-12-15T06:17:07Z` | 4575 | `5c00aed7d12806f55bed55195c7581e39f8eafad5ec0ae41c58c2e9f37b156ee` |
| 1047335 | `0001437749-26-030323` | 4 | 2026-09-14 | `2026-09-14 16:20:20` | `2026-09-14T20:20:20Z` | `2026-12-15T06:09:48Z` | 9209 | `7cf04c6e0ae97ae7d8d16915afbc3bbfc29e598888a9e5fd8a1a4a7eacddf749` |
| 1047335 | `0001437749-26-030334` | 4 | 2026-09-14 | `2026-09-14 16:36:23` | `2026-09-14T20:36:23Z` | `2026-12-15T06:09:48Z` | 15544 | `312ed8a4ff67d0e35408c3df5835ab9e0f8876f225a97143edf990c1ec3a10d9` |
| 1069183 | `0001628280-26-061912` | 4 | 2026-09-14 | `2026-09-14 17:29:52` | `2026-09-14T21:29:52Z` | `2026-12-15T06:09:55Z` | 4879 | `258f5888505c7634c5521ea66cb96a16dc8d054e5578e97e06bcdf62ef605a4d` |
| 1070680 | `0001193125-26-390619` | 4 | 2026-09-14 | `2026-09-14 16:20:53` | `2026-09-14T20:20:53Z` | `2026-12-15T06:09:56Z` | 4792 | `b0ef0e94eed0e443298398e029080fb2675dacfcf4ee7d35e9b9d1a3aeb05987` |
| 1076930 | `0001076930-26-000086` | 4 | 2026-09-15 | `2026-09-15 16:06:46` | `2026-09-15T20:06:46Z` | `2026-12-15T06:17:21Z` | 4941 | `695a30e6eff66dcf50ba568641e4f10a368fa7bcd5b0b612fc77a5e07511399b` |
| 1078075 | `0001078075-26-000143` | 4 | 2026-09-14 | `2026-09-14 16:26:10` | `2026-09-14T20:26:10Z` | `2026-12-15T06:09:59Z` | 4580 | `d0526a854b29a6f9bec492cc77b2745929dfa695c8c0b099b9221fbed31c6f4f` |
| 1082324 | `0001404771-26-000004` | 4 | 2026-09-14 | `2026-09-14 20:26:21` | `2026-09-15T00:26:21Z` | `2026-12-15T06:09:59Z` | 11514 | `f6570fad4c28587ab88bde1f8ef38f64d5824dea86acc04f035d4be3bea5a2eb` |
| 1082554 | `0001106578-26-000140` | 4 | 2026-09-14 | `2026-09-14 16:43:39` | `2026-09-14T20:43:39Z` | `2026-12-15T06:10:00Z` | 38065 | `db849246cc227736f04af878fd2e48125898df4de724f01c954ae2ad0a823c9f` |
| 1082554 | `0001756697-26-000004` | 4 | 2026-09-15 | `2026-09-15 16:33:32` | `2026-09-15T20:33:32Z` | `2026-12-15T06:17:22Z` | 10491 | `e5708f3d1cafc991c66ba936f5e606c3c1a7da01ca58d724df31b95594baf57d` |
| 1082554 | `0001106578-26-000141` | 4 | 2026-09-15 | `2026-09-15 16:34:02` | `2026-09-15T20:34:02Z` | `2026-12-15T06:17:22Z` | 23025 | `2df39e4ef2c52681997c9ee9f7238deec18eeb8f8defffd300f2021071590f7a` |
| 1082554 | `0001106578-26-000142` | 4 | 2026-09-16 | `2026-09-16 16:35:48` | `2026-09-16T20:35:48Z` | `2026-12-15T10:34:05Z` | 25172 | `ffe649d62ea4694089297d364fc800762e5025933cce3ab52cc32a19cb7eb95d` |
| 1082554 | `0001106578-26-000143` | 4 | 2026-09-17 | `2026-09-17 16:43:04` | `2026-09-17T20:43:04Z` | `2026-12-15T10:34:06Z` | 29471 | `e559118e2a48e15119242b5bb85f62f9c86c2df3018a030b1625a098c045c5e1` |
| 1082554 | `0001231589-26-000020` | 4 | 2026-09-18 | `2026-09-18 16:40:41` | `2026-09-18T20:40:41Z` | `2026-12-15T10:34:07Z` | 21134 | `6dd028e82f4ffa89b77ed3181c89c66c6e4e75420d0389ecc5c5bae49b24fa28` |
| 1082554 | `0001106578-26-000144` | 4 | 2026-09-18 | `2026-09-18 16:41:18` | `2026-09-18T20:41:18Z` | `2026-12-15T10:34:06Z` | 31622 | `642cdd21821ec3baef02b1f59c1bb4833b75c578e88d20fe31d152a523eb8715` |
| 1090012 | `0001090012-26-000123` | 4 | 2026-09-14 | `2026-09-14 19:32:40` | `2026-09-14T23:32:40Z` | `2026-12-15T06:10:02Z` | 5184 | `15b61aced602b8287e3eacb52e9d17325ff4c9e65871735ca741769bf279e91c` |
| 1090012 | `0001090012-26-000124` | 4 | 2026-09-14 | `2026-09-14 19:33:48` | `2026-09-14T23:33:48Z` | `2026-12-15T06:10:02Z` | 8243 | `44142eaf550860c2859f259ed0ac6b58a14291353762e5b1ba9000f9ec364b1d` |
| 1093557 | `0001093557-26-000173` | 4 | 2026-09-14 | `2026-09-14 16:02:47` | `2026-09-14T20:02:47Z` | `2026-12-15T06:10:03Z` | 5438 | `adeea52ca5151664b7a0897f13a4d7bdc896d7259aea2465fd199e93aa9fba24` |
| 1093557 | `0001093557-26-000178` | 4 | 2026-09-16 | `2026-09-16 16:25:34` | `2026-09-16T20:25:34Z` | `2026-12-15T10:34:08Z` | 5574 | `e8b9edacb543628cfec9e65d1d6e1d492e3996fcf41ea15b29fb13bbf20f9544` |
| 1093557 | `0001093557-26-000179` | 4 | 2026-09-16 | `2026-09-16 16:26:04` | `2026-09-16T20:26:04Z` | `2026-12-15T10:34:08Z` | 7585 | `fa73b4562fe1631f7a7bc43c0092ecef9a7b6304776c603dc842e372b67ebf2d` |
| 1094972 | `0001292814-26-004542` | 4 | 2026-09-14 | `2026-09-14 14:29:34` | `2026-09-14T18:29:34Z` | `2026-12-15T06:10:04Z` | 5226 | `d6252c31b19ebe9859b9894c29df0e37a6b2cef4cad3f89b10c098d561a8ce65` |
| 1094972 | `0001292814-26-004544` | 4 | 2026-09-14 | `2026-09-14 14:31:29` | `2026-09-14T18:31:29Z` | `2026-12-15T06:10:05Z` | 5230 | `9cd3e22bad7268a23cae10575e5931287a93fceff128695c287ddee7ce693d3c` |
| 1094972 | `0001292814-26-004603` | 4/A | 2026-09-18 | `2026-09-18 20:29:11` | `2026-09-19T00:29:11Z` | `2026-12-15T10:34:09Z` | 8105 | `ccfa0aebf6305f9a01c5974cb3f06c8e459665b5fd2e40102a8bcfcbce62789d` |
| 1094972 | `0001292814-26-004605` | 4 | 2026-09-18 | `2026-09-18 20:32:39` | `2026-09-19T00:32:39Z` | `2026-12-15T10:34:09Z` | 7588 | `b52a8f56bc2573d7da859bb38ebd211184c12d22c7f5d1eaa0b970635e7a941f` |
| 1120193 | `0001193125-26-390544` | 4 | 2026-09-14 | `2026-09-14 16:05:07` | `2026-09-14T20:05:07Z` | `2026-12-15T06:10:11Z` | 5179 | `b9e0b4cbfedb29d6ce32cba0f63cbe5aea22b6b3884964dc530026c81fe6f443` |
| 1156375 | `0001156375-26-000054` | 4 | 2026-09-14 | `2026-09-14 20:04:53` | `2026-09-15T00:04:53Z` | `2026-12-15T06:10:20Z` | 5462 | `9e0fb3fc2de17a17bc892c8c99003e6c267bd3603328a4ed9ae4fbb7e71f2423` |
| 1156375 | `0001619400-26-000003` | 4 | 2026-09-17 | `2026-09-17 16:19:12` | `2026-09-17T20:19:12Z` | `2026-12-15T10:34:12Z` | 649275 | `b06d757bd5ca771465be1483e6090b6cb328c6933d9db64a7d145401179d13fc` |
| 1156375 | `0001811883-26-000003` | 4 | 2026-09-17 | `2026-09-17 16:20:14` | `2026-09-17T20:20:14Z` | `2026-12-15T10:34:15Z` | 648108 | `79d55b78c0abe74639750521d968d29daf088359998a1f72193441a6c5998ade` |
| 1156375 | `0001212809-26-000008` | 4 | 2026-09-17 | `2026-09-17 16:21:12` | `2026-09-17T20:21:12Z` | `2026-12-15T10:34:10Z` | 4936 | `c277fb25d9ea0615ed7209ef4ee37f565147fce4733ac3e35d3243bcb7bdb815` |
| 1156375 | `0001915955-26-000003` | 4 | 2026-09-17 | `2026-09-17 16:22:01` | `2026-09-17T20:22:01Z` | `2026-12-15T10:34:16Z` | 649867 | `8723448217ddf2cb768c0b9d7cef267500df7683e1a45a8bc8a1d1ae8895034b` |
| 1156375 | `0002153052-26-000002` | 4 | 2026-09-17 | `2026-09-17 16:23:52` | `2026-09-17T20:23:52Z` | `2026-12-15T10:34:18Z` | 651430 | `7846290b5ce352c7cab8c20a93d61eb3212695b6de12d18d316c6b2538af271e` |
| 1156375 | `0001917308-26-000003` | 4 | 2026-09-17 | `2026-09-17 16:24:49` | `2026-09-17T20:24:49Z` | `2026-12-15T10:34:17Z` | 650465 | `fb0778a9b574c70360cd2a3d6a2a102a34aef75f88a7a8c9026d46f3b6b7da25` |
| 1156375 | `0001475318-26-000003` | 4 | 2026-09-17 | `2026-09-17 16:25:59` | `2026-09-17T20:25:59Z` | `2026-12-15T10:34:11Z` | 653757 | `63aaae7a62e855a5def581dd1fd91ce508ce3ca3f350d6ca865ae26bdb254ffb` |
| 1156375 | `0001914409-26-000003` | 4 | 2026-09-17 | `2026-09-17 16:26:53` | `2026-09-17T20:26:53Z` | `2026-12-15T10:34:15Z` | 649802 | `74556ee3337df3515b6b32bfe1221c176e26092029f9177af749dead024cf21d` |
| 1156375 | `0001638430-26-000004` | 4 | 2026-09-17 | `2026-09-17 16:27:47` | `2026-09-17T20:27:47Z` | `2026-12-15T10:34:13Z` | 648725 | `d14ae3df0a0d425aa7885123298a127489abb613dead990014f389f456d5c27c` |
| 1156375 | `0001429863-26-000003` | 4 | 2026-09-17 | `2026-09-17 16:28:38` | `2026-09-17T20:28:38Z` | `2026-12-15T10:34:11Z` | 648518 | `0c7cc33331210ffdd771cb4006127da7c6f73921c8af3c9984ae6c25fc67da33` |
| 1156375 | `0001692514-26-000003` | 4 | 2026-09-17 | `2026-09-17 16:29:26` | `2026-09-17T20:29:26Z` | `2026-12-15T10:34:14Z` | 648960 | `4f4202f6bac9286a38bcfadca7bf09bfa56df1945b0d703c9b86cae8ae777ae1` |
| 1157647 | `0001123292-26-001288` | 4 | 2026-09-14 | `2026-09-14 16:11:57` | `2026-09-14T20:11:57Z` | `2026-12-15T06:10:21Z` | 7349 | `0ba0f9a82230ee690b80b9a124bd3208c7e31e82e8a391e24f93d615357ac93e` |
| 1169561 | `0001669918-26-000005` | 4 | 2026-09-15 | `2026-09-15 16:03:03` | `2026-09-15T20:03:03Z` | `2026-12-15T06:17:47Z` | 4489 | `796f7d6c1b803bdfb31440267093d538cbb24ed8b74344cab5f94d810b7448ac` |
| 1177609 | `0001177609-26-000041` | 4 | 2026-09-14 | `2026-09-14 17:15:15` | `2026-09-14T21:15:15Z` | `2026-12-15T06:10:26Z` | 4649 | `ce0a543535d941deacd23a0973dcf49c8cdff8b75e36c7e1d398e1d8536af65f` |
| 1177609 | `0001177609-26-000042` | 4 | 2026-09-14 | `2026-09-14 17:16:12` | `2026-09-14T21:16:12Z` | `2026-12-15T06:10:26Z` | 1001169 | `cebd6e3a5330cff7a3e453ef7f164b91a819f2164dea361bcdd30f45bcc79c23` |
| 1177609 | `0001177609-26-000044` | 4 | 2026-09-16 | `2026-09-16 16:37:28` | `2026-09-16T20:37:28Z` | `2026-12-15T10:34:19Z` | 4750 | `458f1e7391c4ac28322ae01d2198f32344a3069f61c3c281b34ac4549edfe48b` |
| 1232524 | `0001783908-26-000022` | 4 | 2026-09-14 | `2026-09-14 18:38:04` | `2026-09-14T22:38:04Z` | `2026-12-15T06:10:58Z` | 5324 | `278e1d96efba632094f0a35088be9d47ac3eccf379b83b1097a380eec7e6ac26` |
| 1259429 | `0001213900-26-099533` | 4 | 2026-09-14 | `2026-09-14 10:51:04` | `2026-09-14T14:51:04Z` | `2026-12-15T06:09:53Z` | 5642 | `56cc0c0b68a82ed81df368c8c2ce17501c7e23ee3b00677d6a5257642a34a4d7` |
| 1281761 | `0002123295-26-000008` | 4 | 2026-09-14 | `2026-09-14 16:03:05` | `2026-09-14T20:03:05Z` | `2026-12-15T06:11:08Z` | 5616 | `8d73ae1ec18b2298033e2e101725a3469857d9ee11185cce029e92ce254fb327` |
| 1283699 | `0001283699-26-000114` | 4 | 2026-09-14 | `2026-09-14 19:17:55` | `2026-09-14T23:17:55Z` | `2026-12-15T06:11:11Z` | 6413 | `f766afe8543541ebad6526fd2ef4ac86b094cb90f0b3de9547f288a8477b295a` |
| 1283699 | `0001283699-26-000116` | 4 | 2026-09-14 | `2026-09-14 19:18:29` | `2026-09-14T23:18:29Z` | `2026-12-15T06:11:12Z` | 4884 | `bb8bc313c8a155e177dce8b086e548678de58ef98e54f4871c2a60c821962bc7` |
| 1323885 | `0001653877-26-000006` | 4 | 2026-09-14 | `2026-09-14 17:44:50` | `2026-09-14T21:44:50Z` | `2026-12-15T06:11:27Z` | 4970 | `e66cfcd2f4d782acc15b94a653d5806ad5fbba56e2f5dc25b8cca5684d7273ef` |
| 1327688 | `0001193125-26-390713` | 4 | 2026-09-14 | `2026-09-14 16:56:59` | `2026-09-14T20:56:59Z` | `2026-12-15T06:11:29Z` | 6124 | `1f57f901c18aec53dafe1bc0e9f14af53dcabce17c477f6bf51f5b5916220ba0` |
| 1327688 | `0001193125-26-390717` | 4 | 2026-09-14 | `2026-09-14 16:57:44` | `2026-09-14T20:57:44Z` | `2026-12-15T06:10:59Z` | 8564 | `8720c17c80e08f707f4d76ed821a228cd8ec3f73afe9dfd94b57d9496b2728c3` |
| 1327688 | `0001193125-26-390721` | 4 | 2026-09-14 | `2026-09-14 16:59:03` | `2026-09-14T20:59:03Z` | `2026-12-15T06:11:30Z` | 4727 | `836adf039a9cdae15a66467ebab46f04ed22d9ca813b1772971aac89d16b37b7` |
| 1327688 | `0001193125-26-390726` | 4 | 2026-09-14 | `2026-09-14 16:59:56` | `2026-09-14T20:59:56Z` | `2026-12-15T06:11:31Z` | 6333 | `c1aec783cf090a174615a529f7b169a0711352f3e655e1a09834cf390fcf9f9c` |
| 1327688 | `0001193125-26-393039` | 4 | 2026-09-16 | `2026-09-16 16:01:51` | `2026-09-16T20:01:51Z` | `2026-12-15T10:34:19Z` | 6969 | `82693b34cc980fa3e320dc5b93f854630a13c29f679ab20b6cba256f605e8f03` |
| 1327688 | `0001193125-26-394306` | 4 | 2026-09-17 | `2026-09-17 16:04:29` | `2026-09-17T20:04:29Z` | `2026-12-15T10:34:20Z` | 4727 | `ee6acbdd42e4639b98a48824e0fa8fe9b7e445edfb7b2ba087e66357488dc05f` |
| 1327688 | `0001193125-26-394308` | 4 | 2026-09-17 | `2026-09-17 16:04:50` | `2026-09-17T20:04:50Z` | `2026-12-15T10:34:20Z` | 4753 | `d24618e61c1ea71ea00443443c5228ebbf9caa4a8d8bb55a078c1faec1ce0f36` |
| 1327688 | `0001193125-26-394332` | 4 | 2026-09-17 | `2026-09-17 16:05:28` | `2026-09-17T20:05:28Z` | `2026-12-15T10:34:21Z` | 4777 | `918e340f35aca33b0b6255ef3126e80da009a9f88a846d98022965054872ae59` |
| 1327811 | `0000938071-26-000053` | 4 | 2026-09-14 | `2026-09-14 16:42:05` | `2026-09-14T20:42:05Z` | `2026-12-15T06:11:32Z` | 18579 | `e773b3422db415f4bba532b2c808b0473ddff5170ffc531eceb010a4d1080012` |
| 1327811 | `0000938071-26-000055` | 4 | 2026-09-17 | `2026-09-17 16:24:46` | `2026-09-17T20:24:46Z` | `2026-12-15T10:34:22Z` | 18577 | `cb90496afe396490ce5a81ed38b4c824606ef9fad47e816608305fc03ce4dddf` |
| 1332551 | `0001213900-26-099694` | 4 | 2026-09-14 | `2026-09-14 16:00:02` | `2026-09-14T20:00:02Z` | `2026-12-15T06:10:40Z` | 5652 | `fb75d905e5d5c8bda8dbe175c926699635972f5ff6d59023217fa7b94e85c1c2` |
| 1350102 | `0001553350-26-000121` | 4 | 2026-09-15 | `2026-09-15 16:05:14` | `2026-09-15T20:05:14Z` | `2026-12-15T06:18:39Z` | 5327 | `0941ece2bb9298e665cdd5f9f62b97b06ced20c11c23c41318bae82ddd661b8d` |
| 1355790 | `0001683168-26-007164` | 4 | 2026-09-15 | `2026-09-15 16:12:10` | `2026-09-15T20:12:10Z` | `2026-12-15T06:17:51Z` | 4834 | `506d3ccc24ec6d285a54bdc7b5a3327617e623645f0a35fdade364ec01c09f37` |
| 1355790 | `0001683168-26-007223` | 4 | 2026-09-17 | `2026-09-17 20:46:25` | `2026-09-18T00:46:25Z` | `2026-12-15T10:34:23Z` | 5519 | `6a3cc50df5b0a7390e929aaf6360b48c3b34f7ff5d10857428988cf4c53d96c5` |
| 1360442 | `0001096906-26-001365` | 4 | 2026-09-14 | `2026-09-14 17:22:04` | `2026-09-14T21:22:04Z` | `2026-12-15T06:11:39Z` | 8254 | `356798527fcf044188dfe005b7a650c4b915c81b89bac8661d0fce63e69d319a` |
| 1369290 | `0001193125-26-390646` | 4 | 2026-09-14 | `2026-09-14 16:30:03` | `2026-09-14T20:30:03Z` | `2026-12-15T06:11:41Z` | 4964 | `1977ee4f5336ae7bcc259de2b658aede61591e4bf510606249e947be4762191e` |
| 1381668 | `0001921069-26-000003` | 4 | 2026-09-15 | `2026-09-15 10:40:58` | `2026-09-15T14:40:58Z` | `2026-12-15T06:18:48Z` | 12217 | `e625ce0abe7d83013ffa94ce8904f04e06328dc9d37c5ca6ab81dd6a7e8e942d` |
| 1397911 | `0001628280-26-061847` | 4 | 2026-09-14 | `2026-09-14 16:19:58` | `2026-09-14T20:19:58Z` | `2026-12-15T06:11:51Z` | 5935 | `b4ddf06929f6623b1618802996db4ebe273cc3f595120675ec3dd064960fd23b` |
| 1403568 | `0000897069-26-001776` | 4 | 2026-09-14 | `2026-09-14 16:36:46` | `2026-09-14T20:36:46Z` | `2026-12-15T06:12:03Z` | 5041 | `d90a06ad7ef62c8bc84284b08adf24e7d3d992bfe127963b1bdb2f9fb16166b2` |
| 1412502 | `0002038741-26-000007` | 4 | 2026-09-15 | `2026-09-15 13:41:12` | `2026-09-15T17:41:12Z` | `2026-12-15T06:19:00Z` | 12712 | `eddf794695d9fa19d1fd0c627cf4ec6faf98686e667252d49e040c4fa426915f` |
| 1419951 | `0001731122-26-001242` | 4 | 2026-09-14 | `2026-09-14 21:25:32` | `2026-09-15T01:25:32Z` | `2026-12-15T06:12:05Z` | 5525 | `afe2d097d39233440b538562eb9f44953721b9c66608206d991bca4188964df4` |
| 1432133 | `0001628280-26-061728` | 4 | 2026-09-14 | `2026-09-14 10:42:23` | `2026-09-14T14:42:23Z` | `2026-12-15T06:12:09Z` | 7275 | `b717c7109131ea0ce65af2fd9002ba605792d9f329e1f97f477107e5c33ce4ed` |
| 1432133 | `0001628280-26-062133` | 4 | 2026-09-16 | `2026-09-16 08:57:58` | `2026-09-16T12:57:58Z` | `2026-12-15T10:34:23Z` | 7455 | `86f43939b2d6329c8afe977f6252418d619e5eaf9d7168cf5607a7b11acf0612` |
| 1432133 | `0001628280-26-062642` | 4 | 2026-09-18 | `2026-09-18 10:09:09` | `2026-09-18T14:09:09Z` | `2026-12-15T10:34:24Z` | 7274 | `63838fa34a9e8ec5b9070758e969a1587c18bc40ac56c7c735aa03545cfc53c7` |
| 1437107 | `0001287510-26-000009` | 4 | 2026-09-14 | `2026-09-14 16:27:44` | `2026-09-14T20:27:44Z` | `2026-12-15T06:11:14Z` | 4724 | `449cfb91a65f58523ac2faef67c6ddfc1d960a76c97e11211af2bfe059c1d726` |
| 1437107 | `0001646563-26-000007` | 4 | 2026-09-16 | `2026-09-16 06:20:23` | `2026-09-16T10:20:23Z` | `2026-12-15T10:34:24Z` | 4918 | `025b974a3c7e8f23c7fa3d8deec6f711b4f86e3228b171f39490b30452626814` |
| 1447362 | `0001628280-26-062047` | 4 | 2026-09-15 | `2026-09-15 16:08:58` | `2026-09-15T20:08:58Z` | `2026-12-15T06:18:15Z` | 24913 | `3e9a68b6367da82004f06bafbbb630ffba1d38fe6328f7faa3298ec29fbf04fc` |
| 1447362 | `0001628280-26-062255` | 4 | 2026-09-16 | `2026-09-16 16:20:30` | `2026-09-16T20:20:30Z` | `2026-12-15T10:34:25Z` | 7333 | `ed114b84b147fedda59d7b795ee26fcb72e553fa93fd0cb90d2f017ae3340852` |
| 1448893 | `0001768476-26-000008` | 4 | 2026-09-14 | `2026-09-14 17:14:30` | `2026-09-14T21:14:30Z` | `2026-12-15T06:12:20Z` | 5852 | `9c2e3c4c044dc68eaa66a8052dcd01bbd17fa21b8381fbea8710154d94723ebc` |
| 1448893 | `0001590262-26-000010` | 4 | 2026-09-14 | `2026-09-14 17:14:36` | `2026-09-14T21:14:36Z` | `2026-12-15T06:12:19Z` | 5835 | `602558b9173728a95bf3ad9565c9cf9c40790893ffb0fc9c4de217046c6a6d0b` |
| 1448893 | `0001221213-26-000006` | 4 | 2026-09-14 | `2026-09-14 17:14:43` | `2026-09-14T21:14:43Z` | `2026-12-15T06:10:48Z` | 5769 | `76cc9f82a2a7e63f667ae7c518f48d90f90706d40fa298649d7b93a01b2fd419` |
| 1448893 | `0001193202-26-000011` | 4 | 2026-09-14 | `2026-09-14 17:14:48` | `2026-09-14T21:14:48Z` | `2026-12-15T06:10:35Z` | 5808 | `dade46dcd90a27f435806a926f785870c928e599deef22a723aa6f2bf4f9fdbf` |
| 1448893 | `0001196466-26-000005` | 4 | 2026-09-14 | `2026-09-14 17:14:54` | `2026-09-14T21:14:54Z` | `2026-12-15T06:10:37Z` | 5787 | `6dff2d1f390351fab486f69d97ded9194e060ed4086910ccb259f53763d9331a` |
| 1448893 | `0001492890-26-000005` | 4 | 2026-09-14 | `2026-09-14 17:15:23` | `2026-09-14T21:15:23Z` | `2026-12-15T06:12:18Z` | 5736 | `1ae9b5f9b5664975a3f5592089c8bac27bd5014fc9eeb5cc617129671aebfebf` |
| 1448893 | `0001444618-26-000010` | 4 | 2026-09-14 | `2026-09-14 17:15:28` | `2026-09-14T21:15:28Z` | `2026-12-15T06:12:16Z` | 5756 | `6a4be22cb25ba091d8650e9df8bfa264d412a49a9e87c51497ff5e8a46b2c4c2` |
| 1448893 | `0001590264-26-000011` | 4 | 2026-09-14 | `2026-09-14 17:15:34` | `2026-09-14T21:15:34Z` | `2026-12-15T06:12:19Z` | 5852 | `5b16cd7854c18cc8ae4780231a955c424c0a225bcb18f92d26376aa8cbc20414` |
| 1448893 | `0002078561-26-000005` | 4 | 2026-09-14 | `2026-09-14 17:15:39` | `2026-09-14T21:15:39Z` | `2026-12-15T06:12:21Z` | 5820 | `d25612999ef97671368a7e024f0efa17f2047ee7537ac7ea268034cfe4d8971c` |
| 1448893 | `0001682427-26-000005` | 4 | 2026-09-14 | `2026-09-14 17:15:45` | `2026-09-14T21:15:45Z` | `2026-12-15T06:12:20Z` | 5716 | `fc158f934e74e03ed4164cefd3a8e6872d21676918cf5c962f20bc154479cc30` |
| 1448893 | `0001188563-26-000005` | 4 | 2026-09-14 | `2026-09-14 17:16:14` | `2026-09-14T21:16:14Z` | `2026-12-15T06:10:32Z` | 12509 | `b827238daddff03215ae6933fb370d551b7d5febc9723092c96aa1ef14e71e16` |
| 1448893 | `0001188567-26-000015` | 4 | 2026-09-14 | `2026-09-14 17:16:21` | `2026-09-14T21:16:21Z` | `2026-12-15T06:10:32Z` | 5836 | `2ce10d6a0a069b7fc21a5f000fe1cf4a8a3df000033a745b4c54833e15d66fce` |
| 1448893 | `0001448893-26-000025` | 4 | 2026-09-14 | `2026-09-14 17:16:45` | `2026-09-14T21:16:45Z` | `2026-12-15T06:12:17Z` | 7745 | `fb49def0a4e932dd284d7404af29c2f59a3ebca6b1580c20167a83e1d8ecb059` |
| 1448893 | `0001448893-26-000026` | 4 | 2026-09-14 | `2026-09-14 17:16:51` | `2026-09-14T21:16:51Z` | `2026-12-15T06:12:18Z` | 5756 | `480eb2290ab13ea3e2578d0817c81d24cfd6788881ee3323e6bee9b808c11386` |
| 1448893 | `0001193202-26-000012` | 4 | 2026-09-17 | `2026-09-17 16:48:55` | `2026-09-17T20:48:55Z` | `2026-12-15T10:34:26Z` | 5365 | `6e45a46f7c386d6ac46ff9e577c9307b670da93e45ea08a7f151c961002847a6` |
| 1451809 | `0001514114-26-000015` | 4 | 2026-09-14 | `2026-09-14 16:22:42` | `2026-09-14T20:22:42Z` | `2026-12-15T06:12:22Z` | 5241 | `135129e2c672ce46152a9b6bcc66b57e3f70f965fe081fe607dc0336d6d0a8c9` |
| 1460329 | `0001437749-26-030332` | 4 | 2026-09-14 | `2026-09-14 16:30:45` | `2026-09-14T20:30:45Z` | `2026-12-15T06:12:26Z` | 5057 | `f014781572e8bc8ff82f7f3d0b25703e61673708fc7b9e479effd058eda86029` |
| 1460329 | `0001193125-26-393467` | 4 | 2026-09-16 | `2026-09-16 21:06:24` | `2026-09-17T01:06:24Z` | `2026-12-15T10:34:26Z` | 20675 | `7a1359c64c173fe551653679ce77b939f990364e1c5ae5dd709afd0423e514fd` |
| 1460329 | `0001193125-26-393468` | 4 | 2026-09-16 | `2026-09-16 21:06:54` | `2026-09-17T01:06:54Z` | `2026-12-15T10:34:27Z` | 27652 | `679f6bc6a41dd30419c85a6efcc23dcb309875f687bc38ceaa8ef36dec3bb1bc` |
| 1464521 | `0001464521-26-000145` | 4 | 2026-09-14 | `2026-09-14 18:41:58` | `2026-09-14T22:41:58Z` | `2026-12-15T06:12:28Z` | 6765 | `5d3f97351e30ccd792cc4d70c11f79ec0804ed535769bf35eda8d9402d7ee713` |
| 1464521 | `0001464521-26-000147` | 4 | 2026-09-15 | `2026-09-15 19:44:53` | `2026-09-15T23:44:53Z` | `2026-12-15T06:19:19Z` | 9092 | `dd2962fbc33c144edba50f422128ba05ef1465845c57f0a145f3e99d5f80f6ec` |
| 1464521 | `0001464521-26-000149` | 4 | 2026-09-18 | `2026-09-18 20:46:46` | `2026-09-19T00:46:46Z` | `2026-12-15T10:34:27Z` | 7169 | `221866b90887674eb2ffde0db6ef2289cac33c210c9a7c057b9b8084e5ac9c63` |
| 1467623 | `0001807571-26-000011` | 4 | 2026-09-14 | `2026-09-14 17:24:10` | `2026-09-14T21:24:10Z` | `2026-12-15T06:12:31Z` | 359191 | `bcf5053aee9ca95282244b6a538b20f1d0355c17ea4342a67b20d13974e43ef0` |
| 1467623 | `0001734563-26-000019` | 4 | 2026-09-14 | `2026-09-14 17:25:44` | `2026-09-14T21:25:44Z` | `2026-12-15T06:12:30Z` | 250794 | `27e9379920d8e74b4c59610b24b8a6e87ba2162c04f3ea6628e4881ce533e01d` |
| 1467623 | `0002060166-26-000017` | 4 | 2026-09-15 | `2026-09-15 18:13:07` | `2026-09-15T22:13:07Z` | `2026-12-15T06:19:19Z` | 356334 | `c24bfe9050518f179495b0acacde46331096fe69973f28440cdbdaff7f771faa` |
| 1467623 | `0002075704-26-000034` | 4 | 2026-09-17 | `2026-09-17 17:04:40` | `2026-09-17T21:04:40Z` | `2026-12-15T10:34:28Z` | 358320 | `3e2acc3e2042e7551827c6e3a1c6cff23a7b0b3aa1a38d37ab28a8e6efc45404` |
| 1468642 | `0002117905-26-000034` | 4 | 2026-09-14 | `2026-09-14 16:30:41` | `2026-09-14T20:30:41Z` | `2026-12-15T06:12:32Z` | 6743 | `698d6c66e751f645557d365a471860d32f0cc30cdd493eca3aa55db19426c530` |
| 1468642 | `0002117905-26-000035` | 4 | 2026-09-14 | `2026-09-14 17:03:31` | `2026-09-14T21:03:31Z` | `2026-12-15T06:12:32Z` | 21045 | `de26e64e72a098aa6dca25c6ea0bb9c69f1eccf0eafd14cf41b663636d281745` |
| 1468642 | `0002117905-26-000036` | 4 | 2026-09-15 | `2026-09-15 17:57:52` | `2026-09-15T21:57:52Z` | `2026-12-15T06:19:20Z` | 6739 | `3ef122c78d09263805837a6e8d19b14391e8cc42ff7db94f93c30b3723985905` |
| 1468642 | `0002117905-26-000037` | 4 | 2026-09-16 | `2026-09-16 17:29:20` | `2026-09-16T21:29:20Z` | `2026-12-15T10:34:30Z` | 14019 | `87b95e118a1a9a7bb049b8734e6cb3cd1493004f67dd88d8974dba47590b82a1` |
| 1468642 | `0000950103-26-014137` | 4 | 2026-09-17 | `2026-09-17 17:38:27` | `2026-09-17T21:38:27Z` | `2026-12-15T10:34:29Z` | 10426 | `22c9fb695c118feaafa77f5f3c1d581f215098cd485d6d719639dd3d2689edd5` |
| 1468642 | `0000950103-26-014138` | 4 | 2026-09-17 | `2026-09-17 17:40:34` | `2026-09-17T21:40:34Z` | `2026-12-15T10:34:29Z` | 10411 | `f05e8f01ae38d6a0dd744bb674361bd0ef53fc9513573135900e337fef8c46bd` |
| 1468642 | `0000950103-26-014139` | 4 | 2026-09-17 | `2026-09-17 17:42:07` | `2026-09-17T21:42:07Z` | `2026-12-15T10:34:30Z` | 10521 | `3ebd25296a27b14664c336eb48c3b2abf64595797eed1338e82d9a6c6ee3958d` |
| 1468642 | `0002117905-26-000038` | 4 | 2026-09-17 | `2026-09-17 17:49:03` | `2026-09-17T21:49:03Z` | `2026-12-15T10:34:31Z` | 14747 | `43ad08a306c2a6948c625a93545f183d0c945a17653ef63f1a44c5ab871c06b5` |
| 1468642 | `0002117905-26-000039` | 4 | 2026-09-18 | `2026-09-18 16:06:58` | `2026-09-18T20:06:58Z` | `2026-12-15T10:34:31Z` | 38909 | `15116d9be3479b2d0ee260f48ec09747c6a018a6a319ab5acd3c61774860d461` |
| 1474432 | `0001651902-26-000027` | 4 | 2026-09-14 | `2026-09-14 16:26:56` | `2026-09-14T20:26:56Z` | `2026-12-15T06:12:35Z` | 16580 | `94b0f31981a3312637206f26f5881542466afaf6fe3536afd1971ec1b5c511dd` |
| 1474432 | `0001299634-26-000020` | 4 | 2026-09-14 | `2026-09-14 16:27:21` | `2026-09-14T20:27:21Z` | `2026-12-15T06:11:17Z` | 10285 | `f8f26336e549b5ee0efa7b049bcaa02181474c8a919a80b862f4f0dc21c34620` |
| 1474627 | `0001477932-26-005587` | 4 | 2026-09-14 | `2026-09-14 18:07:45` | `2026-09-14T22:07:45Z` | `2026-12-15T06:12:36Z` | 8979 | `c41be3a183d47cec1e9d4b4c177c10736a6f61f5d21eb001b033ef278e533706` |
| 1474627 | `0001477932-26-005647` | 4 | 2026-09-16 | `2026-09-16 19:44:57` | `2026-09-16T23:44:57Z` | `2026-12-15T10:34:32Z` | 8978 | `9ca324a8b33643d0a2f61a31ef43b3e98743f2ca038ef9c5802d90c0594c6781` |
| 1474627 | `0001477932-26-005712` | 4 | 2026-09-18 | `2026-09-18 18:39:30` | `2026-09-18T22:39:30Z` | `2026-12-15T10:34:32Z` | 8976 | `bd65bbcda8d981cdc4ead99ef837007f00a9df680de9bdf4000e235310414276` |
| 1477449 | `0001347535-26-000011` | 4 | 2026-09-14 | `2026-09-14 16:05:27` | `2026-09-14T20:05:27Z` | `2026-12-15T06:11:35Z` | 12570 | `f1cc53595157a2c57d5376ba5d45dff425e3edaff5a73dd66fd1bbe4b15a9020` |
| 1487197 | `0001905960-26-000003` | 4 | 2026-09-14 | `2026-09-14 16:32:56` | `2026-09-14T20:32:56Z` | `2026-12-15T06:12:41Z` | 5007 | `d1ca497e9147f298c9a255b818a1ab9e1d67a16485c827b6368b99ced64b0b46` |
| 1487197 | `0001905960-26-000004` | 4 | 2026-09-18 | `2026-09-18 16:54:30` | `2026-09-18T20:54:30Z` | `2026-12-15T10:34:33Z` | 5562 | `41d7ab6d41dd67db9426af59eb7afdbe8d7f322ef7bc372f1695b17e79ee31a4` |
| 1517375 | `0001628280-26-062040` | 4 | 2026-09-15 | `2026-09-15 16:03:12` | `2026-09-15T20:03:12Z` | `2026-12-15T06:19:36Z` | 11568 | `193a9322ddb137338e2982bfa83dbac8dd27dc4b6e52695e7f2f58e743806d34` |
| 1528396 | `0001586253-26-000012` | 4 | 2026-09-14 | `2026-09-14 16:53:16` | `2026-09-14T20:53:16Z` | `2026-12-15T06:13:06Z` | 7112 | `e9f23b9889bbb27756fd72446c63126c70e8b124df306590cffeb9d3dd074e89` |
| 1528396 | `0001805719-26-000018` | 4 | 2026-09-14 | `2026-09-14 17:08:58` | `2026-09-14T21:08:58Z` | `2026-12-15T06:13:08Z` | 7061 | `b2b05fc299fbe8d01ac1b19ee685c477537e160d7b5181dd7c44740c2273044f` |
| 1528396 | `0001917389-26-000014` | 4 | 2026-09-14 | `2026-09-14 17:19:53` | `2026-09-14T21:19:53Z` | `2026-12-15T06:13:08Z` | 7022 | `8bfb9325c7c55e94ede557f250d5512dd4bb43eb74791c1002d690e3ff9a5d24` |
| 1528396 | `0001784996-26-000086` | 4 | 2026-09-14 | `2026-09-14 17:26:50` | `2026-09-14T21:26:50Z` | `2026-12-15T06:13:07Z` | 8610 | `c73687027b16ba848cd7220c719adc09dc9c3a25678194763db55a891a3994dd` |
| 1528396 | `0001805719-26-000020` | 4 | 2026-09-15 | `2026-09-15 17:58:51` | `2026-09-15T21:58:51Z` | `2026-12-15T06:19:39Z` | 7164 | `0beab24ba863cf51d6b15e7b8c73682c1b9606f7d49cde0256a9011e664e0825` |
| 1528396 | `0001586253-26-000014` | 4 | 2026-09-15 | `2026-09-15 18:00:00` | `2026-09-15T22:00:00Z` | `2026-12-15T06:19:38Z` | 7214 | `61625a2ea98047dce29ba775bc85a12d157e13f60698136e345d9189fe11fd0c` |
| 1528396 | `0001496152-26-000012` | 4 | 2026-09-15 | `2026-09-15 18:00:45` | `2026-09-15T22:00:45Z` | `2026-12-15T06:19:32Z` | 7113 | `e39424bb7a41d5648b6b736526a485bdaa23980598b6ef58b32df840e0e12009` |
| 1528396 | `0001917389-26-000016` | 4 | 2026-09-15 | `2026-09-15 18:01:29` | `2026-09-15T22:01:29Z` | `2026-12-15T06:19:40Z` | 7082 | `570de5a2cedf0df67bb3d82e92735e00a22a325c07e63fa1a635a8324329910c` |
| 1528396 | `0001784996-26-000088` | 4 | 2026-09-15 | `2026-09-15 18:02:16` | `2026-09-15T22:02:16Z` | `2026-12-15T06:19:38Z` | 7131 | `39c055afc781e7a77b788310f286c040c639f7f564ef1bd0e8f67d45f6f3cdfa` |
| 1538379 | `0001628280-26-061864` | 4 | 2026-09-14 | `2026-09-14 16:39:10` | `2026-09-14T20:39:10Z` | `2026-12-15T06:13:14Z` | 10705 | `d90140882bf2d640fd1b79f54ca382b24d6b214a0e22e6552d21ea9ee0a72062` |
| 1538716 | `0001538716-26-000106` | 4 | 2026-09-14 | `2026-09-14 18:08:39` | `2026-09-14T22:08:39Z` | `2026-12-15T06:13:15Z` | 8312 | `f930f79b272d28ed88e63ed7c06a0cc90f8ee6683747f69e23bc3184474f1d5a` |
| 1538716 | `0001538716-26-000108` | 4 | 2026-09-14 | `2026-09-14 18:10:01` | `2026-09-14T22:10:01Z` | `2026-12-15T06:13:16Z` | 5479 | `9924e678a3dd7136e76b2f947a762c3ed7bca4773f00aa989f523bb4a9d98920` |
| 1538716 | `0001538716-26-000110` | 4 | 2026-09-14 | `2026-09-14 18:11:09` | `2026-09-14T22:11:09Z` | `2026-12-15T06:13:17Z` | 7046 | `c0fefbe493b26bc4bda5c215a0572a19cbe808a23b3c27994aa09dead38407ee` |
| 1539838 | `0001539838-26-000158` | 4 | 2026-09-14 | `2026-09-14 16:03:39` | `2026-09-14T20:03:39Z` | `2026-12-15T06:13:18Z` | 5258 | `5cf745dd5299f4af222df466dfcb908e1dfcde89883453e58bbbc78da2164105` |
| 1539838 | `0001539838-26-000159` | 4 | 2026-09-14 | `2026-09-14 16:05:44` | `2026-09-14T20:05:44Z` | `2026-12-15T06:13:19Z` | 5208 | `e31021400e3249a1a4f7ec32f2250ea45cd3882ba28dd1f26aa7bf7c66aa640b` |
| 1539838 | `0001539838-26-000160` | 4 | 2026-09-14 | `2026-09-14 16:07:04` | `2026-09-14T20:07:04Z` | `2026-12-15T06:13:20Z` | 6261 | `bd280066bb9178a7fa9a180f6ff2ab391a5c072dfa1ec5dc7131100bfd86d3a4` |
| 1539838 | `0001539838-26-000164` | 4 | 2026-09-17 | `2026-09-17 16:03:42` | `2026-09-17T20:03:42Z` | `2026-12-15T10:34:35Z` | 14135 | `8f854eb389d11b72258caf115bd13535861a85f106e8749de5d409afbef54bdf` |
| 1539838 | `0001539838-26-000165` | 4 | 2026-09-17 | `2026-09-17 16:03:48` | `2026-09-17T20:03:48Z` | `2026-12-15T10:34:35Z` | 4671 | `4604f75daa66e446abd85a11ecc4cfa8eccad3b0b442f4fe4aee5cbe34c760ae` |
| 1539838 | `0001539838-26-000166` | 4 | 2026-09-17 | `2026-09-17 16:03:53` | `2026-09-17T20:03:53Z` | `2026-12-15T10:34:36Z` | 4633 | `cf1b4761639c00dca05f16740c2e6131f14b3e88dfdd9aef53f0e104752efb91` |
| 1539838 | `0001140361-26-037009` | 4 | 2026-09-17 | `2026-09-17 17:08:56` | `2026-09-17T21:08:56Z` | `2026-12-15T10:34:34Z` | 6149 | `8c3cc890a01ab8c5801c05a2fe2db7c0ed36c2760d43ff06fed424bd3db72629` |
| 1539838 | `0001140361-26-037010` | 4 | 2026-09-17 | `2026-09-17 17:12:31` | `2026-09-17T21:12:31Z` | `2026-12-15T10:34:34Z` | 6149 | `f7b5aaaf66cb7893d2e5842f235b929ba49de83eff5647774589be31362899dc` |
| 1551306 | `0001551306-26-000152` | 4 | 2026-09-14 | `2026-09-14 17:53:50` | `2026-09-14T21:53:50Z` | `2026-12-15T06:10:48Z` | 10075 | `bcf5228bb4120a940991cc974ac606d7e116bdd39f610bc735a7f79c8e242929` |
| 1551306 | `0001551306-26-000154` | 4/A | 2026-09-18 | `2026-09-18 18:46:29` | `2026-09-18T22:46:29Z` | `2026-12-15T10:34:37Z` | 10482 | `eb2f6125432daae32697f444c20a011cb6f78965d69413e6ffc511b72df546ee` |
| 1552033 | `0001687957-26-000014` | 4 | 2026-09-14 | `2026-09-14 18:12:45` | `2026-09-14T22:12:45Z` | `2026-12-15T06:13:25Z` | 4730 | `e2cae364fb6faba19355ba26895fedceac02454b27c9643b1a555a57b239d71f` |
| 1552033 | `0002058648-26-000010` | 4 | 2026-09-16 | `2026-09-16 17:33:00` | `2026-09-16T21:33:00Z` | `2026-12-15T10:34:37Z` | 4900 | `cea0359e517257b838be1810e348c4eb1867800b888d4893b043e3f3a5e57c4a` |
| 1571996 | `0001680902-26-000009` | 4 | 2026-09-15 | `2026-09-15 16:08:25` | `2026-09-15T20:08:25Z` | `2026-12-15T06:19:53Z` | 4748 | `025ed0aae270fd48365719bca770482b67ef3be8d1254f1987d51da6a689e377` |
| 1571996 | `0002110325-26-000008` | 4 | 2026-09-15 | `2026-09-15 16:10:30` | `2026-09-15T20:10:30Z` | `2026-12-15T06:19:54Z` | 5344 | `0e6d8190b44982315ae7f0a011bf9faecfcd8532d153e8975aa47242ac836a04` |
| 1571996 | `0001193125-26-392044` | 4 | 2026-09-15 | `2026-09-15 16:48:46` | `2026-09-15T20:48:46Z` | `2026-12-15T06:19:02Z` | 69427 | `4432efbdcaa681eeaf7f1ff61ee53dd8318eae8cc9d8efea31a846eedfe0191f` |
| 1571996 | `0001193125-26-392050` | 4 | 2026-09-15 | `2026-09-15 16:50:31` | `2026-09-15T20:50:31Z` | `2026-12-15T06:19:03Z` | 71034 | `922fce9137dadf9b310d79c91f3d58df48c707a964ecd74e880b36bc41bbfefd` |
| 1571996 | `0001193125-26-392079` | 4 | 2026-09-15 | `2026-09-15 16:56:21` | `2026-09-15T20:56:21Z` | `2026-12-15T06:19:04Z` | 72064 | `8fdff8b01a8f8fdbbf62aad1534e7eb8873258cd2e755d4b85d80c4040d544bf` |
| 1571996 | `0001193125-26-392089` | 4 | 2026-09-15 | `2026-09-15 16:58:52` | `2026-09-15T20:58:52Z` | `2026-12-15T06:19:05Z` | 70342 | `c23f620e27249f6cb58cf8f5fb2d04b5e4a5b7f87c1690ce6d4f0f94c0621458` |
| 1571996 | `0001193125-26-392114` | 4 | 2026-09-15 | `2026-09-15 17:08:12` | `2026-09-15T21:08:12Z` | `2026-12-15T06:19:06Z` | 69366 | `62e3b8c66c020949ea5799140be7765c2a633eb6dbae15b30a8cad2ccd97b9bd` |
| 1571996 | `0001193125-26-393126` | 4 | 2026-09-16 | `2026-09-16 16:30:13` | `2026-09-16T20:30:13Z` | `2026-12-15T10:34:38Z` | 52798 | `309efd7d9a2bfa612e0136bec6727c58a09b895f278150090a45d2ed7c189079` |
| 1571996 | `0001193125-26-393128` | 4 | 2026-09-16 | `2026-09-16 16:30:17` | `2026-09-16T20:30:17Z` | `2026-12-15T10:34:39Z` | 52237 | `b3032198cfc38d3c417b06e1c698c6666625f5003ad996c8ecd330d388f3f35f` |
| 1571996 | `0001193125-26-393129` | 4 | 2026-09-16 | `2026-09-16 16:30:20` | `2026-09-16T20:30:20Z` | `2026-12-15T10:34:39Z` | 52765 | `742849e7d0e657635e79586c399c932700d98a6fd1be78f302d1fefd2c2c8d9e` |
| 1571996 | `0001193125-26-393131` | 4 | 2026-09-16 | `2026-09-16 16:30:24` | `2026-09-16T20:30:24Z` | `2026-12-15T10:34:40Z` | 57697 | `060a1bf1d959580888df9a46e08d62e1e2e6bbe952ff18a9ecd8c76727d211bb` |
| 1571996 | `0001193125-26-393134` | 4 | 2026-09-16 | `2026-09-16 16:30:33` | `2026-09-16T20:30:33Z` | `2026-12-15T10:34:41Z` | 52754 | `c8e568baa9174b4b72a017d03bf3eb00944ad27e23539928b9d54f068ac51f8e` |
| 1571996 | `0001193125-26-394520` | 4 | 2026-09-17 | `2026-09-17 17:17:00` | `2026-09-17T21:17:00Z` | `2026-12-15T10:34:42Z` | 68865 | `a3070aa30d947d83b8d37b5459e2f06d63112108160e91e5c117be6f35eb005a` |
| 1571996 | `0001193125-26-394534` | 4 | 2026-09-17 | `2026-09-17 17:20:58` | `2026-09-17T21:20:58Z` | `2026-12-15T10:34:43Z` | 28239 | `1b21caad411aeaaf1d7a7f7b989114b7b00a8743d426bab8e4dd901cca1df517` |
| 1571996 | `0001193125-26-394573` | 4 | 2026-09-17 | `2026-09-17 17:39:25` | `2026-09-17T21:39:25Z` | `2026-12-15T10:34:44Z` | 71920 | `9354e416b63ee08ffb2840cbc14708cd0755ffe620a094228250bb7dfa250d1b` |
| 1571996 | `0001193125-26-394601` | 4 | 2026-09-17 | `2026-09-17 17:50:33` | `2026-09-17T21:50:33Z` | `2026-12-15T10:34:45Z` | 71198 | `a7d03eefadd2f231652ddd5869f6bfd39b416fab3fedbfa583720102e76c40d1` |
| 1571996 | `0001193125-26-394614` | 4 | 2026-09-17 | `2026-09-17 17:56:41` | `2026-09-17T21:56:41Z` | `2026-12-15T10:34:46Z` | 71967 | `6cca09a918650ee60aced008ffd47453046375368b9cc706035fd6996c76d7d3` |
| 1571996 | `0001193125-26-394630` | 4 | 2026-09-17 | `2026-09-17 18:03:57` | `2026-09-17T22:03:57Z` | `2026-12-15T10:34:46Z` | 71907 | `4e314772fc355bbd7c269cdecaf0cc07c95f12a58a5257d99c728e5176cb1e9d` |
| 1571996 | `0001193125-26-395610` | 4 | 2026-09-18 | `2026-09-18 16:30:05` | `2026-09-18T20:30:05Z` | `2026-12-15T10:34:47Z` | 52770 | `765f5aece39aa0bb8f04df780569a629a4d07f5abf844f2cd040c34fa5631ef6` |
| 1571996 | `0001193125-26-395611` | 4 | 2026-09-18 | `2026-09-18 16:30:08` | `2026-09-18T20:30:08Z` | `2026-12-15T10:34:48Z` | 52764 | `85037023614e35d730234509d478833f1caf1f12ca9721a963c6f5af6f30b198` |
| 1571996 | `0001193125-26-395613` | 4 | 2026-09-18 | `2026-09-18 16:30:13` | `2026-09-18T20:30:13Z` | `2026-12-15T10:34:49Z` | 52811 | `b4a34f1e99170457a93b32eee69ce77267059e4f40b5d2e84e391828d245186e` |
| 1571996 | `0001193125-26-395615` | 4 | 2026-09-18 | `2026-09-18 16:30:18` | `2026-09-18T20:30:18Z` | `2026-12-15T10:34:49Z` | 59130 | `de548ede9d8ba0c931e905b5deb216b491446cd01260c9505728a37cc902f580` |
| 1571996 | `0001193125-26-395616` | 4 | 2026-09-18 | `2026-09-18 16:30:22` | `2026-09-18T20:30:22Z` | `2026-12-15T10:34:50Z` | 52252 | `692b62184557abdb2904ce0e96552ec90ab6b6ea9b91550144e7368299cf5b57` |
| 1576280 | `0001927831-26-000022` | 4 | 2026-09-14 | `2026-09-14 18:11:43` | `2026-09-14T22:11:43Z` | `2026-12-15T06:13:36Z` | 5104 | `7832a32d8c548588da1e43ab86a6111a5cc771b72c44329b979e4acdd522c16a` |
| 1576280 | `0001402256-26-000004` | 4 | 2026-09-14 | `2026-09-14 18:12:29` | `2026-09-14T22:12:29Z` | `2026-12-15T06:12:02Z` | 6895 | `db5f3b82d0d4bb546a6746c08415828c431fad862f893f4488dc86611d174241` |
| 1576280 | `0001968281-26-000025` | 4 | 2026-09-17 | `2026-09-17 17:09:28` | `2026-09-17T21:09:28Z` | `2026-12-15T10:34:51Z` | 8223 | `f508cdad6448b05234f9b721d4db147a4c6bfa5a21ea305c9b709784ef1a1baa` |
| 1576280 | `0001402256-26-000006` | 4 | 2026-09-17 | `2026-09-17 17:09:55` | `2026-09-17T21:09:55Z` | `2026-12-15T10:34:50Z` | 4531 | `d8e099aca1fb1450f02d03e5869f7d7149ca316645ed884e5eb300416a36808b` |
| 1576280 | `0001666236-26-000024` | 4 | 2026-09-17 | `2026-09-17 17:10:38` | `2026-09-17T21:10:38Z` | `2026-12-15T10:34:51Z` | 10657 | `74aafc8ad0135d18f2f998046a3fd60dfd2bbeca8a1d7a2618330d7efac8a79f` |
| 1576280 | `0001977179-26-000016` | 4 | 2026-09-17 | `2026-09-17 17:11:21` | `2026-09-17T21:11:21Z` | `2026-12-15T10:34:52Z` | 4596 | `d5d9010e27dc05bc38d4ca4a1fe7d6a74e60b69a41ccfb3f9de3b68bc6886be1` |
| 1580560 | `0001628280-26-062038` | 4 | 2026-09-15 | `2026-09-15 16:01:54` | `2026-09-15T20:01:54Z` | `2026-12-15T06:19:58Z` | 6436 | `c99a1055cb22c83769569a1002311dd7567b6261469da961178991f636a43097` |
| 1590895 | `0001158390-26-000007` | 4/A | 2026-09-14 | `2026-09-14 18:42:20` | `2026-09-14T22:42:20Z` | `2026-12-15T06:10:22Z` | 5824 | `3ce96d4a6b53b971e6b65fe1035feda85db8d5d8a13a698a3c0c845355f82d0a` |
| 1590895 | `0001158390-26-000009` | 4 | 2026-09-14 | `2026-09-14 18:43:01` | `2026-09-14T22:43:01Z` | `2026-12-15T06:10:22Z` | 6832 | `1e8e7d83eb6845d8aea5a16e56802487b76232d424cc48f4983c50c225f664ac` |
| 1590895 | `0001158390-26-000012` | 4 | 2026-09-16 | `2026-09-16 18:15:20` | `2026-09-16T22:15:20Z` | `2026-12-15T10:34:53Z` | 6833 | `b144bb242f4797773f874ea90b39c4517e16a74a66f63569b9a8a396db9a4c8f` |
| 1591588 | `0001108038-26-000006` | 4 | 2026-09-14 | `2026-09-14 11:45:18` | `2026-09-14T15:45:18Z` | `2026-12-15T06:10:09Z` | 10661 | `c7987cbab7aadb578564892d0f0b94271961d48c5b75d8891bbb5ffc6ebae878` |
| 1591588 | `0001437668-26-000004` | 4 | 2026-09-15 | `2026-09-15 10:35:07` | `2026-09-15T14:35:07Z` | `2026-12-15T06:19:14Z` | 6298 | `8537e9e1bbfc6fe73e2ae4e094e90c27a3b5161a6cf776b4a54e441be16a99af` |
| 1591588 | `0001194016-26-000004` | 4 | 2026-09-16 | `2026-09-16 15:44:48` | `2026-09-16T19:44:48Z` | `2026-12-15T10:34:53Z` | 8993 | `523122662dde48d2e4b7bab841cd2ab226d3af6d6252fb1119863e669f806316` |
| 1591588 | `0001194016-26-000006` | 4 | 2026-09-18 | `2026-09-18 09:50:50` | `2026-09-18T13:50:50Z` | `2026-12-15T10:34:54Z` | 11102 | `89f5b326922c190d9af2738750759508fe6e6fd77dc52691b426361a17fb8577` |
| 1593275 | `0002094343-26-000008` | 4 | 2026-09-14 | `2026-09-14 17:39:39` | `2026-09-14T21:39:39Z` | `2026-12-15T06:13:41Z` | 7542 | `c275b90097168cf3a1c67d7e50c5ffa5a51cf5ffc40ab51b52e0671597be4b5a` |
| 1596993 | `0000919574-26-006310` | 4 | 2026-09-14 | `2026-09-14 16:29:01` | `2026-09-14T20:29:01Z` | `2026-12-15T06:13:44Z` | 4756 | `359ae9fa4fe5e5531c60f916405b5fca82e3dcb98ca6e326ee660fa5009aa1f7` |
| 1596993 | `0000919574-26-006362` | 4 | 2026-09-17 | `2026-09-17 16:47:09` | `2026-09-17T20:47:09Z` | `2026-12-15T10:34:55Z` | 4785 | `43604707501e80a40150402574d6d54642c343242e1e0b19d52c5b12f738cec0` |
| 1611052 | `0001628280-26-061947` | 4 | 2026-09-14 | `2026-09-14 20:38:07` | `2026-09-15T00:38:07Z` | `2026-12-15T06:13:51Z` | 14227 | `7cbfbe368bf2d399725cb72b2b954c072df1114097c1467492a18bab126d4305` |
| 1611115 | `0001610717-26-000415` | 4 | 2026-09-14 | `2026-09-14 17:11:08` | `2026-09-14T21:11:08Z` | `2026-12-15T06:13:52Z` | 7154 | `bb62d1bed9f8a5af6527082187881cea3d9e21146cbd8589dd16583466c10830` |
| 1611115 | `0001610717-26-000416` | 4 | 2026-09-14 | `2026-09-14 17:12:16` | `2026-09-14T21:12:16Z` | `2026-12-15T06:13:52Z` | 7177 | `08178ee1c2212226be39cfe507d1779f1bd1d94e168bb81cb45bf3b9f732ec5c` |
| 1611115 | `0001610717-26-000417` | 4 | 2026-09-14 | `2026-09-14 17:13:39` | `2026-09-14T21:13:39Z` | `2026-12-15T06:13:53Z` | 8173 | `3a13f541d6693205ccd37abb7673f33ec1ca8d0d6b2687f05de26e52a5c82eda` |
| 1628171 | `0002124509-26-000004` | 4 | 2026-09-14 | `2026-09-14 18:03:59` | `2026-09-14T22:03:59Z` | `2026-12-15T06:13:57Z` | 17351 | `165c6b46d83f67b7e38e879771101d269910d2c7de2aa6300943ee29786ba98e` |
| 1628171 | `0001462808-26-000007` | 4 | 2026-09-15 | `2026-09-15 18:00:04` | `2026-09-15T22:00:04Z` | `2026-12-15T06:19:18Z` | 26625 | `78934f1a8836b8b32fa2835fd50d5293ac52184b4ece4723833c9de618a4d017` |
| 1628171 | `0001800668-26-000007` | 4 | 2026-09-18 | `2026-09-18 18:00:03` | `2026-09-18T22:00:03Z` | `2026-12-15T10:34:57Z` | 6310 | `bed9661c78f011bb63ebb0f88bd58448312abe562957e993eafc2cbfb03ebf25` |
| 1628171 | `0001969082-26-000009` | 4 | 2026-09-18 | `2026-09-18 18:01:03` | `2026-09-18T22:01:03Z` | `2026-12-15T10:34:58Z` | 6899 | `a177619fbe2dbd41991240b7973419c0b7ac64bbb1b556e301b7b1735f0969d1` |
| 1628171 | `0001246842-26-000008` | 4 | 2026-09-18 | `2026-09-18 18:02:05` | `2026-09-18T22:02:05Z` | `2026-12-15T10:34:55Z` | 9376 | `8d2b78b3b11b51b1e4e190a7a957a291d3a05389c98e648031fca18b9cdb9b6e` |
| 1628171 | `0001294192-26-000007` | 4 | 2026-09-18 | `2026-09-18 18:03:05` | `2026-09-18T22:03:05Z` | `2026-12-15T10:34:56Z` | 6863 | `526c4cbaea7637c28ccdebe3508b5466256533e94aba36ff05d0cf2e3ecf285e` |
| 1628171 | `0001462808-26-000010` | 4 | 2026-09-18 | `2026-09-18 18:04:03` | `2026-09-18T22:04:03Z` | `2026-12-15T10:34:56Z` | 6981 | `3183a603e4a2db6296e3089ab959c8a5f895d8d0cf7cdcfaee68780cac7b086e` |
| 1628171 | `0002124509-26-000008` | 4 | 2026-09-18 | `2026-09-18 18:05:04` | `2026-09-18T22:05:04Z` | `2026-12-15T10:34:59Z` | 6958 | `23c708fcea476836c7f424ff2b0a27d0f28354cc32879c5069872e3c1b86c9e3` |
| 1628171 | `0001835966-26-000006` | 4 | 2026-09-18 | `2026-09-18 18:06:03` | `2026-09-18T22:06:03Z` | `2026-12-15T10:34:57Z` | 6541 | `d3393645bf73bbebd76158a78f4dc35a78d7d0d4a22940272da9e40ebb7cb199` |
| 1639691 | `0001639691-26-000104` | 4 | 2026-09-14 | `2026-09-14 16:23:38` | `2026-09-14T20:23:38Z` | `2026-12-15T06:14:01Z` | 5441 | `867af78519f6341949ef3246354ffc8f1ea176cb0161821ac47a4c1ef56191d2` |
| 1639691 | `0001639691-26-000106` | 4 | 2026-09-16 | `2026-09-16 16:23:19` | `2026-09-16T20:23:19Z` | `2026-12-15T10:34:59Z` | 6466 | `483b8f4494323d0e96ff11c65a0d6af109bf045687da65152b44ccf07175aa97` |
| 1641614 | `0001605873-26-000004` | 4 | 2026-09-14 | `2026-09-14 19:37:01` | `2026-09-14T23:37:01Z` | `2026-12-15T06:13:50Z` | 4628 | `c4c9a8fd6f33eeab66707aaf89f71f016d755a9f75cc0f34ece4a797733fbca8` |
| 1641614 | `0001654770-26-000004` | 4 | 2026-09-14 | `2026-09-14 19:42:28` | `2026-09-14T23:42:28Z` | `2026-12-15T06:14:03Z` | 5750 | `a81d0ce90ba457d036fd5c012988bba4cc2932fd7297b1ab3e74252b28472077` |
| 1641614 | `0001751947-26-000004` | 4 | 2026-09-14 | `2026-09-14 19:43:48` | `2026-09-14T23:43:48Z` | `2026-12-15T06:14:04Z` | 4661 | `f7b1106be10bc895a340de1526ab1079093da2149b223a7273935803b1a8dc57` |
| 1641614 | `0001317406-26-000006` | 4 | 2026-09-14 | `2026-09-14 19:45:58` | `2026-09-14T23:45:58Z` | `2026-12-15T06:11:23Z` | 5645 | `b161afe62dfd4e6af312390854b97d7abf38b40961b9f2fcf4e55661cedda3ac` |
| 1641614 | `0001104659-26-107610` | 4 | 2026-09-14 | `2026-09-14 19:56:55` | `2026-09-14T23:56:55Z` | `2026-12-15T06:14:02Z` | 8067 | `d72824b4b08108a55a78727596e914de87813b80ae3a75c632d493f38b815e32` |
| 1641614 | `0001655148-26-000004` | 4 | 2026-09-14 | `2026-09-14 21:39:22` | `2026-09-15T01:39:22Z` | `2026-12-15T06:14:04Z` | 10372 | `896205cf9062e66adb7933065f798a2e7e2c46a4a3800c161fb5c7b454190d74` |
| 1649904 | `0001649904-26-000026` | 4 | 2026-09-14 | `2026-09-14 19:37:32` | `2026-09-14T23:37:32Z` | `2026-12-15T06:11:47Z` | 17385 | `4c41b5d2f76687f62acb06474116047b141a799a269fca58fd891f68444bb75f` |
| 1654126 | `0001976408-26-000846` | 4 | 2026-09-15 | `2026-09-15 11:04:36` | `2026-09-15T15:04:36Z` | `2026-12-15T06:20:12Z` | 9103 | `79b27619726d3bae5324089e401d432b03d1cd5ff5b682d0553c91578e3e3deb` |
| 1654126 | `0001976408-26-000851` | 4 | 2026-09-16 | `2026-09-16 07:11:12` | `2026-09-16T11:11:12Z` | `2026-12-15T10:35:00Z` | 12467 | `4dd14c0dbe1a5d73b5eb817c44fbd70a112c7bf6d9ae81e08877286fecb83a2e` |
| 1658551 | `0001193125-26-390507` | 4 | 2026-09-14 | `2026-09-14 16:00:03` | `2026-09-14T20:00:03Z` | `2026-12-15T06:14:18Z` | 7009 | `e024b0804bc8dc9b6967fbc51482e2d46bfd45ca18d4f02a50c3b008921a06b3` |
| 1658551 | `0001193125-26-390506` | 4 | 2026-09-14 | `2026-09-14 16:00:05` | `2026-09-14T20:00:05Z` | `2026-12-15T06:14:17Z` | 7029 | `38ebd9045c296175d5737697160e8619d43342a4011ecd5beb651747a861fced` |
| 1658551 | `0001193125-26-390508` | 4 | 2026-09-14 | `2026-09-14 16:00:06` | `2026-09-14T20:00:06Z` | `2026-12-15T06:14:19Z` | 6670 | `9bef60941de25285ecedc5f99318281a3136b8e4deb26bb5598272087dc86876` |
| 1658551 | `0001193125-26-390509` | 4 | 2026-09-14 | `2026-09-14 16:00:08` | `2026-09-14T20:00:08Z` | `2026-12-15T06:10:59Z` | 11753 | `a2f3d16963347fc06a1dd7d638d801db082adf025b588da232446180098e1a90` |
| 1658551 | `0001193125-26-390510` | 4 | 2026-09-14 | `2026-09-14 16:00:09` | `2026-09-14T20:00:09Z` | `2026-12-15T06:11:29Z` | 7029 | `98c07528f188f285a9a13399e24183784e23e0ccd29ba99a96e6907e1e87e394` |
| 1661053 | `0001493152-26-042629` | 4 | 2026-09-14 | `2026-09-14 18:56:49` | `2026-09-14T22:56:49Z` | `2026-12-15T06:14:19Z` | 4954 | `7f7fbbfd2a35704a63468a21327fce5d5dd4183a80a200900c6caa4fd13369b0` |
| 1673743 | `0002062781-26-000022` | 4 | 2026-09-14 | `2026-09-14 16:15:24` | `2026-09-14T20:15:24Z` | `2026-12-15T06:14:27Z` | 27928 | `ae78b1fad514efc43e1d54f880086fd0ec2f8975e7e90e97c827c51a181a4c63` |
| 1673743 | `0002062781-26-000024` | 4 | 2026-09-15 | `2026-09-15 19:21:11` | `2026-09-15T23:21:11Z` | `2026-12-15T06:20:18Z` | 22270 | `fa63b1b831fe1eda4031196216b00767270afb3f756ea6cc73b05f0757a0fab7` |
| 1673743 | `0001193125-26-393293` | 4 | 2026-09-16 | `2026-09-16 17:47:21` | `2026-09-16T21:47:21Z` | `2026-12-15T10:35:00Z` | 6253 | `f092381c513c4bb427316bf515f8cf99749566c3017272b86ce2f909f1ffce8d` |
| 1682852 | `0001682852-26-000174` | 4 | 2026-09-14 | `2026-09-14 16:25:21` | `2026-09-14T20:25:21Z` | `2026-12-15T06:14:30Z` | 9949 | `adcdc2b1feaa76a09defab72e023ae954f99ccf48ba8d0cdb270e6d9f095f37b` |
| 1682852 | `0001682852-26-000176` | 4 | 2026-09-16 | `2026-09-16 16:48:33` | `2026-09-16T20:48:33Z` | `2026-12-15T10:35:01Z` | 16016 | `d5000b34fffed94bbedc4adfb853137db5c6b462b54d21813be4f93a5a36db8a` |
| 1699350 | `0002070664-26-000006` | 4 | 2026-09-14 | `2026-09-14 20:23:05` | `2026-09-15T00:23:05Z` | `2026-12-15T06:14:34Z` | 9046 | `815ac746b8d2ff275e09ec605a1f082f0f49f40392c8bd6f75e7a521e70e65f5` |
| 1703399 | `0001193125-26-391225` | 4 | 2026-09-15 | `2026-09-15 06:02:00` | `2026-09-15T10:02:00Z` | `2026-12-15T06:20:26Z` | 19761 | `96a8d7a106d0969ca064079105c2225409784d4900679bad2844df835cf0516b` |
| 1703399 | `0001193125-26-391231` | 4 | 2026-09-15 | `2026-09-15 06:03:16` | `2026-09-15T10:03:16Z` | `2026-12-15T06:20:27Z` | 19785 | `f23ca7caaf65c242fa3196bbc1423e1e0c53b51bbc4641f84e328f2efb180c7c` |
| 1703399 | `0001193125-26-391234` | 4 | 2026-09-15 | `2026-09-15 06:03:39` | `2026-09-15T10:03:39Z` | `2026-12-15T06:20:27Z` | 19781 | `aefe7d1d3565153848187260fa3c7680a67e8b5aaa3d58d10bf3ac08f8703f06` |
| 1703399 | `0001193125-26-393660` | 4 | 2026-09-17 | `2026-09-17 06:16:05` | `2026-09-17T10:16:05Z` | `2026-12-15T10:35:01Z` | 16316 | `00a1e9506f6c4a292f938509e567e91624308783ac671b8d64a2af767e63b7bf` |
| 1703399 | `0001193125-26-393664` | 4 | 2026-09-17 | `2026-09-17 06:16:42` | `2026-09-17T10:16:42Z` | `2026-12-15T10:35:02Z` | 16342 | `eefd20966322c24dc9c38910dd4ad329c421432e1548095268464401feb8d37b` |
| 1703399 | `0001193125-26-393666` | 4 | 2026-09-17 | `2026-09-17 06:20:06` | `2026-09-17T10:20:06Z` | `2026-12-15T10:35:03Z` | 19323 | `62365ea60304359912f574e8ad91471bf75240086b96c2c24d8272da832bab21` |
| 1703647 | `0001193125-26-390556` | 4 | 2026-09-14 | `2026-09-14 16:05:25` | `2026-09-14T20:05:25Z` | `2026-12-15T06:14:35Z` | 5838 | `3bf4054b922efeda9f9e6fc4219fa428e516509be88bd2d4a0853dd5c12a94b2` |
| 1703647 | `0001030575-26-000014` | 4 | 2026-09-15 | `2026-09-15 16:15:14` | `2026-09-15T20:15:14Z` | `2026-12-15T06:17:00Z` | 11924 | `1a4de0313fcdea8adfd45005da460a3457a95aba844fabe58430044a5bbb60b2` |
| 1734722 | `0001855778-26-000007` | 4 | 2026-09-14 | `2026-09-14 16:29:35` | `2026-09-14T20:29:35Z` | `2026-12-15T06:14:44Z` | 5477 | `fe9a15b9093f0f038e2541ecd5c07358b8d089b8eb284ad3dc88b571e6729fc7` |
| 1734722 | `0002127293-26-000008` | 4 | 2026-09-17 | `2026-09-17 16:07:23` | `2026-09-17T20:07:23Z` | `2026-12-15T10:35:04Z` | 5501 | `076c8e61b5f3ef856a5b6c8a1a94cdea90b39b448da4307ac97c00cbf4e08495` |
| 1735707 | `0000950157-26-001015` | 4 | 2026-09-15 | `2026-09-15 16:12:32` | `2026-09-15T20:12:32Z` | `2026-12-15T06:20:35Z` | 4706 | `5cadb6a84e9e2ffb6a81009dbfacc0e6b20274b0a277ffad9ca1602ee70f7574` |
| 1743905 | `0001493152-26-042587` | 4 | 2026-09-14 | `2026-09-14 16:30:12` | `2026-09-14T20:30:12Z` | `2026-12-15T06:13:38Z` | 7062 | `edf6851792ebff4e5818d53fa44d4ffcc58affc9d25d13ed8eb73bb5f405848d` |
| 1753539 | `0001400954-26-000009` | 4 | 2026-09-14 | `2026-09-14 16:35:58` | `2026-09-14T20:35:58Z` | `2026-12-15T06:11:52Z` | 6227 | `504a4b870ec18b22342cb4759f2f98a9f2df505d3e3d37d704ed908656255992` |
| 1753539 | `0001349983-26-000009` | 4 | 2026-09-14 | `2026-09-14 16:36:17` | `2026-09-14T20:36:17Z` | `2026-12-15T06:11:37Z` | 6279 | `396e11d47979f737e218d0dec52bdafd0539c994fdcf6b7785f254e094a2a3e9` |
| 1753539 | `0001753539-26-000145` | 4 | 2026-09-14 | `2026-09-14 16:36:34` | `2026-09-14T20:36:34Z` | `2026-12-15T06:12:15Z` | 6243 | `4e5627df279405bac6dfcf87c53616be0851318f24ef8d9d6cda69095b41715f` |
| 1753539 | `0001400956-26-000011` | 4 | 2026-09-14 | `2026-09-14 16:36:51` | `2026-09-14T20:36:51Z` | `2026-12-15T06:11:53Z` | 5619 | `3b743de3b7745e08d713f7fdfed9dadd0e7c813d0ae46d15d70728482a318424` |
| 1753539 | `0001791883-26-000003` | 4 | 2026-09-14 | `2026-09-14 16:37:08` | `2026-09-14T20:37:08Z` | `2026-12-15T06:14:46Z` | 7504 | `4d99a7d2baa14087b9d3225aa83448b5734cd0f140931afe87855be48f334886` |
| 1753539 | `0001809523-26-000012` | 4 | 2026-09-14 | `2026-09-14 16:37:30` | `2026-09-14T20:37:30Z` | `2026-12-15T06:14:47Z` | 5640 | `5ff4ccae449cdf66e8842951b69cf49d5fd90b39b461dac632b1dfcb4feda80e` |
| 1753539 | `0001878918-26-000003` | 4 | 2026-09-14 | `2026-09-14 16:37:48` | `2026-09-14T20:37:48Z` | `2026-12-15T06:14:48Z` | 5614 | `9246950eab742038d3ff0b8dea517ce69bd52657dc42c48d6ce0369b8d722278` |
| 1753539 | `0001865965-26-000008` | 4 | 2026-09-14 | `2026-09-14 16:38:09` | `2026-09-14T20:38:09Z` | `2026-12-15T06:14:48Z` | 6898 | `66f152950fdc39ef3c998019c2483386c05dabf5e6cfb3b1a12fabe7531c29b2` |
| 1753539 | `0001217124-26-000009` | 4 | 2026-09-14 | `2026-09-14 16:38:22` | `2026-09-14T20:38:22Z` | `2026-12-15T06:10:47Z` | 5496 | `cc01db42912330c688c8eafecde25e8df68d8d650c6e07ba5a739057b9911ad1` |
| 1756908 | `0001510281-26-000299` | 4 | 2026-09-14 | `2026-09-14 09:37:32` | `2026-09-14T13:37:32Z` | `2026-12-15T06:13:00Z` | 6622 | `665088e410b198ca7fde6a52d4507fd4549fa208bc13122d3745abc6b65d5573` |
| 1756908 | `0001510281-26-000303` | 4 | 2026-09-17 | `2026-09-17 10:05:32` | `2026-09-17T14:05:32Z` | `2026-12-15T10:35:04Z` | 5041 | `978ef2517ea7e42f9ae9e118a8dbfaf9e06027eac9696a2ac8a5e2a72f1c9921` |
| 1759425 | `0001197350-26-000010` | 4 | 2026-09-15 | `2026-09-15 16:10:07` | `2026-09-15T20:10:07Z` | `2026-12-15T06:17:56Z` | 8868 | `479521daac1d79dd9ad6498b1519bd936549b74300d011551d739844d38c8dac` |
| 1776985 | `0002123975-26-000015` | 4 | 2026-09-14 | `2026-09-14 16:50:41` | `2026-09-14T20:50:41Z` | `2026-12-15T06:14:57Z` | 7452 | `e768e472b4474561c82cd1a7dadd521b370847d6c9314eeba26ab9b915873a4d` |
| 1776985 | `0002123975-26-000017` | 4 | 2026-09-16 | `2026-09-16 16:46:20` | `2026-09-16T20:46:20Z` | `2026-12-15T10:35:05Z` | 7452 | `98c9ecde934d13235efea54c21debe768c40655f757662f611a5a1187ee97b86` |
| 1776985 | `0002123975-26-000019` | 4 | 2026-09-18 | `2026-09-18 16:41:36` | `2026-09-18T20:41:36Z` | `2026-12-15T10:35:06Z` | 7452 | `a1fe2ac8926e9c918e9ef6524456d2f8f461bb4c3effb6b278cc988401244708` |
| 1783879 | `0001870914-26-000025` | 4 | 2026-09-14 | `2026-09-14 16:33:23` | `2026-09-14T20:33:23Z` | `2026-12-15T06:14:59Z` | 440370 | `dd3333c14de255632d1eabf78f1f16c51e1dd1ed829299944837a580fb0fbe5c` |
| 1783879 | `0002108589-26-000024` | 4 | 2026-09-17 | `2026-09-17 16:41:12` | `2026-09-17T20:41:12Z` | `2026-12-15T10:35:06Z` | 14637 | `79b1c4c8b1c71b4dae1cc2cd878c52d0b9ccbfaefda3f269de929d4f697c5b15` |
| 1795586 | `0001820725-26-000006` | 4 | 2026-09-14 | `2026-09-14 16:36:57` | `2026-09-14T20:36:57Z` | `2026-12-15T06:15:00Z` | 7090 | `650e90da530897f2287f2eb635a899777d7ecdc90bbc319f4b2de83ab7219e7e` |
| 1795586 | `0001318214-26-000006` | 4 | 2026-09-14 | `2026-09-14 17:51:28` | `2026-09-14T21:51:28Z` | `2026-12-15T06:11:25Z` | 17737 | `840d8eb8ad6f75fc55998a031f75a23bcec8a691d93a1cb2373ddc5a3a792f96` |
| 1795586 | `0001376066-26-000007` | 4 | 2026-09-14 | `2026-09-14 21:55:41` | `2026-09-15T01:55:41Z` | `2026-12-15T06:11:45Z` | 25112 | `1070424462344ae94882eba922eb993f1a4a02ad666e5b55650d2ef7afe85752` |
| 1795586 | `0002061801-26-000019` | 4 | 2026-09-15 | `2026-09-15 17:03:59` | `2026-09-15T21:03:59Z` | `2026-12-15T06:20:56Z` | 8057 | `22e33989b20ec85b54ddd6ddb59f09fceb4f0fa84823e75da3a7c967adce6a4a` |
| 1795586 | `0002061219-26-000017` | 4 | 2026-09-15 | `2026-09-15 17:06:11` | `2026-09-15T21:06:11Z` | `2026-12-15T06:20:56Z` | 8022 | `c15384ce6a6ff74297e3ef748061d90d5d542f76d2abcf905b35f99423128b33` |
| 1795586 | `0001193125-26-392296` | 4 | 2026-09-15 | `2026-09-15 20:37:03` | `2026-09-16T00:37:03Z` | `2026-12-15T06:19:48Z` | 36078 | `622a98331f947d58b9164494b3c26c700cce8d29292027139a22441b860297c3` |
| 1795586 | `0001193125-26-392300` | 4 | 2026-09-15 | `2026-09-15 20:43:12` | `2026-09-16T00:43:12Z` | `2026-12-15T06:19:47Z` | 23263 | `5fabaa2d27a4f2616dac7090ae2cddc87060d74ea036ee352e1410d2fef2a3ff` |
| 1795586 | `0001241526-26-000021` | 4 | 2026-09-16 | `2026-09-16 18:19:58` | `2026-09-16T22:19:58Z` | `2026-12-15T10:35:08Z` | 11238 | `64ead0cd912702a2c7d2870bef9f66612c18417eba8648fa006e730ce6f2cb95` |
| 1795586 | `0001318214-26-000009` | 4 | 2026-09-16 | `2026-09-16 18:55:47` | `2026-09-16T22:55:47Z` | `2026-12-15T10:35:08Z` | 26291 | `678a923761e708d9f599d75f58348465856bdc346098f46385da38df6881f42a` |
| 1795586 | `0001193125-26-393439` | 4 | 2026-09-16 | `2026-09-16 20:21:07` | `2026-09-17T00:21:07Z` | `2026-12-15T10:35:07Z` | 48053 | `5d98bd5aab720eddc795dbe0e7b8f8e523cd77752f5d338aa0f478695c022b0f` |
| 1795586 | `0001193125-26-393444` | 4 | 2026-09-16 | `2026-09-16 20:27:20` | `2026-09-17T00:27:20Z` | `2026-12-15T10:35:07Z` | 35238 | `3bfa920c018b3020923a4c2ee9a4bc7cac3754395285a7b2101d1ec6e94e39be` |
| 1801170 | `0001801170-26-000218` | 4 | 2026-09-14 | `2026-09-14 20:52:40` | `2026-09-15T00:52:40Z` | `2026-12-15T06:15:01Z` | 4966 | `7139f7e2bf2db657553a9d3a37d4d2f1920bbadbc6e0b9433b4cceb193c0ab71` |
| 1801170 | `0001839066-26-000045` | 4 | 2026-09-15 | `2026-09-15 19:48:03` | `2026-09-15T23:48:03Z` | `2026-12-15T06:20:57Z` | 6245 | `aa7308b83077c0f478eb427ccd91eb68c7d71683622590cd0e0bf4f2b3daedfd` |
| 1801170 | `0001999086-26-000031` | 4 | 2026-09-15 | `2026-09-15 20:11:21` | `2026-09-16T00:11:21Z` | `2026-12-15T06:20:58Z` | 6119 | `344ca58a8f7250cd28619836e39e1aaff74c4f52b82c7d7f9bcf634b6ce738bd` |
| 1801170 | `0001971702-26-000017` | 4 | 2026-09-16 | `2026-09-16 16:27:27` | `2026-09-16T20:27:27Z` | `2026-12-15T10:35:10Z` | 6487 | `4f02f9b712f8d28ffb2f9250af65d113e34b4d278c04d862cf4ea2d85ba2e2bd` |
| 1801170 | `0001801170-26-000223` | 4 | 2026-09-17 | `2026-09-17 17:29:34` | `2026-09-17T21:29:34Z` | `2026-12-15T10:35:09Z` | 5822 | `996a1e98316e728a6bf6e0506c6f3ae2b7e8e3a882c053e2abbb4a0ef033cebb` |
| 1801170 | `0001839066-26-000047` | 4 | 2026-09-18 | `2026-09-18 16:22:45` | `2026-09-18T20:22:45Z` | `2026-12-15T10:35:09Z` | 5219 | `9763db46b346f11fe44929a4592c3531737c79a584c2c15d9d14c261fe665606` |
| 1807794 | `0001628280-26-062039` | 4 | 2026-09-15 | `2026-09-15 16:02:02` | `2026-09-15T20:02:02Z` | `2026-12-15T06:21:02Z` | 12820 | `c8b0d8eefa4f8d1ff752fa62b2d2f29d6ad290e8044c14af8699904af6889bdc` |
| 1807794 | `0001628280-26-062295` | 4 | 2026-09-16 | `2026-09-16 16:53:19` | `2026-09-16T20:53:19Z` | `2026-12-15T10:35:11Z` | 14028 | `1e3c6859eea8cc612bb2916ecebea8962e1858f545ef5b94fa17327bcd3d6e4a` |
| 1818644 | `0001437749-26-030347` | 4 | 2026-09-14 | `2026-09-14 17:03:15` | `2026-09-14T21:03:15Z` | `2026-12-15T06:15:03Z` | 5051 | `03721db31e46640f691a0dfe54f4b44be9c6a9ff4491d43c4cae9cc604f507d5` |
| 1830487 | `0001193125-26-390119` | 4 | 2026-09-14 | `2026-09-14 12:29:42` | `2026-09-14T16:29:42Z` | `2026-12-15T06:15:22Z` | 9145 | `8f91441635ae59f56281f2a4c2a02ca2bbd3867c883518ce45d88b7e6141ae5f` |
| 1830487 | `0001193125-26-391713` | 4 | 2026-09-15 | `2026-09-15 14:15:31` | `2026-09-15T18:15:31Z` | `2026-12-15T06:20:09Z` | 6388 | `64916e00dc98d104fc93f3897de43b9f955a4b293813cb1d20ed85a4086cc718` |
| 1830487 | `0001193125-26-391740` | 4 | 2026-09-15 | `2026-09-15 14:30:18` | `2026-09-15T18:30:18Z` | `2026-12-15T06:21:19Z` | 11269 | `f6bbc7770de85732b01a00a2021f61a673ba92c941e80753e7b508044bfbcd4e` |
| 1830487 | `0001193125-26-392895` | 4 | 2026-09-16 | `2026-09-16 14:07:09` | `2026-09-16T18:07:09Z` | `2026-12-15T10:35:11Z` | 10602 | `af61eefb2c7fc8084974fc1906f9402c3c94dce1c8e260a4e09dff546bdee3bb` |
| 1830487 | `0001193125-26-393860` | 4 | 2026-09-17 | `2026-09-17 09:18:22` | `2026-09-17T13:18:22Z` | `2026-12-15T10:35:12Z` | 8969 | `89ea9fe230b8be8cd844dd205516c9feffbdc90bdb26b9f5a19f6f6445aecd80` |
| 1830487 | `0001193125-26-394103` | 4 | 2026-09-17 | `2026-09-17 13:22:35` | `2026-09-17T17:22:35Z` | `2026-12-15T10:35:12Z` | 10840 | `ee1fcc1db9bed34fd4dfc5372347aa97650f80b6224e4ffe7d151212ed03a974` |
| 1835830 | `0001470831-26-000885` | 4 | 2026-09-14 | `2026-09-14 16:49:23` | `2026-09-14T20:49:23Z` | `2026-12-15T06:14:26Z` | 5144 | `8fa41c18b53192a84d1ad76c5bbaad965b6b0d73e2a028fc419dfe9925d3e45d` |
| 1835830 | `0001470831-26-000890` | 4 | 2026-09-17 | `2026-09-17 18:14:42` | `2026-09-17T22:14:42Z` | `2026-12-15T10:35:13Z` | 8273 | `8291481400ea58cd4d85d0181cc70fed815df529e0d366c4e0a76d3af828bd01` |
| 1835963 | `0001193125-26-390620` | 4 | 2026-09-14 | `2026-09-14 16:21:42` | `2026-09-14T20:21:42Z` | `2026-12-15T06:15:24Z` | 14457 | `65f0ca2465be72c97e70280cff77bd807970d6aa2f06670071cfcbf9f2bf69e8` |
| 1835963 | `0001193125-26-392875` | 4 | 2026-09-16 | `2026-09-16 13:46:01` | `2026-09-16T17:46:01Z` | `2026-12-15T10:35:13Z` | 8511 | `51ce972112febab81013ddfcd5e9fad3fc57a4227d21bdbe5a8cc7cc4bb07ce2` |
| 1840706 | `0001840706-26-000309` | 4 | 2026-09-14 | `2026-09-14 16:01:43` | `2026-09-14T20:01:43Z` | `2026-12-15T06:15:25Z` | 5386 | `33fcbb470883a03069ab4eadf962d6e250cd4c3a0c8da7f8d9236a4e79acd61d` |
| 1840706 | `0001840706-26-000310` | 4 | 2026-09-14 | `2026-09-14 16:01:51` | `2026-09-14T20:01:51Z` | `2026-12-15T06:15:26Z` | 5382 | `9455962bccbc2144791a7ef3698a676d7cdc70bc29b2dfbd8cf36615533156e3` |
| 1840706 | `0001840706-26-000313` | 4 | 2026-09-16 | `2026-09-16 16:01:19` | `2026-09-16T20:01:19Z` | `2026-12-15T10:35:14Z` | 5375 | `099470188afe988a515197b97605c28898a936578702379e2e01a1cc1346b705` |
| 1840706 | `0001840706-26-000314` | 4 | 2026-09-16 | `2026-09-16 16:01:28` | `2026-09-16T20:01:28Z` | `2026-12-15T10:35:15Z` | 5384 | `353b29bc8049428d718bd182cb047b815d1479f1da73cc7bc74830577bb9b10a` |
| 1842731 | `0001976408-26-000837` | 4 | 2026-09-14 | `2026-09-14 09:07:55` | `2026-09-14T13:07:55Z` | `2026-12-15T06:15:28Z` | 6965 | `ae345f06cfe1d690404a420096c2024098ca85c9f34c97ccbb5e45e8db032fa7` |
| 1842731 | `0001976408-26-000849` | 4 | 2026-09-16 | `2026-09-16 06:55:13` | `2026-09-16T10:55:13Z` | `2026-12-15T10:35:15Z` | 6965 | `0ece0826d875284732f3b7041d0fbbacd6c575c3305ecb56f36a83b5b9bf10fe` |
| 1842731 | `0001976408-26-000850` | 4 | 2026-09-16 | `2026-09-16 07:01:18` | `2026-09-16T11:01:18Z` | `2026-12-15T10:35:16Z` | 6965 | `b74fff71ed0975d5bc9550db778e1220b38544a0189cdeb1d4cc0bc609f673d0` |
| 1842731 | `0001976408-26-000852` | 4/A | 2026-09-16 | `2026-09-16 09:07:57` | `2026-09-16T13:07:57Z` | `2026-12-15T10:35:16Z` | 7400 | `11037d3b479ecc1fb6b10d9cb31b40f1f5b42529b9d148eab07edffc10dd1ab5` |
| 1842731 | `0001976408-26-000856` | 4 | 2026-09-18 | `2026-09-18 06:13:59` | `2026-09-18T10:13:59Z` | `2026-12-15T10:35:17Z` | 6965 | `fa7161cbeb4d31ae7dbbb2e809b6e5824377d805be8463265a8f17a5f394b951` |
| 1842827 | `0001104659-26-107486` | 4 | 2026-09-14 | `2026-09-14 16:01:09` | `2026-09-14T20:01:09Z` | `2026-12-15T06:15:28Z` | 8177 | `90f48649b8d204095bcbf4082aef7ce83824d8c8096dced43318bc308e732af3` |
| 1842827 | `0001104659-26-108927` | 4 | 2026-09-18 | `2026-09-18 16:02:33` | `2026-09-18T20:02:33Z` | `2026-12-15T10:35:18Z` | 12156 | `625df479d1fda135e3ec05455b05691a6a1899f4f230e86d88493948847677ac` |
| 1842827 | `0001104659-26-108937` | 4 | 2026-09-18 | `2026-09-18 16:06:51` | `2026-09-18T20:06:51Z` | `2026-12-15T10:35:18Z` | 10018 | `d66ba6e745e1d66c895d36cfe386ba1771fd654c23d69697b83665575adb4074` |
| 1845338 | `0001178913-26-004507` | 4 | 2026-09-15 | `2026-09-15 16:03:07` | `2026-09-15T20:03:07Z` | `2026-12-15T06:21:24Z` | 8871 | `a3859f19f95b68f4cf5d95d4ac58fecb3c5999387a3ed26fc7cd1ec680c1283f` |
| 1862044 | `0001104659-26-107659` | 4 | 2026-09-15 | `2026-09-15 06:02:38` | `2026-09-15T10:02:38Z` | `2026-12-15T06:21:44Z` | 5492 | `1d7a185bb9281d9459064a6c3d44ebc6fd07dc81b0775a1901799d5bd47e302a` |
| 1864843 | `0001510281-26-000298` | 4 | 2026-09-14 | `2026-09-14 09:34:32` | `2026-09-14T13:34:32Z` | `2026-12-15T06:12:59Z` | 6651 | `61fc998a2bcc5118d05fdba5c0d7f8d0ab295ef42ce433d56a227a053f47b079` |
| 1864843 | `0001510281-26-000301` | 4 | 2026-09-15 | `2026-09-15 11:43:33` | `2026-09-15T15:43:33Z` | `2026-12-15T06:19:34Z` | 5068 | `7a6008a676bdf089430777885a68c192a4fb7f974b01d44493774f10f6cc704e` |
| 1864843 | `0001510281-26-000302` | 4 | 2026-09-17 | `2026-09-17 09:59:04` | `2026-09-17T13:59:04Z` | `2026-12-15T10:35:19Z` | 5069 | `2609f03fee33c0445472979e54c2c22432d5d83316db8ec4eae32f29bcaa0c4b` |
| 1866692 | `0001866692-26-000018` | 4 | 2026-09-14 | `2026-09-14 16:59:44` | `2026-09-14T20:59:44Z` | `2026-12-15T06:15:35Z` | 11302 | `caf4e7a9d71c9a2d0328d889fa3c17fb59999d8f83da8fd872ad5b54e50620ba` |
| 1878057 | `0001011438-26-000569` | 4 | 2026-09-14 | `2026-09-14 17:54:59` | `2026-09-14T21:54:59Z` | `2026-12-15T06:15:37Z` | 4516 | `dbe3a60793443f5a016232fc2b60599b0f2a651bfe337cb5391561e27b9c683b` |
| 1889539 | `0001193125-26-390651` | 4 | 2026-09-14 | `2026-09-14 16:30:10` | `2026-09-14T20:30:10Z` | `2026-12-15T06:15:40Z` | 5941 | `81e9a66d70c0e165ecefba2e2654876566852ea03f86b9fb3eb07f514cb1de15` |
| 1889539 | `0001923231-26-000009` | 4 | 2026-09-14 | `2026-09-14 16:33:53` | `2026-09-14T20:33:53Z` | `2026-12-15T06:15:41Z` | 5029 | `ee36ba4720a1c14b0aad5f95b16c37eb63a27d3c57c5dea7195119cefe5d1e3d` |
| 1889539 | `0001193125-26-391947` | 4 | 2026-09-15 | `2026-09-15 16:15:12` | `2026-09-15T20:15:12Z` | `2026-12-15T06:21:51Z` | 5941 | `315940b1823f82fbdad18ccae88f398503fcdb12286374e447a92b681a66b4b9` |
| 1889539 | `0001193125-26-393133` | 4 | 2026-09-16 | `2026-09-16 16:30:29` | `2026-09-16T20:30:29Z` | `2026-12-15T10:35:19Z` | 5941 | `5da105802bf59c396fe9258176db8d158b99be47f8f0e6a1a2561451e4643f5a` |
| 1889539 | `0001193125-26-394389` | 4 | 2026-09-17 | `2026-09-17 16:30:05` | `2026-09-17T20:30:05Z` | `2026-12-15T10:35:20Z` | 5999 | `ef67d27e5fa155e8d49489d18d0646a7b19456a5cfe9347c7b8367a25a863122` |
| 1889539 | `0001193125-26-395554` | 4 | 2026-09-18 | `2026-09-18 16:15:06` | `2026-09-18T20:15:06Z` | `2026-12-15T10:35:21Z` | 5941 | `0a1a422b1717dfedde916a68d2da225dc47be0f64cdf69bf0b705f52ee8202d9` |
| 1897762 | `0001104659-26-107514` | 4 | 2026-09-14 | `2026-09-14 16:30:15` | `2026-09-14T20:30:15Z` | `2026-12-15T06:10:53Z` | 23310 | `5bfcd13289ba7307e19303e7264b533a9387f7f247e3d55a3a1b4fc5896c4abc` |
| 1897762 | `0001104659-26-108585` | 4 | 2026-09-17 | `2026-09-17 16:30:11` | `2026-09-17T20:30:11Z` | `2026-12-15T10:35:22Z` | 23309 | `7b8e57cdfea41c8ef0fb634abc7e3bab9e08fa77d467ed6be26983e6935bdb5b` |
| 1898718 | `0001104659-26-107647` | 4 | 2026-09-15 | `2026-09-15 06:00:46` | `2026-09-15T10:00:46Z` | `2026-12-15T06:17:49Z` | 6699 | `c75cd29547f4d76bcbcc425f390d704eb82d11e7c0235c66da3767aa6b442cf4` |
| 1898718 | `0001104659-26-107655` | 4 | 2026-09-15 | `2026-09-15 06:01:57` | `2026-09-15T10:01:57Z` | `2026-12-15T06:21:54Z` | 5128 | `92f57a37705680b4f1d5fc3ba4a0c769f5cde44d35e784f790c32763d356edac` |
| 1898718 | `0001104659-26-107661` | 4 | 2026-09-15 | `2026-09-15 06:02:55` | `2026-09-15T10:02:55Z` | `2026-12-15T06:20:13Z` | 6804 | `7f2e16d863b2b6a5a4d57a363a626964ebaa36541b359920c9443f8d256cc289` |
| 1898718 | `0001104659-26-107664` | 4 | 2026-09-15 | `2026-09-15 06:04:04` | `2026-09-15T10:04:04Z` | `2026-12-15T06:21:54Z` | 5134 | `347696b357b8fbdb6f32505756424578fcf25133fca78b8f327c0ecd7985b71a` |
| 1898718 | `0001104659-26-107669` | 4 | 2026-09-15 | `2026-09-15 06:05:15` | `2026-09-15T10:05:15Z` | `2026-12-15T06:21:55Z` | 10626 | `1670e8cf6e14daaae4b5bc0d38ced5b18efa2c5fdbd5ee259b5693596a7f4b7f` |
| 1898718 | `0001104659-26-107672` | 4 | 2026-09-15 | `2026-09-15 06:06:13` | `2026-09-15T10:06:13Z` | `2026-12-15T06:20:00Z` | 6844 | `9e92fd06df2aa655974edc0e6b09929488be33ed98db79f7e3fb51fcd37fab04` |
| 1922641 | `0001976408-26-000840` | 4 | 2026-09-14 | `2026-09-14 11:10:41` | `2026-09-14T15:10:41Z` | `2026-12-15T06:15:51Z` | 11796 | `beed3f683d38cfb86d63b6101a29f11d0ae90ac99465fb70cc5ff4f955ee8a04` |
| 1922641 | `0001976408-26-000843` | 4 | 2026-09-15 | `2026-09-15 06:41:47` | `2026-09-15T10:41:47Z` | `2026-12-15T06:22:05Z` | 7260 | `a1f970a6e214c9f39b47648d8b6dbe0d87b3345f9cd3113eead734e448e762c1` |
| 1956166 | `0002028403-26-000017` | 4 | 2026-09-15 | `2026-09-15 09:38:13` | `2026-09-15T13:38:13Z` | `2026-12-15T06:22:15Z` | 5171 | `91b4914d94766461db3ae126f41cf2e8cbdb47e9fb09470a3bd9e83a90bb6004` |
| 1968915 | `0001968915-26-000131` | 4 | 2026-09-14 | `2026-09-14 16:15:46` | `2026-09-14T20:15:46Z` | `2026-12-15T06:13:45Z` | 5249 | `5280d14b93e6c4d6065e421f8037f20ea4ac853b4dda5bc1443273c6233b1df0` |
| 1968915 | `0001968915-26-000132` | 4 | 2026-09-17 | `2026-09-17 16:17:39` | `2026-09-17T20:17:39Z` | `2026-12-15T10:35:22Z` | 5233 | `238d8a37924bdc8fa432fa7b1d1be92c893fd89af208db9eb0c4cee25395689a` |
| 2001184 | `0002014386-26-000014` | 4 | 2026-09-14 | `2026-09-14 18:38:17` | `2026-09-14T22:38:17Z` | `2026-12-15T06:16:03Z` | 9332 | `37edea149fe6bf662bbdd37b69ad74812c4a2a1c8acca1300d3caa12a29eac40` |
| 2001184 | `0002014361-26-000035` | 4 | 2026-09-15 | `2026-09-15 18:00:39` | `2026-09-15T22:00:39Z` | `2026-12-15T06:22:27Z` | 13152 | `aefd9745aa1037df36c6c72e0052a7c711923784f75bcbdaa88057a4bf5edc43` |
| 2001184 | `0002014275-26-000014` | 4 | 2026-09-17 | `2026-09-17 18:01:51` | `2026-09-17T22:01:51Z` | `2026-12-15T10:35:23Z` | 7373 | `03989912ea1dff2dc474d52753b0659a421c9b5786b4a7a87ef120686c02ffb4` |
| 2007855 | `0002050370-26-000006` | 4 | 2026-09-14 | `2026-09-14 17:09:11` | `2026-09-14T21:09:11Z` | `2026-12-15T06:16:11Z` | 9230 | `fee70fbfac2579de572129073b8a722e8e41a0d5457be3336d1adf7cf914d209` |
| 2007855 | `0002050857-26-000016` | 4 | 2026-09-17 | `2026-09-17 16:41:40` | `2026-09-17T20:41:40Z` | `2026-12-15T10:35:23Z` | 18486 | `e6d4de642e4ad13f8d5a82359032675944bd24e5842a35e0c7e173f69f668c7e` |
| 2019505 | `0001213900-26-099471` | 4 | 2026-09-14 | `2026-09-14 08:55:41` | `2026-09-14T12:55:41Z` | `2026-12-15T06:16:14Z` | 5290 | `8e418d81be139951dc6368bdc0b14d7e6d82d41653babf0965708b4f415ba446` |
| 2019505 | `0001213900-26-100128` | 4 | 2026-09-15 | `2026-09-15 16:05:18` | `2026-09-15T20:05:18Z` | `2026-12-15T06:22:32Z` | 5117 | `c82b02c0905a35c773c82c754edb3fd430ac45eb36506a2e75a80327d66be854` |
| 2019505 | `0001213900-26-100590` | 4 | 2026-09-16 | `2026-09-16 17:20:35` | `2026-09-16T21:20:35Z` | `2026-12-15T10:35:24Z` | 5444 | `267c2f292199f924a2d201581beef8ae166f7fbc83349853f3eaea7bcc7414ed` |
| 2019505 | `0001213900-26-100592` | 4 | 2026-09-16 | `2026-09-16 17:21:06` | `2026-09-16T21:21:06Z` | `2026-12-15T10:35:25Z` | 5427 | `1ffb59fb152c3080d3621653703c0329ae8a744c1103b24348fbb00ed741cf46` |
| 2019505 | `0001213900-26-100594` | 4 | 2026-09-16 | `2026-09-16 17:21:37` | `2026-09-16T21:21:37Z` | `2026-12-15T10:35:25Z` | 5295 | `c0baff011fd35ccdac37fe4cf305f04868ba497de695c83312ff701ef14abae3` |
| 2026478 | `0001513030-26-000007` | 4 | 2026-09-14 | `2026-09-14 14:20:51` | `2026-09-14T18:20:51Z` | `2026-12-15T06:13:01Z` | 6220 | `e23fa1d106be49d5c5f99df3036ce7296272f431c8911ebf363cc4c17ce6b0ce` |
| 2026478 | `0001513030-26-000008` | 4 | 2026-09-16 | `2026-09-16 10:23:04` | `2026-09-16T14:23:04Z` | `2026-12-15T10:35:26Z` | 6222 | `ca0f92e98b8f3c4f416aa211cfc5b2bff55a8a4da293dfdfbe539126c5661b02` |
| 2027317 | `0001193125-26-390575` | 4 | 2026-09-14 | `2026-09-14 16:10:05` | `2026-09-14T20:10:05Z` | `2026-12-15T06:12:28Z` | 5400 | `ced166642bcc04c56f72145fe63c8e29d76c20e3aec22e7582f5a95db47205c6` |
| 2027317 | `0001193125-26-391890` | 4 | 2026-09-15 | `2026-09-15 16:05:06` | `2026-09-15T20:05:06Z` | `2026-12-15T06:21:40Z` | 4439 | `068a28c89a36e917dac79e34582355e93d8cfe7dd7c30907e2a23c7d8c93318f` |
| 2027317 | `0001193125-26-391912` | 4 | 2026-09-15 | `2026-09-15 16:10:03` | `2026-09-15T20:10:03Z` | `2026-12-15T06:20:55Z` | 4424 | `aa2d7daa6fcfe0d1f8f67f7c98be5d483d30a87d046c6e69582ba6eea3132c18` |
| 2027317 | `0001193125-26-393072` | 4 | 2026-09-16 | `2026-09-16 16:10:03` | `2026-09-16T20:10:03Z` | `2026-12-15T10:35:26Z` | 5399 | `7ee4741e5ef6b88b107e05439b2776280c8544f13f9f7a9237bd178458c75614` |
| 2063196 | `0001231919-26-001175` | 4 | 2026-09-14 | `2026-09-14 20:05:01` | `2026-09-15T00:05:01Z` | `2026-12-15T06:13:17Z` | 40623 | `c6f5c3882ae0fadf8cd52822f930e70a02a88e30e6a6b2f47977aa4e2e42b792` |
| 2063196 | `0001231919-26-001177` | 4 | 2026-09-14 | `2026-09-14 20:06:12` | `2026-09-15T00:06:12Z` | `2026-12-15T06:13:46Z` | 44965 | `e770b7b36f8e81d24fcde010b3a77ff8d5d4d969ea2a3c3db8013231caed03f1` |
| 2063196 | `0001193125-26-395741` | 4 | 2026-09-18 | `2026-09-18 17:28:03` | `2026-09-18T21:28:03Z` | `2026-12-15T10:35:27Z` | 25442 | `d263edd6d88d7588468f9f04f84fc5f6ceb6004ccbb1db144af595e463e695cf` |
| 2063196 | `0001193125-26-395742` | 4 | 2026-09-18 | `2026-09-18 17:28:08` | `2026-09-18T21:28:08Z` | `2026-12-15T10:35:27Z` | 15088 | `5187091be9c81be6016a4c34437762c50b4301eb4fdf4c461a836567abdeeb1a` |
