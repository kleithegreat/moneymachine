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
