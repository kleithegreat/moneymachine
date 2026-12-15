# Wave 16-A · Form 4 selling: hardened parser, Item 408(a) + Form 144 leakage audit, off-peak 150-bundle check

2026-12-15, worker W16-A (Claude Opus 5.5, high). Branch `worktree-w16-form4-item408`. Price-blind, `$0`.
Inputs: [W14 blind audit](2026-12-15-form4-selling-blind-audit.md) (§4, §5, §7),
[Astra Run 2 Phase 2](2026-12-15-astra-p2-form4-selling.md) (§1, §3A) and Astra Run 4
(`audit/context/2026-12-15-astra-run4-free-data.md` on `main`, commit `f39c612a`: the NVIDIA day-92 sale that a
Form 144 reported hours before its Form 4).

**Layout.** §1–§4 are the protocol, frozen and committed together with the parser *before* any judge run on the
September bodies, any Item 408 or Form 144 request, and any October request. Results are appended from §5 on;
the frozen sections are not edited afterwards. **The verdict is in §10.**

## 1. Parser freeze

Changes against the W14 rules (`1ec8732a`), each with a synthetic regression test in `form4_sell_test.ml`
(122 checks, up from 90):

| W14 gap | Fix |
|---|---|
| DXCM: "On June 10, 2026, Mr. X adopted a 10b5-1 Plan" (date before the verb) | When no date follows a plan verb, take the last date in the 100 characters before it, if no sentence ends in between and no sale word sits around it |
| BNTX: adoption date only in `<remarks>` | Remarks naming Rule 10b5-1 positively are read when no footnote dates the plan; they also stand in for the checkbox in `plan_row` |
| LSCC: `02-18-2026` | `MM-DD-YYYY` dates parsed |
| ZIM: net exercise budgeted at the gross option count | An exercise row whose footnote states a net exercise and the shares issued funds at most those shares |
| SPT: `\bgift` matched "Gift Trust" | Gift counts as forced only for "as/by (a) (bona fide) gift", "gifted" or "donee" |

**V2 baseline** (Astra P2 §3B, lines 01–20): V1 (the frozen strong 20-line baseline) minus `S` rows whose own
footnotes match the sell-to-cover / automatic-tax-sale regex (`Form4_sell.is_sell_to_cover`). Remarks never
suppress a sale (Astra: "require transaction-specific linkage before suppressing sales"). The baselines' plan
screen stays checkbox-or-footnote. `Form4_sell.v2`, `switch_v2`, `veto_v2`; `first_trade_fresh` marks a
fresh-plan leg aged 91–96 days.

Frozen file SHA-256 (the git SHA of the freeze commit is recorded in §5, since a commit cannot name itself):

| File | SHA-256 |
|---|---|
| `ingest/ocaml/form4_sell.ml` | `34e5ff56aec48f59b60b44d841ee6302a10958c37742d42058a73afa4a9ccb9f` |
| `ingest/ocaml/form4_sell.mli` | `21073e6ebc9c3a995f77988c92988c4583c4fa42eccb814869120e2ca7d3b6db` |
| `ingest/ocaml/form4_sell_test.ml` | `7e294835d0d96d6e96dc9c18bee5555647e0643c2ee7f21cd97ccf79b1cc01a2` |
| `ingest/ocaml/form4.ml` (unchanged since W14) | `88a97c8908450ed2dc8d5e266d8b7aa184d2049f096e8bfab75999da68481673` |
| `ingest/ocaml/form4.mli` (unchanged) | `b213845a08a581d22bec9d1cd4fb0978673aeada860521e7e52cde0f2868052d` |
| `ingest/ocaml/dune` (unchanged) | `ac55ffd8f14feb5aa011f11cb436a9eb8a62b946c50c37be85075dc39081b780` |

`nix build --builders '' --cores 1 --max-jobs 1 --no-link .#checks.x86_64-linux.ingest-ocaml` passed on these
files before the freeze commit.

**Already seen before the freeze (disclosure).** The 458 September bundle bodies were re-fetched
(`2026-12-15T15:29:54Z`–`15:35:05Z`, `10:29:54`–`10:35:05` EST; 458 × HTTP 200; every body matches its W14 hash;
manifest SHA-256 `129b1f6f0cb14ed7706985f1c32c239cc8d2c384d1833c6bb68a86694abd2018`, identical to W14 §2). To
write the fixes, the footnotes and remarks of the DXCM, BNTX, ZIM, LSCC and SPT filings named in W14 §4 were read.
No judge, baseline or driver was run on any real filing before the freeze.

## 2. Populations and units

- **September (Task 3).** The same 150 W14 bundles (filed `2026-09-14`..`18`), re-judged with the frozen rules.
- **October (Task 4).** `Form4_sell.sample ~n:150 ~first:"20261026" ~last:"20261030"`: the W14 frame and bundle
  definition, unchanged. Daily `form.2026102{6..9}.idx` and `form.20261030.idx` only. Monday's Form 4 / 4/A
  submissions are fetched in full, then each later day in full until 150 frame issuers are fixed (a later day's
  filing cannot precede an earlier day's acceptance), then the rest of the week's Form 4 / 4/A under those 150
  issuer CIKs. `Form4_sell.guard` runs on every loaded body and aborts on any acceptance `>= 2026-11-01`.
- **Leakage unit: the fresh-plan seller episode.** Within a bundle whose structural verdict is an *addition
  against V2* (`s_alert && not v2_alert`), one episode per (economic group, plan adoption date) with
  `Disc_fresh_plan` legs. For each: adoption date `A` (footnote), first fresh-plan transaction date `TX`, the
  earliest acceptance `T4` of a Form 4 in the bundle reporting one of its legs, its fresh-plan dollars.
- Vetoes against V2 are not plan executions and are outside the leakage test; they enter the October gate count.

## 3. Prior-disclosure matching (frozen before any 10-Q, 10-K or Form 144 request)

Sources: EDGAR `full-index/2026/QTR2/` and `QTR3/` `master.idx` (complete quarters, all `< 2026-10-01`), and
daily `daily-index/2026/QTR4/master.202610DD.idx` for `DD <= 30` only. The QTR4 full index and the QTR4
directory listing are never requested (they list filings `>= 2026-11-01`). Bodies come from
`https://www.sec.gov/Archives/edgar/data/…` only. Every disclosure used must have acceptance `< T4` (and so
`< 2026-11-01`).

**Item 408(a).** Candidates: every `10-Q`, `10-K`, `10-Q/A`, `10-K/A`, `10-KT` of the issuer filed after `A` and
on or before `T4`'s date. In each primary document, the Item 408(a) passage (Part II Item 5 / Item 9B, "trading
arrangements") is read. A **match** names the seller (the individual, or the person controlling the reporting
entity) and the adoption (or modification) of a Rule 10b5-1 arrangement on a date within ±7 days of `A`.
- **D**: match accepted before `TX` (00:00 ET); **I**: match accepted at or after `TX` and before `T4`;
- **U**: every candidate read, none matches (including: no candidate filed yet);
- **NA**: issuer files 20-F/40-F/6-K rather than 10-Q/10-K (no Item 408(a) duty), counted as not disclosed;
- **?**: a candidate could not be fetched or read, or the match is ambiguous.

**Form 144.** Candidates: every `144` / `144/A` listed under the issuer CIK (or, if none are listed there, under
the seller's CIK), filed from `TX − 90 days` to `T4`'s date. A **proposed-sale match** names the seller (or its
reporting entity) and gives an approximate sale date within ±7 days of one of the episode's fresh-plan
transaction dates. A **completed-sale match** is any candidate whose "securities sold during the past 3 months"
table lists a sale by the seller dated on one of those transaction dates. Either, accepted before `T4`, makes the
episode **144-leaked**. Lead time = `T4 − acceptance` in hours (both ET). Form 144 dollar fields (aggregate market
value, gross proceeds) are not recorded: only names, share counts and dates.

**Episode leaked** = Item 408 D or I, or 144-leaked. **Bundle leaked** = leaked episodes carry at least half of the
bundle's fresh-plan dollars. **Combined leakage fraction** `L` = leaked bundles / fresh-plan addition bundles.
Also reported: D/N, (D+I)/N, 144/N, U/N, NA/N, ?/N, and the any-episode and all-episodes variants.

## 4. Decision rules (frozen)

- **Leakage kill** (Task 3, pre-registered): `L_sep >= 50%` kills the *undisclosed fresh-plan execution* thesis
  (Astra Side B as novel information).
- **Off-peak gate** (W14 §7 / Astra P2 §3A, unchanged): fewer than **17** of 150 October bundles with a
  *defensible* switch against V2 kills the generalization claim. Defensible has W14's meaning: the filing's own
  text supports the structural decision; rule artifacts are excluded. One reviewer (this worker). Additions and
  vetoes reported separately. Any switch explained only by later-arriving information is an artifact.
- **HOLD** instead of a decision when the unresolved (`?`) episodes or bundles could move `L` across 50%, or the
  defensible count across 17, or when the machinery failed (unparsed filings, missing bodies, guard aborts).
- **Overall**: KILL if any kill fires; else HOLD if any hold fires; else PASS. October leakage `L_oct` is reported
  with the same matching; `L_oct >= 50%` is also a leakage kill.
- Nothing in this audit reads prices, returns, volumes or market capitalization.

---

*Everything below was appended after the freeze commit. The frozen sections above are unchanged.*

## 5. Freeze record, requests and machinery

- **Freeze commit** `f9f915f3f058072d9bc9af227c369e7caa49acdd`, committed `2026-12-15T15:36:46Z` (`10:36:46-05:00` EST).
  The six file hashes in §1 are byte-identical at that commit. The first judge run on real filings (September) was
  at `15:37:31Z` (`10:37:31` EST). The first Item 408 / Form 144 / October request was at `15:37:51Z`
  (`10:37:51` EST).
- **Driver.** A scratch OCaml program that links the frozen `form4.ml` and `form4_sell.ml`, copied from
  `f9f915f3` and checked against the §1 hashes. It is not committed, because it sits outside this worker's owned
  paths. Final `drv.ml` SHA-256 `d7f7f6849652d246e22a37813a210a455dca299301cbee8ca67a54ee69c0aca8`, binary
  `08ca1e267009e64add5c1b18ce41413408a5c804ed09cd50e4fe0d857854286f`. Commands: `judge`, `frame`, and `f144`
  (Form 144 names, share counts and dates). Form 144 matching uses gawk (`match144.awk`
  `91f2e9d28f7f865a211267f42da104286c9b3b01c2451e9a759fbc05fcd386b5`). An earlier build without `f144` produced
  byte-identical judge outputs: `sep.tsv` `ae418c7cf0a5c373de52f4d65020ee06d5a1462c4b7f0030faf524a5cd4b8923`,
  `oct.tsv` `f611001722998d35d31d5e3aa50263d72d720bae99772d319a4a26f9a1995c7d`, `sep.episodes`
  `ae01c52f6e47bf3db9d3e9bc54502896fac2eb1657a619cf92401b2b305f20d2`, `oct.episodes`
  `7d71d6750aecbf32f78b2a5d6419a2f724e1cbbd9ebb514fb699f767e2ac9f38`.
- **Requests.** 2,303 sequential `curl` calls (`fetch.sh`
  `fca7084fa9e777de3b61342953d669a2df163eefa0dce24ec9655e8474ec3fe5`, 0.3 s pause), all to `www.sec.gov`, from
  `15:29:54Z` to `16:08:58Z` (`10:29:54` to `11:08:58` EST). Peak: 2 request starts in one second (limit 4).
  2,302 returned HTTP 200. One returned 403: `form.20261012.idx`, Columbus Day, when EDGAR is closed. The
  `User-Agent` came from `SEC_USER_AGENT` and is not reproduced here.
  - 458 September bodies (§1). 2 quarterly `master.gz` (2026 QTR2 `38c6edd13578c7315914436bd685c52328e09fa580d544de206dd29452901263`, QTR3 `594dcb094721715e0e168d95a710606bc0d4e1c0df5093b6715af960dcef4bd6`;
    "Date Filed" spans exactly `2026-04-01..06-30` and `07-01..09-30`). 22 daily October `form.*.idx`, all dated
    `20261001..20261030`. 1,456 October Form 4 / 4/A bodies. 365 disclosure requests: 319 Form 144 bodies, 23
    10-Q/10-K index pages and 23 primary documents.
  - The QTR4 full index and the QTR4 directory listing were never requested. The latest acceptance among all
    loaded bodies is `2026-10-30 21:37:44` ET. The latest 10-Q used was accepted `2026-10-21 16:01:46` ET.
- **Protected data.** Nothing at or after `2026-11-01` was requested. `data/holdout/` and `~/embargo/` were not
  touched. No price, return, volume or market-cap source was requested; there was no spend. One Form 144's
  "aggregate market value" field was printed once to the terminal while inspecting its XML layout. It was not
  recorded or used. Bodies stay in job scratch (`~/.claude/jobs/07f49669/tmp/`) and are not committed.
- **Machinery faults found and fixed during the audit (none touches the frozen rules):**
  1. Workiva Form 144s prefix every tag (`own:`, `com:`), and the first extractor read them as empty. It was
     fixed before matching was read. All 319 Form 144s now parse, with 0 empty seller fields.
  2. The Item 408 section extractor failed on two 10-Qs. HTFL splits the heading as "Informatio n", and LIND's
     section capture picked up the inline-XBRL hidden facts. Both were read by hand (quoted in §7 and §9).
  3. Surname-only Form 144 matching misses a seller that files as its reporting entity (UHALB's "MVS-029
     Trust"). §3 allows the reporting entity, so that match was made by hand (§9).
  - The §3 fallback ("if none are listed there, under the seller's CIK") never applied: every Form 144 found
    under a seller's CIK was also listed under the issuer.

## 6. September re-judged with the frozen rules (Task 3 base)

Same 150 bundles and 458 filings as W14 (manifest `129b1f6f…2018`); 0 parse failures; all filings pass `guard`;
latest acceptance `2026-09-18 20:46:46` ET.

| Quantity | W14 (frozen `1ec8732a`) | W16 (frozen `f9f915f3`) |
|---|---:|---:|
| Alerts naive / V1 / V2 / structural | 84 / 44 / – / 52 | 84 / 44 / 39 / 55 |
| Labels SIGNAL / MECHANICAL / BELOW | 52 / 48 / 50 | 55 / 45 / 50 |
| Switches vs V0 naive | 32 (32 vetoes) | 29 (29 vetoes) |
| Switches vs V1 | 24 (8 vetoes, 16 additions) | 25 (7 vetoes, 18 additions) |
| Switches vs V2 | 19 by post-hoc `drv v2` | **20 (2 vetoes, 18 additions)** |
| Fresh-plan additions vs V2 with a 91–96 d leg | – | 12 of 18 |
| Bundles with any 91–96 d fresh-plan leg | – | 23 of 150 |

The fixes do what W14 §4 predicted. DXCM and BNTX become additions: DXCM is fresh at 92–97 d ($982,705), and
BNTX at 100–107 d ($19,400,383). ZIM leaves the veto set as a SIGNAL ($676,610 discretionary, only $255,228
exercise-linked). SPT is labelled a seasoned plan (367 d) instead of forced. LSCC's `02-18-2026` is read
(seasoned). KRRO is unchanged (no adoption verb). The V2 vetoes are TFSL and NTSK, as in W14. 20 = W14's
"with DXCM and BNTX read correctly: 20" (19, minus the ZIM artifact, plus DXCM and BNTX).

## 7. September Item 408(a) + Form 144 leakage (Task 3)

Population: the 18 fresh-plan additions against V2, 29 seller episodes. All times are EDGAR acceptance times in
US Eastern (EDT, so UTC = ET + 4 h). Leads are to the first Form 4 reporting the episode (`T4`). "Item 408"
gives the matching 10-Q/10-K. "Form 144" gives the earliest matching notice accepted before `T4`.

| Bundle | Seller (Form 4 name) | Plan adopted | First fresh trade | Fresh-plan $ | Ages (d) | First Form 4, accepted ET | Item 408 | 10-Q/10-K, accepted ET | 408 lead | Form 144, accepted ET | 144 lead | Leaked |
|---|---|---|---|---:|---|---|---|---|---:|---|---:|---|
| SMWB | Offer Or | 2026-06-01 | 2026-09-10 | 2,269,128 | 101,102,105,106,107,108 | `0001976408-26-000837` 2026-09-14 09:07:55 | NA | – | – | `0001976408-26-000808` 2026-09-08 10:44:34 | 142.4 h | yes |
| DXCM | AUGUSTINOS NICHOLAS | 2026-06-10 | 2026-09-14 | 679,769 | 96,97 | `0001093557-26-000179` 2026-09-16 16:26:04 | D | `0001093557-26-000143` 2026-07-30 17:21:16 | 48.0 d | `0001959173-26-006910` 2026-09-14 09:42:36 | 54.7 h | yes |
| DXCM | Sylvain Jereme M | 2026-06-10 | 2026-09-10 | 302,936 | 92 | `0001093557-26-000173` 2026-09-14 16:02:47 | D | `0001093557-26-000143` 2026-07-30 17:21:16 | 45.9 d | `0001950047-26-009273` 2026-09-10 16:05:34 | 96.0 h | yes |
| HNGE | Mecklenburg Gabriel M.I. | 2026-06-12 | 2026-09-11 | 36,224,879 | 91,94 | `0002062781-26-000022` 2026-09-14 16:15:24 | D | `0001628280-26-054327` 2026-08-06 16:14:14 | 39.0 d | `0001950047-26-009348` 2026-09-11 16:30:34 | 71.7 h | yes |
| AMD | Su Lisa T | 2026-06-08 | 2026-09-10 | 48,145,666 | 94 | `0000002488-26-000178` 2026-09-14 16:19:52 | D | `0000002488-26-000123` 2026-08-04 17:40:01 | 40.9 d | `0001950047-26-009300` 2026-09-10 16:42:22 | 95.6 h | yes |
| AMD | Norrod Forrest Eugene | 2026-05-20 | 2026-09-15 | 8,683,156 | 118 | `0000002488-26-000180` 2026-09-17 16:21:30 | D | `0000002488-26-000123` 2026-08-04 17:40:01 | 43.9 d | `0001950047-26-009483` 2026-09-15 16:21:07 | 48.0 h | yes |
| MRNA | Mock James M | 2026-06-09 | 2026-09-10 | 4,685,094 | 93 | `0001682852-26-000174` 2026-09-14 16:25:21 | D | `0001682852-26-000150` 2026-07-31 16:17:41 | 45.0 d | `0001959173-26-006846` 2026-09-10 10:14:44 | 102.2 h | yes |
| MRNA | Hoge Stephen | 2026-06-15 | 2026-09-14 | 11,691,420 | 91,92 | `0001682852-26-000176` 2026-09-16 16:48:33 | D | `0001682852-26-000150` 2026-07-31 16:17:41 | 47.0 d | `0001959173-26-006932` 2026-09-14 14:39:43 | 50.1 h | yes |
| BNTX | Sahin Ugur | 2026-06-03 | 2026-09-11 | 19,400,383 | 100,103,104,105,106,107 | `0002123975-26-000015` 2026-09-14 16:50:41 | NA | – | – | – | – | no |
| AMPL | Skates Spenser | 2026-06-11 | 2026-09-10 | 2,275,611 | 91 | `0001866692-26-000018` 2026-09-14 16:59:44 | D | `0001193125-26-335706` 2026-08-05 18:12:33 | 39.9 d | `0001959173-26-006864` 2026-09-10 16:35:33 | 96.4 h | yes |
| LOGI | Harnett Samantha | 2026-06-12 | 2026-09-11 | 1,648,449 | 91 | `0001475223-26-000004` 2026-09-14 17:17:50 | D | `0001032975-26-000050` 2026-07-29 16:39:34 | 47.0 d | `0001950047-26-009356` 2026-09-11 16:32:26 | 72.8 h | yes |
| DBX | Houston Andrew | 2026-06-11 | 2026-09-10 | 13,439,216 | 91 | `0001807571-26-000011` 2026-09-14 17:25:44 | D | `0001467623-26-000049` 2026-08-07 16:06:33 | 38.1 d | `0001950047-26-009299` 2026-09-10 16:42:07 | 96.7 h | yes |
| DBX | Tennenbaum Ross | 2026-06-11 | 2026-09-10 | 3,416,208 | 91 | `0001807571-26-000011` 2026-09-14 17:24:10 | D | `0001467623-26-000049` 2026-08-07 16:06:33 | 38.1 d | `0001950047-26-009298` 2026-09-10 16:41:57 | 96.7 h | yes |
| DBX | Alkarmi Ashraf | 2026-06-12 | 2026-09-11 | 1,023,454 | 91 | `0002060166-26-000017` 2026-09-15 18:13:07 | D | `0001467623-26-000049` 2026-08-07 16:06:33 | 39.1 d | `0001950047-26-009364` 2026-09-11 16:33:57 | 97.7 h | yes |
| DBX | Schubach Sarah Elizabeth | 2026-06-04 | 2026-09-15 | 74,480 | 103 | `0002075704-26-000034` 2026-09-17 17:04:40 | D | `0001467623-26-000049` 2026-08-07 16:06:33 | 41.0 d | `0001950047-26-009489` 2026-09-15 16:25:34 | 48.7 h | yes |
| EGHT | Burton Andrew F. | 2026-06-12 | 2026-09-11 | 194,241 | 91 | `0001023731-26-000153` 2026-09-14 18:01:17 | D | `0001023731-26-000114` 2026-08-05 16:34:35 | 40.1 d | `0001950047-26-009358` 2026-09-11 16:32:40 | 73.5 h | yes |
| EGHT | Denny Laurence | 2026-06-12 | 2026-09-11 | 17,142 | 91 | `0001023731-26-000153` 2026-09-14 18:03:43 | D | `0001023731-26-000114` 2026-08-05 16:34:35 | 40.1 d | `0001950047-26-009363` 2026-09-11 16:33:39 | 73.5 h | yes |
| RVMD | Kelsey Stephen Michael | 2026-06-12 | 2026-09-11 | 18,724,767 | 91 | `0001462808-26-000007` 2026-09-15 18:00:04 | D | `0001193125-26-335104` 2026-08-05 16:10:41 | 41.1 d | `0001950047-26-009354` 2026-09-11 16:32:07 | 97.5 h | yes |
| RVMD | Mancini Anthony | 2026-06-11 | 2026-09-10 | 3,153,807 | 91 | `0002124509-26-000004` 2026-09-14 18:03:59 | D | `0001193125-26-335104` 2026-08-05 16:10:41 | 40.1 d | `0001950047-26-009296` 2026-09-10 16:39:15 | 97.4 h | yes |
| PACS | Murray Jason Hulse | 2026-05-18 | 2026-09-10 | 886,570 | 115,116,119 | `0002014386-26-000014` 2026-09-14 18:38:17 | D | `0002001184-26-000030` 2026-08-04 16:03:18 | 41.1 d | `0001969223-26-001015` 2026-09-10 16:52:24 | 97.8 h | yes |
| HTFL | Verghese Vikram | 2026-06-04 | 2026-09-11 | 2,982,353 | 99,102,103,105,106 | `0001464521-26-000147` 2026-09-15 19:44:53 | D | `0001464521-26-000131` 2026-08-13 16:11:08 | 33.1 d | `0001959173-26-006799` 2026-09-08 16:11:58 | 171.5 h | yes |
| RYTM | Meeker David P | 2026-06-15 | 2026-09-14 | 5,133,442 | 91 | `0001649904-26-000026` 2026-09-14 19:37:32 | D | `0001628280-26-052533` 2026-08-04 16:05:18 | 41.1 d | `0001950047-26-009442` 2026-09-14 16:49:47 | 2.8 h | yes |
| CLOV | Wai Conrad | 2026-06-08 | 2026-09-15 | 1,416,000 | 99 | `0001971702-26-000017` 2026-09-16 16:27:27 | D | `0001801170-26-000200` 2026-08-07 08:04:39 | 40.3 d | `0001628280-26-062033` 2026-09-15 15:57:45 | 24.5 h | yes |
| SE | Ye Gang | 2026-05-21 | 2026-09-11 | 8,467,637 | 113,116,117,118 | `0001193125-26-391225` 2026-09-15 06:02:00 | NA | – | – | – | – | no |
| SE | Chen Jingye | 2026-06-10 | 2026-09-11 | 12,702,385 | 93,96,97,98 | `0001193125-26-391231` 2026-09-15 06:03:16 | NA | – | – | `0001968582-26-000939` 2026-09-09 16:33:20 | 133.5 h | yes |
| SE | Wang Yanjun | 2026-03-26 | 2026-09-11 | 540,926 | 169,172,173,174 | `0001193125-26-391234` 2026-09-15 06:03:39 | NA | – | – | – | – | no |
| CRDO | Brennan William Joseph | 2026-06-10 | 2026-09-14 | 2,532,209 | 96 | `0001628280-26-062295` 2026-09-16 16:53:19 | D | `0001628280-26-060111` 2026-09-02 16:21:11 | 14.0 d | `0001958244-26-000599` 2026-09-14 18:00:22 | 46.9 h | yes |
| CSTL | MAETZOLD DEREK J | 2026-06-02 | 2026-09-11 | 464,870 | 101 | `0001628280-26-062047` 2026-09-15 16:08:58 | D | `0001628280-26-051052` 2026-07-30 16:09:20 | 47.0 d | `0001958244-26-000593` 2026-09-11 18:53:31 | 93.3 h | yes |
| CSTL | Juvenal Tobin W | 2026-05-28 | 2026-09-14 | 222,621 | 109,110 | `0001628280-26-062255` 2026-09-16 16:20:30 | D | `0001628280-26-051052` 2026-07-30 16:09:20 | 48.0 d | `0001958244-26-000597` 2026-09-14 18:00:03 | 46.3 h | yes |

**Item 408(a) passages behind the D classes** (quoted from the 10-Q/10-K text). Each names the seller and the same
adoption date as the Form 4 footnote:

- AMD: a table lists "Forrest Norrod … Adopt May 20, 2026 … 116,784" and "Lisa Su … Adopt June 8, 2026 … 450,000".
- DXCM: a table lists "Nicholas Augustinos Director Adoption 6/10/2026 8,089" and "Jereme Sylvain … 6/10/2026
  11,571".
- LOGI: "On June 12, 2026, Samantha Harnett … adopted … up to 16,265 shares … The first date that sales of any
  shares are permitted … will be September 11, 2026."
- HTFL: "On June 4, 2026, Vikram Verghese, our Chief Financial Officer, adopted … up to 106,982 shares". This
  10-Q is accepted `2026-08-13 16:11:08`; the section extractor missed the split heading "Informatio n".
- AMPL: "On June 11, 2026, Anne Skates, spouse of our Chief Executive Officer, Spenser Skates, adopted … 535,000
  shares".
- CRDO: the 10-K accepted `2026-06-15` precedes the plan quarter. The Q1 10-Q accepted `2026-09-02 16:21:11`
  says "On June 10, 2026, William J. Brennan … adopted … 440,000 … may be sold between September 14, 2026 and
  September 14, 2027". The first fresh trade was `2026-09-14`.
- HNGE, MRNA (Mock, Hoge), DBX (all four), EGHT (Burton, Denny), RVMD (Kelsey, Mancini), PACS, RYTM, CLOV and CSTL
  (Maetzold, Juvenal) are narrative passages of the form "On ⟨date⟩, ⟨name⟩, our ⟨title⟩, adopted a Rule 10b5-1
  trading arrangement …", each with the footnoted date.
- In 4 of these 24 episodes the week's Form 4 executes the entire disclosed plan quantity: DXCM Augustinos
  (8,089 of 8,089), LOGI Harnett (16,265 of 16,265), EGHT Burton (107,085 of 107,085), RVMD Kelsey (92,531 of
  92,531). Mecklenburg sold 400,000 of the 883,334 disclosed for HNGE.

**Form 144 matches.** Every matched Form 144 names the Form 4 seller or its trust, as checked by hand. All but one
state the same Rule 10b5-1 adoption date as the Form 4 (MRNA Hoge's second notice prints `06/15/2025`; his first
says `06/15/2026`). 15 give the exact share count later reported on the Form 4: Sylvain 3,638, Mancini 15,448,
Tennenbaum 97,558, Houston trust 383,800, Mecklenburg 400,000, Kelsey 92,531, Harnett 16,265, Burton 107,085,
Denny 9,433, Alkarmi 28,800, Meeker 50,000, Norrod 17,261, Schubach 2,025, Mock 34,836 and Skates 185,000. Most
were accepted on the trade date, typically around 16:00–17:00 ET. The Form 4 followed 2.8 h (RYTM) to 171.5 h later; the median
lead is 94.4 h over 26 matched episodes.

**Unmatched episodes (3), all at foreign private issuers:**

- BNTX (Sahin): no Item 408 duty. A Medine GmbH Form 144 (`0002085929-26-000012`, accepted `2026-09-03 08:03:36`,
  858,209 shares, no plan date) gives an approximate sale date 8 days before the first fresh trade. That is one
  day outside §3's ±7 days, so it does not count.
- SE (Ye, Wang): no Item 408 duty. No Form 144 within ±7 days. A NordicSun Ltd notice (`0001969223-26-000887`,
  `2026-08-11`) carries Wang's plan date `03/26/2026` but is 31 days early.

| September summary (18 bundles, 29 episodes) | Bundles | Episodes |
|---|---:|---:|
| Item 408 **D** (disclosed before execution) | 15 | 24 |
| Item 408 **I** (between execution and Form 4) | 0 | 0 |
| Item 408 **U** (applicable, no match) | 0 | 0 |
| Item 408 **NA** (20-F / 6-K filers: SMWB, BNTX, SE) | 3 | 5 |
| Item 408 **?** (unresolved) | 0 | 0 |
| Form 144 before Form 4 | 17 | 26 |
| **Leaked (408 D/I or 144), ≥ 50% of fresh-plan $** | **17 (94.4%)** | 26 |
| Leaked, any episode / all episodes | 17 / 16 | – |

- Item 408 leads to `T4` run from 14.0 d (CRDO) to 48.0 d; every D filing was accepted 11.3 to 45.3 days before the
  first trade. Among the 15 bundles where Item 408 applies, **15 of 15 were disclosed before execution**.
- **`L_sep = 17/18 = 94.4% ≥ 50%`.** Sensitivity: ±8 days (BNTX) gives 18/18; Item 408 alone gives 15/18 =
  83.3%; Form 144 alone gives 17/18. No `?` exists that could cross 50%.

## 8. Off-peak window `2026-10-26..30` (Task 4)

**Frame and sample.** Unique Form 4 / 4/A accessions per day, Mon to Fri: 297 / 341 / 238 / 262 / 318. That is
1,456, all fetched (`15:46:42Z`–`16:04:38Z`, `10:46:42`–`11:04:38` EST); every body matches its fetch-time hash.
The whole week holds only **229** frame issuers (W14's September Monday alone gave 122). Issuer #150 (`1807794`)
is first accepted Thursday `2026-10-29 16:01:18`. Fetching every day in full is a superset of §2's
day-by-day rule, and the sample is mechanical.

- 150 bundles, 315 filings, 0 parse failures. All 1,456 loaded bodies pass `guard`; latest bundle acceptance
  `2026-10-30 19:29:00` ET.
- Manifest of all 1,456 bodies `1c9f3a79f85f8a008f1d1249066ac97b7d27a270e727f56510b74c5144ab4754`; of the 315
  bundle filings `a4d133f71c16f88384fb6b9fe9f4d59b2c55844f1aa8a08940d5a6ad81fa9b84` (`sha256sum` lines, sorted by
  file name). Bodies came to 21,396,438 bytes.

| Quantity (150 bundles) | September (W16 rules) | **October** |
|---|---:|---:|
| Alerts naive / V1 / V2 / structural | 84 / 44 / 39 / 55 | 75 / 35 / 34 / 41 |
| Labels SIGNAL / MECHANICAL / BELOW | 55 / 45 / 50 | 41 / 71 / 38 |
| Switches vs V0 naive (all vetoes) | 29 | 34 |
| Switches vs V1 (vetoes + additions) | 25 (7 + 18) | 16 (5 + 11) |
| **Switches vs V2 (vetoes + additions)** | 20 (2 + 18) | **15 (4 + 11)** |
| V2 switch rate, raw | 13.3% | 10.0% |
| Fresh-plan additions vs V2 with a 91–96 d leg | 12 | **1** (NFLX, 94 d) |
| Bundles with any 91–96 d fresh-plan leg | 23 | 2 |

The fifth V1 switch is SYM, a sell-to-cover veto that V2 absorbs (in September, V2 absorbed AMLX, QUIK, BKSY,
GMRS and MIRM the same way).

**Manual review of all 15 V2 switches** (`drv` detail, every row and footnote):

| # | Bundle | Kind | Filing text | Review |
|---:|---|---|---|---|
| 1 | CART (1579091) | addition | CFO: "Rule 10b5-1 trading plan … adopted on May 8, 2026"; 168 d, $2,750,000. Three other CART sellers are on seasoned plans (316–340 d). | Defensible |
| 2 | HTFL (1464521) | addition | CMO: "option exercise and sale … effected pursuant to a Rule 10b5-1 Trading Plan adopted … on June 16, 2026"; 128 d, $1,316,554 | Defensible. The exercise-and-sell sits under a fresh plan, and the frozen rule classifies the plan first. |
| 3 | PACS (2001184) | addition | CEO, the same May 18, 2026 plan as September; 157–164 d, $4,441,300 | Defensible |
| 4 | NFLX (1065280) | addition | Director: "plan adopted … on 7/24/2026"; 94 d, $1,151,193 | Defensible (the only 91–96 d first trade) |
| 5 | AMPL (1866692) | addition | CEO, spouse's plan of June 11, 2026; 134–139 d, $1,998,762 | Defensible |
| 6 | LIND (1512499) | addition | Director and 10% holder: "occurred automatically pursuant to a Rule 10b5-1 trading plan adopted … on June 17, 2026"; 128–134 d, $12,279,995 | Defensible |
| 7 | VCYT (1384101) | addition | Two directors: plans of May 28 and June 12, 2026; $1,470,073, 59% of group exposure | Defensible |
| 8 | CSTL (1447362) | addition | CCO, plan of May 28, 2026; 151–153 d, $348,358, 20.3% of exposure | Defensible (fraction leg) |
| 9 | FSLY (1517413) | addition | CTO (June 4, 2026) and another officer (May 11, 2026); $1,166,966 | Defensible |
| 10 | UHALB (4457) | addition | 10% holder via trust: "plan adopted on September 21, 2026 by the MVS-029 Trust"; 35–38 d, $4,518,153 | Defensible. Not an officer or director, so the 30-day cooling-off applies and 35 d is lawful; the plan date is read correctly. |
| 11 | CBRS (2021728) | addition | CTO, plan of May 20, 2026; 160 d, $6,947,166 | Defensible |
| 12 | GS (886982) | veto | The CEO's $10,928,695 sale on 10-27 is linked to a 10-23 delivery of performance-award shares. The award footnote says "These shares generally cannot be sold or transferred before October 2027." | **Artifact.** The delivered shares cannot fund the sale, so it is discretionary, and the structural rule would alert if it read the restriction. |
| 13 | STX (1137789) | veto | EVP sold 547 sh the day after 1,237 RSUs vested ($351,411; 34.5% of a small direct line) | Defensible (vesting-linked) |
| 14 | DRD (1023512) | veto | Officers' "pooled sale conducted on October 27, 2026, following the vesting and settlement of Conditional Share Awards" | Defensible |
| 15 | R (85961) | veto | Executive Chair exercised 77,410 options, 42,790 withheld (`F`), and sold 34,614 over 10-26..28, which equals the net shares | Defensible (same-filing exercise-and-sell) |

**October gate: 14 defensible V2 switches of 150 (9.3%): 11 additions and 3 vetoes; 1 artifact (GS).** That is
below 17. Even the 15 raw switches are below 17, so the gate fails before any judgment call. Lookahead: every
plan date, vesting link and holding footnote above sits in the same filing as the sale, and the VCYT `2026-09-24`
leg is reported in a Form 4 accepted inside the week. No explanation depends on later information.

## 9. October Item 408(a) + Form 144 leakage

Population: the 11 fresh-plan additions, 13 episodes. Candidates come from the QTR2/QTR3 master indexes plus the
October daily indexes (`master-oct` built from `form.202610DD.idx`, `DD ≤ 30`). Times are ET (EDT, UTC = ET + 4 h).

| Bundle | Seller (Form 4 name) | Plan adopted | First fresh trade | Fresh-plan $ | Ages (d) | First Form 4, accepted ET | Item 408 | 10-Q/10-K, accepted ET | 408 lead | Form 144, accepted ET | 144 lead | Leaked |
|---|---|---|---|---:|---|---|---|---|---:|---|---:|---|
| CART | Reuter Emily | 2026-05-08 | 2026-10-23 | 2,750,000 | 168 | `0002022050-26-000011` 2026-10-26 08:12:16 | D | `0001579091-26-000042` 2026-08-06 18:07:27 | 80.6 d | `0001921094-26-001112` 2026-10-23 17:22:00 | 62.8 h | yes |
| HTFL | Rogers Campbell | 2026-06-16 | 2026-10-22 | 1,316,554 | 128 | `0001464521-26-000156` 2026-10-26 18:00:17 | D | `0001464521-26-000131` 2026-08-13 16:11:08 | 74.1 d | `0001959173-26-007449` 2026-10-22 10:34:45 | 103.4 h | yes |
| PACS | Murray Jason Hulse | 2026-05-18 | 2026-10-22 | 4,441,300 | 157,158,163,164 | `0002014386-26-000024` 2026-10-26 18:04:46 | D | `0002001184-26-000030` 2026-08-04 16:03:18 | 83.1 d | `0001969223-26-001078` 2026-10-16 16:02:00 | 242.0 h | yes |
| NFLX | SMITH BRADFORD L | 2026-07-24 | 2026-10-26 | 1,151,193 | 94 | `0001193119-26-000003` 2026-10-27 16:20:08 | D | `0001065280-26-000291` 2026-10-21 16:01:46 | 6.0 d | `0001950047-26-010410` 2026-10-26 16:28:15 | 23.9 h | yes |
| AMPL | Skates Spenser | 2026-06-11 | 2026-10-23 | 1,998,762 | 134,137,139 | `0001610717-26-000444` 2026-10-27 16:45:33 | D | `0001193125-26-335706` 2026-08-05 18:12:33 | 82.9 d | `0001959173-26-007477` 2026-10-23 16:11:13 | 96.6 h | yes |
| LIND | Lindblad Sven-Olof | 2026-06-17 | 2026-10-23 | 12,279,995 | 128,131,132,133,134 | `0000897069-26-001872` 2026-10-27 16:53:31 | D | `0001437749-26-025462` 2026-08-03 16:42:54 | 85.0 d | `0001968582-26-001061` 2026-10-16 17:06:32 | 263.8 h | yes |
| VCYT | EASTHAM KARIN | 2026-05-28 | 2026-10-27 | 742,573 | 152 | `0001231845-26-000008` 2026-10-28 16:05:49 | D | `0001384101-26-000044` 2026-07-31 16:11:57 | 89.0 d | `0001950047-26-010439` 2026-10-27 16:30:44 | 23.6 h | yes |
| VCYT | Holstein Jens | 2026-06-12 | 2026-09-24 | 727,500 | 104,137 | `0001819880-26-000006` 2026-10-28 16:05:56 | D | `0001384101-26-000044` 2026-07-31 16:11:57 | 89.0 d | `0001950047-26-009791` 2026-09-24 16:25:13 | 815.7 h | yes |
| CSTL | Juvenal Tobin W | 2026-05-28 | 2026-10-26 | 348,358 | 151,153 | `0001628280-26-067887` 2026-10-28 16:08:47 | D | `0001628280-26-051052` 2026-07-30 16:09:20 | 90.0 d | – | – | yes |
| FSLY | Bergman Artur | 2026-06-04 | 2026-10-26 | 943,620 | 144 | `0001517413-26-000320` 2026-10-28 17:11:07 | D | `0001517413-26-000213` 2026-08-05 16:10:41 | 84.0 d | `0001950047-26-010417` 2026-10-26 16:56:29 | 48.2 h | yes |
| FSLY | Compton Charles Lacey III | 2026-05-11 | 2026-10-26 | 223,346 | 168 | `0001517413-26-000322` 2026-10-28 17:25:53 | D | `0001517413-26-000213` 2026-08-05 16:10:41 | 84.1 d | `0001950047-26-010302` 2026-10-19 16:23:34 | 217.0 h | yes |
| UHALB | SHOEN MARK V | 2026-09-21 | 2026-10-26 | 4,518,153 | 35,36,37,38 | `0001193125-26-436386` 2026-10-28 17:16:47 | U | – | – | `0001949846-26-000620` 2026-10-26 10:36:56 | 54.7 h | yes |
| CBRS | Lie Sean | 2026-05-20 | 2026-10-27 | 6,947,166 | 160 | `0001628280-26-067978` 2026-10-28 18:30:53 | D | `0001628280-26-056357` 2026-08-12 17:15:51 | 77.1 d | `0001950047-26-010438` 2026-10-27 16:30:29 | 26.0 h | yes |

- Item 408 passages: CART ("On May 8, 2026, Emily Reuter, our Chief Financial Officer, adopted … up to 120,000
  shares"); NFLX ("Brad Smith (1) Director Adoption 7/24/2026 … 60,730", Q3 10-Q accepted `2026-10-21 16:01:46`,
  4.3 d before the first trade); LIND ("Sven-Olof Lindblad (Director) Adoption June 17, 2026 … 1,500,000 Sell", read
  by hand); VCYT ("Jens Holstein, Director, adopted a new trading plan on June 12, 2026 (with the first trade … scheduled
  for approximately September 11, 2026)"); CBRS (table: "Sean Lie … Adopted May 20, 2026 1,872,000"); FSLY (table:
  "Artur Bergman Adoption 6/04/2026 … 1,917,993", "Charles Compton Adoption 5/11/2026 … 924,625"). HTFL Rogers ("On
  June 16, 2026, Campbell D.K. Rogers … adopted"), PACS, AMPL and CSTL are the same 10-Qs as in §7.
- UHALB is **U**: no 10-Q/10-K was filed between the 2026-09-21 adoption and `T4`, and a 10% holder who is not an
  officer or director falls outside Item 408(a). Its Form 144 (`0001949846-26-000620`, accepted
  `2026-10-26 10:36:56`) names "MVS-029 Trust", the reporting entity in the Form 4 footnote, with approximate sale
  date `10/26/2026`, 425,196 shares and plan date `09/21/2026`. That is matched by hand under §3.
- CSTL Juvenal has no Form 144 within ±7 days. The nearest (`0001958244-26-000654`, accepted `2026-10-13 08:52:48`,
  approximate sale `10/12/2026`, plan `05/28/2026`) is 14 days early.

| October summary (11 bundles, 13 episodes) | Bundles | Episodes |
|---|---:|---:|
| Item 408 D / I / U / NA / ? | 10 / 0 / 1 / 0 / 0 | 12 / 0 / 1 / 0 / 0 |
| Form 144 before Form 4 | 10 | 12 |
| **Leaked (408 D/I or 144), ≥ 50% of fresh-plan $** | **11 (100%)** | 13 |
| Leaked, any episode / all episodes | 11 / 11 | – |

- Item 408 leads to `T4`: 6.0 d (NFLX) to 90.0 d. Form 144 leads: 23.6 h to 815.7 h, median 79.7 h (12 episodes).
- **`L_oct = 11/11 = 100% ≥ 50%`.** Sensitivity: without the hand match for UHALB, 10/11 = 90.9%.

## 10. Verdict: **KILL**

Three frozen kill conditions fire independently. No HOLD condition applies: there are no `?` episodes, no parse
failures, no missing bodies and no guard aborts.

1. **Leakage kill, September: `L_sep = 17/18 = 94.4%`** against the frozen `≥ 50%` line.
   - Every fresh-plan addition at a 10-Q/10-K filer was disclosed under Item 408(a) before execution (15/15
     bundles, 24/24 episodes). Each disclosure names the person, the adoption date and the plan quantity, 11 to
     45 days before the first trade. Four 10-Qs (LOGI, EGHT, CRDO, CSTL) even print the first permitted sale
     date.
   - Form 144 independently announced 26 of 29 episodes before the Form 4, usually on the trade date with the
     same plan date. In 15 episodes it gave the exact share count, a median 94.4 h before the Form 4. This
     confirms Astra Run 4's NVIDIA observation across a full week.
   - The only bundle that leaked by neither route is a foreign private issuer, BNTX. Even there, its holding
     company filed a Form 144 for 858,209 shares 8 days before the first trade.
2. **Leakage kill, October: `L_oct = 11/11 = 100%`.**
3. **Off-peak gate: 14 defensible V2 switches of 150 (9.3%)**, against the frozen 17 (11.3%). The 15 raw switches
   already fall short. September's pass rested on 91–96-day first trades (12 of 18 additions); in late October
   there is 1.

**What this kills.** It kills Astra Side B as a novel-information signal: "fresh-plan Form 4 execution is
information the market lacks". It also kills the generalization of the Rank 3 gate pass beyond the mid-September
cooling-off peak. As Astra P2 §2 shows, at `d ≥ 90%` prior disclosure a strategy that trades every event needs
270–500 bp gross on the undisclosed remainder, and here that remainder is 0–1 bundles a week.

**What it does not kill.** The structural parser is correct machinery. Its fixes reproduce W14's hand-corrected
counts exactly, and 14 of 15 off-peak switches are defensible. "Fresh plan = discretionary" was never tested
against returns. A different hypothesis would read the earlier disclosures directly: Item 408 at the 10-Q, or
Form 144 on the trade date. That is a new claim with its own frozen test and is not evaluated here.

## 11. Limitations

- **One reviewer.** Matching and defensibility were judged by this worker alone, with no second blind reviewer.
  Every match quoted above can be checked from the accession numbers given.
- **Boundaries of the ±7-day Form 144 window:** BNTX misses by 1 day; LIND (7 d) and PACS (6 d) are inside.
  Neither leakage verdict moves under ±6 or ±8 days (September 17–18 of 18; October 11 of 11, because LIND and
  CSTL are Item 408 D either way).
- **Item 408 reading** is semi-manual. Two sections were read entirely by hand (HTFL, LIND). Foreign private
  issuers are NA, and NA counts against leakage.
- **The leak measure is disclosure, not price.** Whether markets react to Item 408 or Form 144 was not tested, by
  design.
- **The October frame needed Monday to Thursday** to reach 150 issuers. The bundles are issuer-weeks as before,
  but later-frame issuers have fewer days of their own week before Friday's cut.
