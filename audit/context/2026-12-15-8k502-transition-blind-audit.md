# Rank 1 · 8-K Item 5.02 management-transition economics: price-blind Gate 1 and 48-hour kill test

2026-12-15, worker W15 (Claude Opus 5.5). Spec: GPT-6.3 Astra Run 3, Rank 1
([Run 3](2026-12-15-astra-run3-nonkalshi.md), "1. Management-transition economics — select first"). Base revision
`f75d5847`. This file has two parts. Part A is the pre-registration, committed before any 2026 filing body was
requested. Part B (appended later, Part A untouched) holds the results and the verdict.

## Part A · Frozen pre-registration

Frozen `2026-12-15T10:50:19Z` (`2026-12-15T05:50:19-05:00` EST). No 2026 filing body, exhibit or proxy had been
requested at that point. The only 2026 inputs read were the manifest rows (accession, CIK, dates, item codes).

### A1. Inputs and blindness

- Manifest zip `astra-run3-blind-edgar-index.zip`, SHA-256
  `e35d7a36c62c09ca0910bf30e4e6cdd37bd0b1bec7fda48f7b1dcfc5118a7ec5` (matches Run 3). Member hashes:

  | member | rows | accessions | CIKs | SHA-256 |
  |---|---:|---:|---:|---|
  | `2025/04-01-5.02.tsv` | 2,809 | 2,809 | 2,137 | `cb0ae2234fe0ea23b3cc53d92d4664878bc44b604d96bd80b3a69b88ee3b43ac` |
  | `2025/07-01-5.02.tsv` | 2,334 | 2,334 | 1,789 | `b03a4077be022b53a1995699e5bf97f2283444f2a7ff3a9e009c873d9c04db2f` |
  | `2026/04-01-5.02.tsv` | 2,780 | 2,780 | 2,125 | `2649f8b752ce8680405bea4dfa6fd4cee3dc95ab8a0b9ff81cabc6ef8e2277a2` |
  | `2026/07-01-5.02.tsv` | 2,272 | 2,272 | 1,760 | `8bdc7b7ca6b3e8d44fd57a1433449db404c687e07b6361a17545e8875b9b4bdd` |
  | `2025/context-only.tsv` | 59,890 | | | `14bad383b3e7869feda919652dc66bf19d13b79ba43fbf99d1bb2b3666fb8a2c` |
  | `2026/context-only.tsv` | 58,005 | | | `8ed93c9638168b1bb8d019a4d1e28cad6284acd7066483ed3e421f02224e54a0` |

  All 5.02 rows are form `8-K`, none carry Item 2.02. Latest 2026 manifest acceptance is `2026-09-28T21:28:03Z`;
  latest context row is `2026-09-30`.
- Requests go only to `https://www.sec.gov/Archives/` with the `SEC_USER_AGENT` from `.keys.env` (kept in a 0600
  curl config in job scratch, never printed or committed). One serial curl at `--rate 3/s` per stream; aggregate
  stays below 4 req/s.
- No prices, returns, volumes, market values or quote feeds. Text is masked before any rule reads it: per-share
  dollar amounts, "closing/exercise/market … price … $x" phrases and "market value … $x" phrases become
  placeholders. Contractual salary, bonus and severance amounts and share counts are kept.
- The aggregate step aborts the verdict if any loaded filing has manifest filed/accepted date, header
  `FILED AS OF DATE` or header `ACCEPTANCE-DATETIME` on or after `2026-11-01`. Proxies are only those listed in
  the pre-`2026-11-01` context manifest and filed strictly before the 8-K.
- `data/holdout/` and `~/embargo/` are not accessed. Filing bodies stay in job scratch and are never committed.

### A2. Development (2025 only)

Development sample: the first 150 accessions of each 2025 window ordered by `sha256(accession)`, 300 in all
(list SHA-256 `935ba4ec34e50a4591138b5ea20409cf21aedae099c50ec55ddd4909ec94a4ea`), fetched `10:27:35Z`-`10:34Z`,
plus 79 prior DEF 14A primary documents for the 82 retained executive departures. Rules were iterated by reading
masked Item 5.02 text against the labels. Dev results with the frozen code (classification SHA-256
`c6ac42002da10e8362d58251ddf3bdee58c03764d1ca57407bb00902084d2dbd`): 290 issuers, 195 retained; 197 retained events,
of which 77 executive departures, 38 executive appointments, 61 board-only, 21 material comp; 73 (37.1%)
reclassified, 59 of them executive departures; 0 blindness violations.

### A3. Frozen code

Scratch directory `frozen/` (read-only copies):

| file | SHA-256 |
|---|---|
| `transition.ml` (OCaml, 804 lines: extractor, both classifiers, dedup, N_eff) | `6aeb566bf06a158209d0d00dbed9dcebf50059d918e70384d7c6e3701af42bfb` |
| `transition` (binary, `ocamlfind ocamlopt -package re,str`, dev-shell OCaml 5.4.1) | `62c99d3197dd561583435e85c5b330c99a1dbe56dae1b3d43793bf4f1f90bf1c` |
| `fetch.sh` (rate-limited curl list fetcher, sec.gov hosts only) | `92e6e468790b6b970f788309957edd62b190819a644a53d7378b30eb33adb80b` |
| `proxy.sh` (latest prior DEF 14A per CIK from the context manifest, index.json, largest `.htm`) | `cbc6f7988d23238f879e43d5e6aa20a11d623b11e93cb87359b229dff030b2c3` |

What the code does, in order:

1. **Listing and universe.** Exclude multi-registrant accessions, SIC 6770 (blank check/SPAC), funds (SIC 6221,
   6722, 6726, blank SIC, or "fund"/"ETF" in the name), issuers whose inline-XBRL cover page names no NYSE, Nasdaq,
   NYSE American, NYSE Arca or Cboe listing (OTC, unlisted, ambiguous), and issuers with no common/ordinary/ADS
   12(b) title.
2. **Section and noise.** Take the Item 5.02 text of the 8-K body. Exclude: no 5.02 section; Item 2.01/5.01
   filings whose 5.02 text cites a merger, acquisition, business combination, effective time or change of control
   (`mna_closing`); filings whose every departure/appointment sentence cites a previous announcement and that add no
   material compensation (`previously_announced`); comp-only text without material terms, such as stockholder plan
   approvals, annual grants, ESPPs (`routine_comp`); no event.
3. **Classes.** `EXEC_DEP` (a departure sentence names CEO, CFO, President, COO, Chair or another executive
   officer), `EXEC_APP` (appointment only), `BOARD` (director-only changes), `COMP` (material employment,
   severance, change-in-control, retention, separation or one-time awards).
4. **Baseline** (`baseline`, about 20 lines). Role, departure vs appointment, interim language, stated reason
   (cause, disagreement, death, retirement, personal, other opportunity), notice period from the 8-K's event date to
   the stated effective date. Output: direction −1/0/+1 and magnitude 1 (minor) or 2 (material).
5. **Structural challenger** (`structural`). Termination category (for cause −3; without cause, good reason or
   "treated as" −2; mutual/negotiated −1), positive disagreement −2, new separation pay beyond existing entitlement
   −1 (new separation/transition agreement, not described as under an existing agreement, and either enhancement
   language or no entitlement for that surname in the prior DEF 14A's termination-payments section), accelerated
   vesting on a voluntary exit −1, transition-service obligation +1, permanent same-role successor named +1,
   interim or search without a permanent successor −1, retirement with ≥ 90 days' notice +1, death −1. Direction is
   the sign; magnitude 2 when |score| ≥ 2 for a senior role or |score| ≥ 3. `COMP` is magnitude 2 when it creates
   new separation, acceleration or entitlement terms. Text inputs: the 5.02 section, separation-type EX-10
   exhibits in the same accession (first 20,000 characters), and the prior DEF 14A.
6. **Reclassification.** Direction differs, or magnitude differs with one side material.
7. **Collapse.** Retained events across both 2026 windows sorted by acceptance time; per CIK keep the earliest
   and drop any later event filed within 90 days of the last kept one.
8. **N_eff.** Run 3's formula with coefficients (0.18, 0.01, 0.04, 0.003, 0.05) on issuer, decision day
   (acceptance at or after 16:00 ET rolls to the next weekday; holidays ignored), sector-day (SIC mapped to the
   11 SPDR sectors), week, and batch (same acceptance second and identical 5.02 text). Also reported with doubled
   coefficients.

### A4. Validation plan and kill rules

- **Universe:** fetch every accession in both 2026 manifests (5,052), plus the latest prior DEF 14A for every
  retained executive departure. No sampling for criteria 1, 2 and 4.
- **Kill unless all four pass, in each window separately:**
  1. ≥ 850 scoreable distinct issuers (retained after step 7, all four classes, as Astra lists them). I will also
     report the executive-only subset; it does not change the verdict.
  2. ≥ 15% of retained events reclassified (step 6).
  3. ≥ 90% agreement on an independent manual review of 100 records: the first 50 accessions of each 2026 window
     by `sha256(accession)`, drawn from all manifest rows, excluded ones included (list SHA-256
     `a1fe14f6ef447ee6c6206d4a8f3d5d693341394602cc0de8aac45910d3bf2221`). I label each record from the masked
     8-K, EX-10 and proxy text before looking at the classifier's output. A record agrees when the retain/exclude
     decision matches and, if both retain, the class and the structural direction match. I also report
     baseline-direction agreement and how often a structural reclassification looks right on reading.
  4. N_eff ≥ 450 on the retained events, with the measured cluster counts.
- The price-blind pass would show feasibility and structural differentiation only, not profitability.

## Part B · Results and verdict (appended after validation)

Appended `2026-12-15T11:40Z` (`06:40` EST). The freeze commit is `1269d09a` (`2026-12-15T05:51:46-05:00`).

**Verdict: KILL.** Criterion 3 fails by a wide margin: the frozen classifier agrees with an independent manual
reading of 62 of 100 records (90 required). Criteria 1, 2 and 4 pass on their frozen definitions. On the
records the structural rule reclassified, it matched the manual reading no more often than the 20-line baseline
did (13 vs 13 of 26), so the sample gives no evidence of structural headroom. The density is real: about 1,000+
listed issuers per 90 days file a non-routine Item 5.02. Turning those filings into reliable economic labels is
what failed.

| criterion (each window) | threshold | Apr 1–Jun 29 2026 | Jul 1–Sep 28 2026 | result |
|---|---|---:|---:|---|
| 1. scoreable distinct issuers | ≥ 850 | 1,351 | 1,052 | pass |
| 2. reclassified vs baseline | ≥ 15% | 35.4% (478/1,351) | 36.6% (385/1,052) | pass (mechanical; see B3) |
| 3. manual agreement, 100 records | ≥ 90% | 31/50 | 31/50 | **fail: 62/100** |
| 4. planning N_eff | ≥ 450 | 815.4 | 701.2 | pass |

### B1. Execution and blindness

- 2026 bodies: all 5,052 manifest accessions (list SHA-256
  `aa3a0a352c23c04d38a61dae29acb947609c129a17f10cf1cc34ffc5c6a2e3d1`), fetched `10:51:59Z`–`11:20:49Z`
  (`05:51:59`–`06:20:49` EST), about 1.4 GB transferred, 3.0 GB on disk. 5 transient 502/504 responses were
  retried successfully. Fetching used three serial streams of the frozen fetcher with only the rate changed from
  `3/s` to `78/m` each (3.9 req/s aggregate), so the classifier itself was untouched.
- Prior proxies: 1,357 retained executive departures needed one (SHA-256
  `417cc2d2e755585e857366da1ebfc1bfcd68298913efbf4498da34925f40e184`). 1,274 matched a DEF 14A in the context
  manifest filed before the 8-K. The latest was filed `2026-09-10`. 2,120 requests (index.json plus primary
  `.htm`), `11:22:03Z`–`11:37:55Z`, all HTTP 200. Map SHA-256
  `9ef6818dae6d462ac01f9d7c0b1da30408f88d23530e41d724512e023747b2fe`.
- `blind_violations 0`: every manifest date, header `FILED AS OF DATE` and `ACCEPTANCE-DATETIME` is before
  `2026-11-01`. No prices, returns, volumes, market values or quote feeds were requested. Per-share prices in text
  were masked. `data/holdout/` and `~/embargo/` were not touched. Bodies and code stay in job scratch.
- Outputs (scratch, not committed): final classification `fin26.cls`
  `eb15a3860d703c7b2d4deda032b95604b9d1f170bb21baa722c9074d12728d16`, aggregate `agg26.txt`
  `fa67fdb463889180bf9d6ee430ec409a4b630cc81c49ae2f4f933e66550ceabe`, comparison `compare.tsv`
  `6bbbcc8d60107a68877f1314858b05a6dc92e118996acac3da060b3b5386c7ec`.
- Timing caveat: the "Hours 0–48" protocol ran as one sitting of about 80 minutes from development fetch to
  verdict. Dev and validation stayed separate, and the freeze was committed before any 2026 body was requested.

### B2. Universe funnel (rows / distinct CIKs)

| step | Apr–Jun | Jul–Sep |
|---|---:|---:|
| manifest | 2,780 / 2,125 | 2,272 / 1,760 |
| not exchange-listed or no 12(b) table | 280 / 214 | 281 / 217 |
| SPAC / blank check | 93 / 88 | 77 / 69 |
| fund (incl. BDCs, blank SIC) | 49 / 48 | 72 / 67 |
| no common 12(b) title | 10 / 8 | 11 / 11 |
| merger/de-SPAC closing (2.01/5.01) | 86 / 86 | 71 / 71 |
| routine comp (plan approvals, annual awards) | 463 / 454 | 109 / 107 |
| previously announced only | 11 / 10 | 3 / 3 |
| no event / no 5.02 section | 54 / 53 | 50 / 48 |
| **retained** | 1,734 / 1,351 | 1,598 / 1,247 |
| kept after 90-day issuer collapse | **1,351** | **1,052** (195 collapsed into Apr–Jun events) |

Retained classes, Apr / Jul: executive departures 548 / 421, executive appointments 253 / 194, board-only
422 / 346, material comp 128 / 91. Reclassification comes entirely from departures (408/548, 338/421) and comp
(70/128, 47/91). The two classifiers are identical by construction for appointments and board changes.

Sensitivities (they do not change the frozen result for criteria 1 and 4, but they show how thin the margin is):

- Executive transitions only (no board-only or comp events): 801 and 615 issuers, **below 850 in both windows**.
  N_eff 575.1 / 472.9.
- Events where the structural rule assigns a direction: 620 and 467 issuers, N_eff 474.8 / **380.2**.
- Doubled residual correlations: N_eff 583.9 / 525.9 on all scoreable; 448.6 / 384.2 executive-only.
- Measured cluster counts k (issuer, day, sector-day, week, batch): Apr (0, 22.19, 3.18, 102.53, 0), Jul
  (0, 16.72, 2.43, 78.57, 0). Run 3 assumed (0, 16, 3, 30, 0); the week term is about 3× larger than assumed.
  Holidays were ignored in the day mapping, and sector comes from a coarse SIC→SPDR map.

### B3. Manual review (criterion 3)

The 100 records are the first 50 per window by `sha256(accession)`, taken from all manifest rows (list hash in
A4). I read the masked Item 5.02 text, cover page, the relevant EX-10/EX-99 sentences and, for 4 records, the raw
8-K text. I labelled retain/exclude, class and structural direction, and saved the labels (`manual_labels.tsv`,
SHA-256 `a3436ec491200d70cf5adced84a5a9b9e574fb282892f53ce60d42cc77a2a134`) at `11:27:05Z`. I opened the
classifier's per-record output only after that. A pre-proxy classification file existed from `11:21Z`, and I
used it only to list proxy needs.

| measure | result |
|---|---:|
| full record agreement (frozen definition) | **62/100** (Apr 31/50, Jul 31/50) |
| retain/exclude decision | 90/100 (7 missed retains, 3 false retains) |
| retain + class (ignoring direction) | 77/100 |
| retain + structural direction (ignoring class) | 67/100 |
| class, when both retain | 48/61 |
| structural direction, when both retain | 38/61 |
| baseline direction, when both retain | 38/61 |
| reclassified records: manual matches structural / baseline / neither | 13 / 13 / 6 (of 26) |
| records I read as directional (±1) where the structural rule agrees | 10/21 |

The 38 disagreements fall into three groups:

- **Extraction and noise errors (10).** Middle initials such as "George L. Nash, Jr." most likely split
  sentences, so director appointments lost their role and fell to `routine_comp` (Huron, Granite). The departure
  vocabulary missed "will not be seeking or accepting reelection" (Sunshine, `no_event`).
  Facts that sit only in EX-99 left an empty 5.02 section (Cincinnati Financial), and one section came back empty
  (USCB). Going the other way, annual-meeting plan approvals and LTIP payouts were kept as events when
  boilerplate mentioned officers or directors (PACCAR, PVH, Ally). Real one-off comp (GameSquare acceleration,
  Beam bonus awards) was dropped as routine.
- **Class errors (13).** Comp and severance amendments were read as departures because of "termination" language
  (Heron, Perrigo). Severance agreements and salary-in-stock programs were read as appointments (Luxfer, Imunon).
  Internal promotions and reshuffles were read as departures (L.B. Foster, HF Sinclair, CDT, ZipRecruiter,
  Resources Connection). A for-cause termination was routed to COMP (Red Cat CRO). An investor-imposed CEO change
  was read as an appointment (Aterian).
- **Direction disagreements (15).** Some are clear misses: an abrupt EVP exit for another job scored neutral
  (Rimini, Tractor Supply, Arch); a company-terminated CFO scored neutral (XCF); a death with no replacement
  scored neutral (HeartSciences). About nine are judgement calls where a second reviewer could side with the rule:
  non-executive designations scored +1 (Fastly PAO, GBank temporary PFO, Swarmer), and mixed transitions such as
  Danaher, Energy Transfer, Coinbase and Kiniksa. Crediting all of them still gives about 71/100.

The direction labels come from one reviewer and are partly subjective. A second blind reviewer would tighten the
estimate but cannot plausibly move 62 to 90: the 23 extraction and class errors alone cap agreement at 77.

### B4. What this does and does not show

- **Failed machinery or evidence against the hypothesis?** Mostly failed machinery. The density gate (criterion 1)
  and the clustering gate (criterion 4) say there are enough events. Criterion 3 says a frozen deterministic
  extractor cannot yet label them reliably. On the 26 sampled records where the structural rule disagreed with the
  baseline, the rule was right as often as the baseline, so "structural headroom" is **inconclusive, leaning
  against**. Criterion 2's 35–37% reclassification rate is mechanical: the two rules weigh notice, interim cover and
  transition service differently. It is not evidence that the structural reading is more correct.
- **Thin-margin warning for any successor.** Most of the density comes from board-only and comp events, where the
  two classifiers do not differ at all. The economically relevant slice (executive transitions where the structural
  rule takes a view) is 620 / 467 issuers with N_eff 475 / 380, below the 850 and 450 bars. A better extractor
  would not fix that.
- **Unverified.** Coverage of the 83 departures without a matched proxy; whether the masked text leaked any price
  information (none seen in the 100 records); holiday handling in N_eff; SIC→sector mapping accuracy.
- **Cheapest test that could reopen this.** Fix the three mechanical defects (initials-safe sentence splitting,
  EX-99 fallback when the 5.02 text is empty, comp/termination disambiguation). Re-freeze on 2025 data only and
  re-run the manual review on a fresh deterministic 100 from the 2026 windows, using a hash offset not used here.
  Count it as reopening only if agreement reaches ≥ 90% **and** the structural rule beats the baseline on the
  reclassified subset. The executive-only density shortfall would remain.
