# Rank 5 · Blind 60-packet Form 4 kill-test ("independent insider cash commitments")

2026-12-15, worker W13 (Claude Opus 5.5). Rules frozen in commit `6ebba905` at `2026-12-15T05:25:29Z`
(`2026-12-15T00:25:29-05:00` EST), before the first request. EDGAR fetches ran `05:25:53Z` to `05:35:28Z`
(`00:25:53` to `00:35:28` EST). The audit ran at `05:37:38Z` (`00:37:38` EST). Spec: Astra Run 1 Phase 1, Rank 5
([phase 1](2026-12-15-astra-run1-phase1.md), line 70): *"Blind-audit 60 issuer packets before filtering. Reject if ≤3
credible entry/veto changes remain after the strong baseline."*

**Bottom line:**

- **Frozen criterion: not killed, by a margin of one.** The structural rule switched 5 of 60 entry decisions against
  the dumb baseline the task specified. All 5 were vetoes. On manual review 4 hold up, 1 is contestable and 1 further
  veto was probably missed (§4).
- **Recommendation: KILL Rank 5 as a structural-headroom thesis.** This departs from the frozen result, for the
  reason that follows. Three of the 4 defensible switches disappear once the baseline adds two one-line screens: an
  offering-keyword screen and counting each joint filing once. That stronger baseline (V4, §5) leaves 2 switches:
  1 defensible and 1 contestable. That is at or below Astra's ≤3 kill line, and the probable missed veto (TDIC)
  would make it 3, still at the line. V4 was specified after the switch reasons were seen, so it is post-hoc. §7
  gives the cheap test that would overturn the kill.

## 1. Blindness and protected data

- Equity prices or returns were never requested. The only dollar figures are the transaction prices the insiders
  themselves reported on Form 4. No price feeds, quote APIs, return series or market-data vendors were used.
- Every filing was filed `2026-08-13` to `2026-08-19`, and every acceptance timestamp falls in that range. The
  driver aborts on any loaded filing with `FILED AS OF DATE` outside that range or acceptance on or after
  `2026-11-01`. All 724 files loaded passed. No filing dated in `[2026-11-01, 2027-01-31)` was requested.
- `data/holdout/` and `~/embargo/` were not accessed. No spend, no VPN or proxy, no pushes.
- Fetched bodies sit in the job's scratch directory only. They are not committed.

## 2. Method

**Frozen rules** (`ingest/ocaml/form4.ml`, SHA-256 `88a97c8908450ed2dc8d5e266d8b7aa184d2049f096e8bfab75999da68481673`,
unchanged since `6ebba905`). Both rules exclude Rule 10b5-1 rows (the checkbox, or a footnote on the row) and
DRIP/ESPP/401(k) rows. Both enter at **≥ $100,000 or ≥ 3 owners**.

- *Baseline* (`Form4.baseline`, about 20 lines): sum shares × price over every non-derivative `P` row in every
  filing, duplicates included. Count distinct reporting persons on filings with such rows.
- *Structural* (`Form4.judge`):
  1. Union-find economic groups over joint filers, owners named in another filing's ownership text or footnotes,
     and identical (date, shares, price) purchases reported in different filings. Duplicates are collapsed.
  2. Drop purchases whose own footnotes tie them to an offering or purchase agreement, to financing, or to a cluster
     (≥ 3 groups at one exact price on one date).
  3. Net each group's remaining purchases against its open-market sales in the packet.
  4. Zero any group with a derivative offset (puts bought, calls written, or an equity swap).
- *Switch*: the two rules disagree on entry.

**Sample.** The frame is every issuer with a non-derivative `P` row in a Form 4 or 4/A filed on Monday
`2026-08-17`, ordered by earliest such acceptance time. The first 60 issuers are the packets. A packet holds every
Form 4 or 4/A for that issuer filed `2026-08-13` (Thu) to `2026-08-19` (Wed).

The daily `form.*.idx` lists each filing once per associated CIK, so 1,402 rows on 08-17 were 660 accessions.
Listing by the issuer's CIK therefore finds every filing for that issuer. No filtering by size, role or footnote
happened before judging. All 660 day-one filings were fetched to build the frame (65 issuers qualified). Then 64
further filings from the other four days were fetched for the 60 sampled issuers. The frame was recomputed after
those fetches and was identical.

**Requests.** Each request sent `User-Agent: moneymachine-research-probe contact@example.com` and
`Accept-Encoding: identity`, to `https://www.sec.gov/Archives/` paths that robots.txt allows
([Study B](2026-12-15-study-b-terms.md)). Requests were sequential curl calls with a 0.3 s pause. Two streams ran
for part of day one, so the peak was 4 requests in one second (SEC limit: 10).

In total there were 731 requests, all HTTP 200: 5 indexes, 662 day-one fetches and 64 window fetches. Two
accessions were fetched by both streams where they met (`0001814189-26-000004`, `0001899338-26-000008`). The
submission bodies came to 7,305,508 bytes.

The SHA-256 manifest of all 724 bodies has SHA-256 `db86a7abdd97307de6226b68ddff07fdf9ed09bd55ebb85e0ce27a1cab76fb40`. Each manifest line is
`sha256sum` output (`<hash>  <accession>.txt`), and lines are sorted by file name.

**Driver.** The driver is a scratch OCaml program that links the committed `form4.ml`. It is not committed, because
it sits outside this worker's owned paths. Its SHA-256 is
`0635e244d66c3e36ce35c53bcd1e20d429a3bb4ae83e0305542d17ff5f01ea13`. It loads the files, applies the date guard,
calls `Form4.sample ~n:60 ~frame_date:"20260817"`, `Form4.judge` and `Form4.render_tsv`, and computes the variants in
§5.

| Index | Retrieved (UTC) | EST | HTTP | Bytes | SHA-256 |
|---|---|---|---:|---:|---|
| `edgar/daily-index/2026/QTR3/form.20260813.idx` | `2026-12-15T05:25:53Z` | `00:25:53-05:00` | 200 | 1,389,521 | `a082308877c01939422fcda38e959d630cb5e1119414e1d25a14ff3deb2e8ba9` |
| `edgar/daily-index/2026/QTR3/form.20260814.idx` | `2026-12-15T05:25:55Z` | `00:25:55-05:00` | 200 | 2,170,569 | `016f566ebd67005c0554970907890094687b9f97edb785253d961883faf333b3` |
| `edgar/daily-index/2026/QTR3/form.20260817.idx` | `2026-12-15T05:25:59Z` | `00:25:59-05:00` | 200 | 921,613 | `d20950e13bbb60bad423ab854ae39a4dbc7b8f0513cb78f1868573be979f8287` |
| `edgar/daily-index/2026/QTR3/form.20260818.idx` | `2026-12-15T05:26:00Z` | `00:26:00-05:00` | 200 | 1,081,012 | `c13eb949a41c268457a9b32769d37856778fa6d1893583590f538a5bff4990b2` |
| `edgar/daily-index/2026/QTR3/form.20260819.idx` | `2026-12-15T05:26:03Z` | `00:26:03-05:00` | 200 | 861,842 | `3a3bbb3b4a39541428119f2aa47e3f2df9903ab233be40dda8824b2c4ca23e95` |

## 3. Counts

| Quantity | Value |
|---|---:|
| Form 4 or 4/A filings on 08-17 (unique accessions) | 660 |
| … with a non-derivative `P` row | 96 |
| Frame issuers | 65 |
| Packets judged | 60 |
| Filings in the packets (4 / 4/A) | 168 (166 / 2) |
| Parse failures | 0 |
| Baseline entries | 33 |
| Structural entries | 28 |
| **Switches (frozen rule, $100k / 3 owners)** | **5** (5 vetoes, 0 additions) |
| Switches at a $25k / $50k / $250k / $1M dollar threshold (post-freeze sensitivity) | 4 / 6 / 6 / 6 |
| Rank view: issuers leaving the top 20 by dollars | 3 |
| Disagreement rate | 8.3% (vs the 25% in Astra's 55-observation, 0.46σ scenario) |

## 4. Manual review of the switches

Every row and footnote of each switched packet was read (`drv detail`). A switch counts as *defensible* only when the
filing's own text supports the structural reason.

| # | Issuer | Baseline | Structural | Reason (filing text) | Review |
|---:|---|---|---|---|---|
| 1 | EDAP TMS SA (1041934) | enter: $551,000, 8 persons | pass: $0 | Every `P` row (8 officers and directors, 08-14, $4.75) has the footnote: "ordinary shares purchased by the reporting person in connection with an underwritten public offering of American Depositary Shares". | **Defensible veto.** Insiders bought into a bundled issuer offering at the offering price. |
| 2 | Brilliant Earth (1866757) | enter: $38,828, 3 persons | pass: 2 groups | Grossberg (via his revocable trust) and Gerstein (direct) bought on 08-18 and 08-19. Each one's footnote names the other as co-owner of Just Rocks, Inc. | **Contestable.** Separate accounts buying separately; the link is a jointly controlled holding company, not shared cash. Not counted. |
| 3 | Saker Aviation (1128281) | enter: $32,120, 3 persons | pass: 1 group | One 5,500-share purchase by Cedar Creek Partners LLC, filed jointly by Mr. Eriksen, Eriksen Capital Management and Cedar Creek. | **Defensible veto.** Three reporting persons, one purchase. |
| 4 | MDxHealth SA (1872529) | enter: $1,000,000, 2 persons | pass: $0 | "purchased pursuant to securities purchase agreements by and between the Issuer and certain private investment vehicles managed by MVM Partners"; filed jointly by MVM and Mr. Bednarski. | **Defensible veto.** An issuer private placement, not an open-market purchase. |
| 5 | AXIA Energia (1439124) | enter: $153,350, 2 persons | pass: $29,190, 1 group | Director Batista de Lima Filho's $124,160 purchase on 08-17 for one managed account (Maliko) came the same day as $322,396 of sales across six other managed accounts, plus $433,350 of sales on 08-12. What remains is another director's $29,190 purchase by spouse. | **Defensible veto.** A reallocation by a net seller, not a cash commitment. |

**Defensible: 4. Contestable: 1.**

**Probably missed veto, not counted:** TDIC (2041338). The baseline and structural rules both enter. The 4/A
reports a July 7 private placement at $3.75, which was correctly vetoed. It also reports 320,000 Class A shares
bought 08-13 at the same $3.75 "pursuant to a Sale and Purchase Agreement dated August 6, 2026". The
offering regex does not match "Sale and Purchase Agreement", and the counterparty is not named. If it was the issuer
or a placement tranche, this is a fifth defensible veto.

**Other structural effects that did not switch** (they show that the machinery works):

- MLAB: $800,090 of a group's purchases was netted against its own sales. It still enters.
- ENHA, QVCG and CRT: 3 reporting persons each collapsed to 1 group. They still enter on dollars.
- STLN and STIM: covered calls written on 08-13 next to purchases on 08-14 were flagged as derivative offsets.
  The baseline passes them anyway.

**Rule defect found:** the identical-tuple collapse merges different people who bought identical lots at identical
prices. It fired twice in the sample:

- **EDAP:** officers who bought 5,000 or 10,000 shares at $4.75 in the offering. That is the `dup_dollars` of
  $142,500 in its row.
- **ON Holding (ONON):** co-founders Coppetti and Bernhard each reported a direct purchase of 65,000 Class A
  shares at $30.6737 on 08-14, most likely one block split between them. The rule wrongly halved $3.99M to $1.99M
  and counted them as one group.

Neither changed a decision. The EDAP offering veto applies to every row independently, and ONON enters either way.
A fixed version should require an ownership link (joint filing, a named vehicle, or Indirect ownership) as well as
the tuple. Fixing it can only remove structural vetoes, so it cannot raise the switch count above 5.

## 5. Stronger baselines (post-freeze sensitivity)

These variants were run on the same packets and compared with the frozen structural decisions.

| Variant | Switches | Which |
|---|---:|---|
| V1 frozen dumb baseline (the task's) | 5 | EDAP, BRLT, SKAS, MDXH, AXIA (all vetoes) |
| V2 direct-ownership rows only (Astra's "direct non-plan purchases") | 8 | EDAP veto; 7 additions where the structural rule counts indirect purchases (revocable trusts, family vehicles, funds) that V2 drops: ENHA, NRGV, QVCG, KURA, BFLY, CRT, SUJA |
| V3 = V2 + offering screen on the row's footnotes | 7 | the same 7 additions |
| **V4 all ownership + offering screen + each joint filing counted once** | **2** | BRLT (contestable), AXIA (defensible) |

V2 and V3 show that dropping indirect ownership is itself a bad baseline: its seven "switches" are structural wins
over an obviously weak rule. V4 is the strongest 20-line baseline tried. Its offering screen is the same regex the
structural rule uses. Against V4, the structural rule's only defensible switch is linked-sale netting (AXIA).

## 6. Verdict

| Criterion | Defensible switches | Result |
|---|---:|---|
| Frozen (task baseline V1, ≤ 3 kills) | 4 (5 if TDIC counts) | **Not killed** (margin 1) |
| Astra's "strong baseline", taken as V4 | 1 (2 if TDIC counts; 2 or 3 with BRLT) | **KILL** |

Recommendation: **KILL.** Astra's own wording sets the bar "after the strong baseline". The task's dumb baseline
leaves out two one-line screens that any alert would include. Almost all of the measured headroom (bundled-offering
detection and joint-filer collapse) is cheap, not structural. What remains (netting against linked sales) appeared
once in 60 packets, an incidence of about 2%. Astra's 0.46σ / 55-observation scenario needed about 25%.

Evidence class: the evidence argues against the hypothesis at moderate strength. The machinery did not fail: it
parsed every filing, and every flag checked by hand was right except the tuple collapse (§4, two harmless false
merges). One week of
filings is a single sample, so this does not prove the effect absent.

## 7. Limitations and what would overturn this

- **One week, late-August post-earnings windows.** Busy offering seasons or year-end could change the mix.
- **V4 is post-hoc.** It was chosen after seeing which screens would absorb the switches. The frozen primary passes.
- **Keyword flags read only the footnotes a row references.** They missed "Sale and Purchase Agreement" (TDIC).
  Remarks and unreferenced footnotes are ignored.
- **Packet windows are filing dates 08-13 to 08-19.** Sales or purchases filed outside them are not reconciled.
  The 2 amendments were taken as received, without replacing originals.
- **"Defensible" was judged by one reviewer** (this worker) from filing text. No second blind reviewer.
- **Overturn test ($0, about 15 minutes of fetching):** freeze V4 as the baseline, add "sale and purchase agreement"
  to the offering screen, and require an ownership link for the tuple collapse. Then draw a fresh 60-packet frame
  from another pre-`2026-11-01` week (for example a Monday in mid-September 2026). Rank 5 revives only if ≥ 4
  defensible switches remain.

## 8. Packets (frozen rule)

| # | Issuer CIK | Ticker | Baseline $ | Persons | Baseline | Structural $ | Groups | Structural | Switch | Structural deltas |
|---:|---|---|---:|---:|---|---:|---:|---|---|---|
| 1 | 1041934 | EDAP | 551000 | 8 | enter | 0 | 0 | pass | **SWITCH** | 8 reporting persons -> 0 groups with independent cash; duplicate reports collapsed $142500; offering-linked $408500 |
| 2 | 2041338 | TDIC | 3645000 | 1 | enter | 1200000 | 1 | enter |  | offering-linked $2445000 |
| 3 | 1956439 | ENHA | 626040 | 3 | enter | 626040 | 1 | enter |  | 3 reporting persons -> 1 groups with independent cash |
| 4 | 1560258 | ECOR | 49272 | 1 | pass | 49272 | 1 | pass |  |  |
| 5 | 103379 | VFC | 294600 | 1 | enter | 294600 | 1 | enter |  |  |
| 6 | 1715497 | BORR | 8731788 | 2 | enter | 8731788 | 2 | enter |  |  |
| 7 | 1740332 | REZI | 848123 | 3 | enter | 848123 | 3 | enter |  |  |
| 8 | 935419 | RICK | 74437 | 2 | pass | 74437 | 2 | pass |  |  |
| 9 | 1866757 | BRLT | 38828 | 3 | enter | 38828 | 2 | pass | **SWITCH** | 3 reporting persons -> 2 groups with independent cash |
| 10 | 1858985 | ONON | 3987581 | 2 | enter | 1993790 | 1 | enter |  | 2 reporting persons -> 1 groups with independent cash; duplicate reports collapsed $1993790 |
| 11 | 1899123 | BTDR | 447000 | 2 | enter | 447000 | 2 | enter |  |  |
| 12 | 1635077 | ACON | 125670 | 6 | enter | 125670 | 6 | enter |  |  |
| 13 | 843006 | ACCS | 108950 | 3 | enter | 108950 | 3 | enter |  |  |
| 14 | 1828536 | NRGV | 426317 | 1 | enter | 426317 | 1 | enter |  |  |
| 15 | 1799191 | STLN | 78480 | 1 | pass | 0 | 0 | pass |  | 1 reporting persons -> 0 groups with independent cash; derivative offset $78480 |
| 16 | 1227636 | STIM | 44240 | 1 | pass | 0 | 0 | pass |  | 1 reporting persons -> 0 groups with independent cash; derivative offset $44240 |
| 17 | 919567 | RCG | 10750 | 1 | pass | 10750 | 1 | pass |  |  |
| 18 | 1811074 | TPL | 1772 | 1 | pass | 1772 | 1 | pass |  |  |
| 19 | 318833 | TISI | 57300 | 2 | pass | 57300 | 2 | pass |  |  |
| 20 | 1391437 | GRX | 13848 | 1 | pass | 13848 | 1 | pass |  |  |
| 21 | 65433 | MXF | 78202 | 2 | pass | 78202 | 2 | pass |  |  |
| 22 | 1951276 | SRBK | 5052 | 1 | pass | 5052 | 1 | pass |  |  |
| 23 | 1128281 | SKAS | 32120 | 3 | enter | 32120 | 1 | pass | **SWITCH** | 3 reporting persons -> 1 groups with independent cash |
| 24 | 724004 | MLAB | 902411 | 2 | enter | 102321 | 1 | enter |  | 2 reporting persons -> 1 groups with independent cash; netted against same-group sales $800090 |
| 25 | 63296 | MATW | 69180 | 1 | pass | 69180 | 1 | pass |  |  |
| 26 | 1074902 | LCNB | 9875 | 1 | pass | 9875 | 1 | pass |  |  |
| 27 | 1928446 | GRNT | 15000 | 2 | pass | 15000 | 2 | pass |  |  |
| 28 | 1132651 | ATLO | 9986 | 1 | pass | 9986 | 1 | pass |  |  |
| 29 | 842517 | ISBA | 300 | 1 | pass | 300 | 1 | pass |  |  |
| 30 | 849145 | HGBL | 77335 | 2 | pass | 77335 | 2 | pass |  |  |
| 31 | 1521332 | APTV | 199182 | 1 | enter | 199182 | 1 | enter |  |  |
| 32 | 1872529 | MDXH | 1000000 | 2 | enter | 0 | 0 | pass | **SWITCH** | 2 reporting persons -> 0 groups with independent cash; offering-linked $1000000 |
| 33 | 1306830 | CE | 132058 | 2 | enter | 132058 | 2 | enter |  |  |
| 34 | 1631569 | CHCT | 151300 | 1 | enter | 151300 | 1 | enter |  |  |
| 35 | 880266 | AGCO | 100710 | 1 | enter | 100710 | 1 | enter |  |  |
| 36 | 863894 | VERU | 4842 | 1 | pass | 4842 | 1 | pass |  |  |
| 37 | 759944 | CFG | 1116 | 1 | pass | 1116 | 1 | pass |  |  |
| 38 | 1254699 | QVCG | 1371059 | 3 | enter | 1371059 | 1 | enter |  | 3 reporting persons -> 1 groups with independent cash |
| 39 | 1561921 | TELA | 18778 | 1 | pass | 18778 | 1 | pass |  |  |
| 40 | 2057463 | GLIBK | 26000 | 1 | pass | 26000 | 1 | pass |  |  |
| 41 | 1422143 | KURA | 1112000 | 1 | enter | 1112000 | 1 | enter |  |  |
| 42 | 1439124 | AXIA3 | 153350 | 2 | enter | 29190 | 1 | pass | **SWITCH** | 2 reporting persons -> 1 groups with independent cash; netted against same-group sales $124160 |
| 43 | 1822523 | AFCG | 192462 | 3 | enter | 192462 | 2 | enter |  | 3 reporting persons -> 2 groups with independent cash |
| 44 | 1805526 | DFDV | 37830 | 1 | pass | 37830 | 1 | pass |  |  |
| 45 | 2012706 | SUNS | 532405 | 2 | enter | 532405 | 2 | enter |  |  |
| 46 | 1804176 | BFLY | 999510 | 1 | enter | 999510 | 1 | enter |  |  |
| 47 | 1891101 | BRCC | 50964 | 2 | pass | 50964 | 2 | pass |  |  |
| 48 | 1680378 | SNES | 1210 | 1 | pass | 1210 | 1 | pass |  |  |
| 49 | 1070050 | APCX | 23220 | 1 | pass | 23220 | 1 | pass |  |  |
| 50 | 1812477 | KEEL | 296161 | 2 | enter | 296161 | 2 | enter |  |  |
| 51 | 1865200 | ANGX | 2801123 | 3 | enter | 2801123 | 3 | enter |  |  |
| 52 | 1089872 | GAIA | 101786 | 1 | enter | 101786 | 1 | enter |  |  |
| 53 | 1653384 | RWAY | 62632 | 2 | pass | 62632 | 2 | pass |  |  |
| 54 | 881787 | CRT | 392758 | 3 | enter | 392758 | 1 | enter |  | 3 reporting persons -> 1 groups with independent cash |
| 55 | 766011 | CMCL | 492842 | 1 | enter | 492842 | 1 | enter |  |  |
| 56 | 1533615 | XRN | 1300320 | 4 | enter | 1300320 | 4 | enter |  |  |
| 57 | 2079999 | CDNL | 8541274 | 7 | enter | 8541274 | 7 | enter |  |  |
| 58 | 1934114 | SUJA | 2558449 | 1 | enter | 2558449 | 1 | enter |  |  |
| 59 | 1083301 | WULF | 99950 | 1 | pass | 99950 | 1 | pass |  |  |
| 60 | 1940177 | PODC | 86040 | 1 | pass | 86040 | 1 | pass |  |  |

## 9. Filings (168)

Acceptance times are `ACCEPTANCE-DATETIME` from the SEC header, in US Eastern time (EDT in August), converted to
UTC. Fetch times are this worker's request times. Bytes and SHA-256 are for the full-submission `.txt` as received.

| Issuer CIK | Accession | Form | Filed | Accepted (ET) | Accepted (UTC) | Fetched (UTC) | Bytes | SHA-256 |
|---|---|---|---|---|---|---|---:|---|
| 1041934 | `0001829126-26-008920` | 4 | 20260817 | 2026-08-17 06:00:38 | 2026-08-17T10:00:38Z | 2026-12-15T05:26:41Z | 5250 | `23a73a4cdcdfff6d8f1008385a3ef03df9c8269dda16c4cf834854994f2a9ec4` |
| 1041934 | `0001829126-26-008921` | 4 | 20260817 | 2026-08-17 06:01:04 | 2026-08-17T10:01:04Z | 2026-12-15T05:26:42Z | 5234 | `88d8cc4b18c58dd4ebf6fec1c20a4b2073470f2cca84db9a6403593ad8311d57` |
| 1041934 | `0001829126-26-008922` | 4 | 20260817 | 2026-08-17 06:01:30 | 2026-08-17T10:01:30Z | 2026-12-15T05:26:43Z | 5245 | `f9059844edcca62b1638f9cd179e539b6224b0e93734798b6c5d9a0dea7d553c` |
| 1041934 | `0001829126-26-008923` | 4 | 20260817 | 2026-08-17 06:01:57 | 2026-08-17T10:01:57Z | 2026-12-15T05:26:44Z | 5215 | `8eecef88de94f7faa3367566d79292b1ae93e0e4c84f985ccaa6cf52e2b66fcd` |
| 1041934 | `0001829126-26-008924` | 4 | 20260817 | 2026-08-17 06:02:23 | 2026-08-17T10:02:23Z | 2026-12-15T05:26:45Z | 5236 | `5b4ad2eff160a87d2c44a1f977785b46003da9784f910fc8d620c75458459ee6` |
| 1041934 | `0001829126-26-008925` | 4 | 20260817 | 2026-08-17 06:04:20 | 2026-08-17T10:04:20Z | 2026-12-15T05:26:46Z | 5188 | `052845d55f95c73a5d2301c776635c1fd032bdb024743cd3214f6481996c4dcb` |
| 1041934 | `0001829126-26-008926` | 4 | 20260817 | 2026-08-17 06:04:49 | 2026-08-17T10:04:49Z | 2026-12-15T05:26:46Z | 5242 | `57635844ea95fed7da3f53d49ef83bb0bd7ea1668250050ebbae9c021ed0b21e` |
| 1041934 | `0001829126-26-008927` | 4 | 20260817 | 2026-08-17 06:06:26 | 2026-08-17T10:06:26Z | 2026-12-15T05:26:47Z | 5210 | `3640362755b40ca831d881c9f755be066ae932926d87a6717b5f6203b03ff903` |
| 2041338 | `0001493152-26-038578` | 4/A | 20260817 | 2026-08-17 06:03:08 | 2026-08-17T10:03:08Z | 2026-12-15T05:31:06Z | 8759 | `f9d28d75a7e987e0b8459df8c350688fc0230e207d419aa929c53da8d1c96ec4` |
| 1956439 | `0001193125-26-353161` | 4 | 20260817 | 2026-08-17 06:10:39 | 2026-08-17T10:10:39Z | 2026-12-15T05:31:00Z | 9813 | `7e5e622e340e919f8da73ac63268c858111b4986d3f42ce79f0645ade04d91cc` |
| 1956439 | `0001193125-26-354788` | 4 | 20260818 | 2026-08-18 08:55:17 | 2026-08-18T12:55:17Z | 2026-12-15T05:35:17Z | 9813 | `b13eba49790f9a92502b333f6981373488f4611b7bd1bf8f50fee0bcc84cfe92` |
| 1956439 | `0001628280-26-057808` | 4 | 20260818 | 2026-08-18 20:20:05 | 2026-08-19T00:20:05Z | 2026-12-15T05:35:18Z | 7905 | `90a126d2f3638b8dbe06a4d26060fa4afc4b9cb155a2cfe9d8e21376de1e671d` |
| 1560258 | `0001493152-26-038600` | 4 | 20260817 | 2026-08-17 06:19:05 | 2026-08-17T10:19:05Z | 2026-12-15T05:32:10Z | 5657 | `f4138cf57f078fdc5235a04b92ecfcb454d6331347ef906303613606cb921dc9` |
| 103379 | `0000103379-26-000120` | 4 | 20260817 | 2026-08-17 07:02:55 | 2026-08-17T11:02:55Z | 2026-12-15T05:26:30Z | 5092 | `88cbccf222105961af4211650dbf7553d6b341c4f4abc01cf9e373202a648169` |
| 1715497 | `0001628280-26-056531` | 4 | 20260813 | 2026-08-13 10:39:41 | 2026-08-13T14:39:41Z | 2026-12-15T05:34:48Z | 20945 | `01622a7d87a1e8893cb09c1f767f5dae12959ad95e0f257c0fb2c099df111811` |
| 1715497 | `0001628280-26-056533` | 4 | 20260813 | 2026-08-13 10:42:15 | 2026-08-13T14:42:15Z | 2026-12-15T05:34:49Z | 19621 | `c132c364dc928e7f2194f2935c3beafffbf53700f2695397acaadc3bf96a4da6` |
| 1715497 | `0001628280-26-056536` | 4 | 20260813 | 2026-08-13 10:43:04 | 2026-08-13T14:43:04Z | 2026-12-15T05:34:50Z | 20963 | `4807c6c6ec3be1a9306be0ac71e93d3a55cecd04a5533f39e7e97420e24a43de` |
| 1715497 | `0001628280-26-056928` | 4 | 20260814 | 2026-08-14 07:37:51 | 2026-08-14T11:37:51Z | 2026-12-15T05:34:50Z | 5236 | `61f2f4fbe155d0beb63971c3a4a8d202b380408548a6c746dd6fe1e587a11302` |
| 1715497 | `0001628280-26-056941` | 4 | 20260814 | 2026-08-14 08:11:04 | 2026-08-14T12:11:04Z | 2026-12-15T05:34:51Z | 6083 | `56389cd2c3c0a9c76a2b5f35065faab6d50f92c9c168783fc6a11d826bf0687c` |
| 1715497 | `0001628280-26-057216` | 4 | 20260817 | 2026-08-17 07:04:28 | 2026-08-17T11:04:28Z | 2026-12-15T05:33:25Z | 6082 | `9caaec9b3b73a7e38a85f04afcc91e3f02c92e733dba02174b6822ecdb5e5b09` |
| 1740332 | `0001104659-26-097264` | 4 | 20260814 | 2026-08-14 16:35:43 | 2026-08-14T20:35:43Z | 2026-12-15T05:34:52Z | 5507 | `5fef3283664d2559e346e4c4dd59db85a0f559301add97275ee8aceddfec202e` |
| 1740332 | `0001104659-26-097540` | 4 | 20260817 | 2026-08-17 07:21:41 | 2026-08-17T11:21:41Z | 2026-12-15T05:32:28Z | 5311 | `864103cf479623af2490b75f2de8a5200cc16f280037ba86d3abe6d6e1634658` |
| 1740332 | `0002147248-26-000003` | 4 | 20260817 | 2026-08-17 10:22:41 | 2026-08-17T14:22:41Z | 2026-12-15T05:30:54Z | 5260 | `8367f3a4cf6a370205e98e91168c7aeed33e7655c217f97ed8b10d0b95047be9` |
| 1740332 | `0002148580-26-000003` | 4 | 20260818 | 2026-08-18 07:33:44 | 2026-08-18T11:33:44Z | 2026-12-15T05:34:54Z | 5260 | `196627bdbba49ad19017146abfb8d3c21c7bbb91568308da3b5ac12b2d6d3d2f` |
| 935419 | `0001628280-26-056563` | 4 | 20260813 | 2026-08-13 11:22:32 | 2026-08-13T15:22:32Z | 2026-12-15T05:35:28Z | 4658 | `976ac4424736ce856b62c6e2181089ad607116adf24fd59ddec75e242fd150e3` |
| 935419 | `0001628280-26-057220` | 4 | 20260817 | 2026-08-17 07:24:21 | 2026-08-17T11:24:21Z | 2026-12-15T05:26:56Z | 4622 | `67a7d762e7bdfdda2f096c1b0bc7bf38cce7c638ad441487d16b5843df87ec96` |
| 1866757 | `0001628280-26-057223` | 4 | 20260817 | 2026-08-17 07:58:03 | 2026-08-17T11:58:03Z | 2026-12-15T05:33:27Z | 5188 | `c8d0089b040abcdab8cf79fcc62e325c109640486c918dd38b48dfb99328c6d1` |
| 1866757 | `0001628280-26-057934` | 4 | 20260819 | 2026-08-19 16:02:26 | 2026-08-19T20:02:26Z | 2026-12-15T05:35:09Z | 5562 | `bb9e81307d3b68bf43c012937103971c66834efcee77dd6b8a8237e868e1a5d2` |
| 1866757 | `0001628280-26-058094` | 4 | 20260819 | 2026-08-19 19:45:02 | 2026-08-19T23:45:02Z | 2026-12-15T05:35:10Z | 7545 | `e20b91b56559d044ab72546a149e4b80aa966b348159e49580bdecf6e80afea0` |
| 1866757 | `0001628280-26-058095` | 4 | 20260819 | 2026-08-19 19:45:10 | 2026-08-19T23:45:10Z | 2026-12-15T05:35:11Z | 7544 | `88e5cd7d4ab5319304fd23b5e2591cd724ba125dc8155a052641ee568b99ac46` |
| 1858985 | `0001859912-26-000006` | 4 | 20260817 | 2026-08-17 08:23:22 | 2026-08-17T12:23:22Z | 2026-12-15T05:33:34Z | 5298 | `023bdf9af0c6d5eac29957a5aeb6ed0b53e104f653bb000903069103947aab19` |
| 1858985 | `0001859889-26-000006` | 4 | 20260817 | 2026-08-17 08:24:05 | 2026-08-17T12:24:05Z | 2026-12-15T05:33:35Z | 5275 | `615e40217f70b366ec8da3e514c10dc19c3473c9ca55b22d87b63f5a51f5d9aa` |
| 1899123 | `0001213900-26-088668` | 4 | 20260813 | 2026-08-13 06:53:54 | 2026-08-13T10:53:54Z | 2026-12-15T05:35:16Z | 4826 | `3163bbaf38cc4f56d76b29a66c7892020afcef6a733f8afeb4057b3429baecc4` |
| 1899123 | `0001213900-26-090516` | 4 | 20260817 | 2026-08-17 08:26:31 | 2026-08-17T12:26:31Z | 2026-12-15T05:33:07Z | 4831 | `9dc9e114a32b3857d41425f51a724adcb71289a37815d9ec915a5b1d1777fddb` |
| 1635077 | `0001683168-26-006512` | 4 | 20260817 | 2026-08-17 08:30:03 | 2026-08-17T12:30:03Z | 2026-12-15T05:32:56Z | 4938 | `c4d49ffa8ebf31d9572d83284360f3308c8cc0550068149ea260737ceb2cf8f2` |
| 1635077 | `0001683168-26-006513` | 4 | 20260817 | 2026-08-17 08:30:05 | 2026-08-17T12:30:05Z | 2026-12-15T05:32:58Z | 4947 | `b411e8ef232dc538813e918ed0122b69acba4df6d3f2531a5fa7a0b3c902b6dd` |
| 1635077 | `0001683168-26-006514` | 4 | 20260817 | 2026-08-17 08:30:06 | 2026-08-17T12:30:06Z | 2026-12-15T05:29:22Z | 4911 | `45f077edcb458cb4c2f6b6ff1b8ed7142b23331ae991b30b34a722df29a200df` |
| 1635077 | `0001683168-26-006516` | 4 | 20260817 | 2026-08-17 08:30:09 | 2026-08-17T12:30:09Z | 2026-12-15T05:33:00Z | 4910 | `a33bd990e362c4329e5686b726a08b553320500911cc86b35762c57574e28f10` |
| 1635077 | `0001683168-26-006545` | 4 | 20260818 | 2026-08-18 08:30:03 | 2026-08-18T12:30:03Z | 2026-12-15T05:34:45Z | 5023 | `203b5d0b13bc85795ad924459e5f555954220e54172f69b1d64b22a7b433d53d` |
| 1635077 | `0001683168-26-006576` | 4 | 20260819 | 2026-08-19 08:30:04 | 2026-08-19T12:30:04Z | 2026-12-15T05:34:45Z | 5027 | `ace8e34fa0db06844c079c709872bb30d36ee640f5293353d4e3b7e33f78541e` |
| 843006 | `0001683168-26-006515` | 4 | 20260817 | 2026-08-17 08:30:08 | 2026-08-17T12:30:08Z | 2026-12-15T05:29:01Z | 5105 | `b015397deafb205fb32d38c36093ec0f5811a80b2d93039e0d435cfad51c222a` |
| 843006 | `0001683168-26-006517` | 4 | 20260817 | 2026-08-17 08:30:11 | 2026-08-17T12:30:11Z | 2026-12-15T05:28:58Z | 5176 | `fa411eb31c81384f8f6fc40e0a00a75cef12085cdc95dc46cd150331f3d9dc43` |
| 843006 | `0001062993-26-004489` | 4 | 20260818 | 2026-08-18 16:13:07 | 2026-08-18T20:13:07Z | 2026-12-15T05:35:22Z | 6035 | `456de9c94fea79ba7534990a43c486a510662a8d2ad7ee20d5134c22afd783e4` |
| 1828536 | `0001828536-26-000103` | 4 | 20260817 | 2026-08-17 09:57:22 | 2026-08-17T13:57:22Z | 2026-12-15T05:32:06Z | 10902 | `5ad6db4178c2879188b30f9a61bff728b2c2a348aa55423c9cb702700dd13454` |
| 1828536 | `0002063923-26-000004` | 4 | 20260818 | 2026-08-18 09:43:48 | 2026-08-18T13:43:48Z | 2026-12-15T05:35:05Z | 10415 | `32a74619f71bddedc5a7c7c982520089884a689221c7c489c24e7eac93b5a8f6` |
| 1799191 | `0000921895-26-002203` | 4 | 20260817 | 2026-08-17 10:13:13 | 2026-08-17T14:13:13Z | 2026-12-15T05:32:19Z | 7483 | `1db76595f8cee26313bc33bbaa4ee27495bfc090e38707fe1f2d9f1c7038891a` |
| 1227636 | `0000921895-26-002204` | 4 | 20260817 | 2026-08-17 10:13:51 | 2026-08-17T14:13:51Z | 2026-12-15T05:28:29Z | 7867 | `8e549cc9a4267715526f13a8233f03c9e92e5826f4973a0366988c40f9568d8b` |
| 919567 | `0001437749-26-027542` | 4 | 20260813 | 2026-08-13 11:56:13 | 2026-08-13T15:56:13Z | 2026-12-15T05:35:24Z | 5310 | `9e9ba2f5df29a98cd4a35e2c43f0fde0f9126894cb4658aa8cfc034b69563772` |
| 919567 | `0001437749-26-027866` | 4 | 20260814 | 2026-08-14 11:10:53 | 2026-08-14T15:10:53Z | 2026-12-15T05:35:25Z | 5311 | `a77d5f64ec9923f823215214e58a0c396e4e3d95c884096c9615d4f4a25d48e9` |
| 919567 | `0001437749-26-028126` | 4 | 20260817 | 2026-08-17 10:22:23 | 2026-08-17T14:22:23Z | 2026-12-15T05:26:51Z | 5311 | `e9d199c26adf4eb41959052e290eab24939396c49e2f8903e359df6162370bb7` |
| 919567 | `0001437749-26-028287` | 4 | 20260818 | 2026-08-18 11:05:00 | 2026-08-18T15:05:00Z | 2026-12-15T05:35:26Z | 5380 | `6abd1b9bc51c5abfd897b2f53c95d7be052724da8b16b7b8ebaa6741aae85e9b` |
| 919567 | `0001437749-26-028482` | 4 | 20260819 | 2026-08-19 11:14:35 | 2026-08-19T15:14:35Z | 2026-12-15T05:35:28Z | 5417 | `e384ae63f8ccd594fdd5751e64574e7fd1d08aa58396b61074e953a18085ef8a` |
| 1811074 | `0001437749-26-027539` | 4 | 20260813 | 2026-08-13 11:52:59 | 2026-08-13T15:52:59Z | 2026-12-15T05:34:56Z | 5174 | `c08aa77f269fc6f270a75632d0a6c50cf6aab304247cfd95b1cf30b18891955c` |
| 1811074 | `0001437749-26-027889` | 4 | 20260814 | 2026-08-14 11:55:08 | 2026-08-14T15:55:08Z | 2026-12-15T05:34:57Z | 5174 | `9026df15ed8ab89addd0a4eec1e6ee3651fccd655766011f1e086c5ebbb517f1` |
| 1811074 | `0001437749-26-028127` | 4 | 20260817 | 2026-08-17 10:22:29 | 2026-08-17T14:22:29Z | 2026-12-15T05:26:52Z | 5174 | `32e6b64a403f511b42fe650aaa73d3c0d627dd6d3ff87345458cb26311c0c3a6` |
| 1811074 | `0001437749-26-028299` | 4 | 20260818 | 2026-08-18 11:34:50 | 2026-08-18T15:34:50Z | 2026-12-15T05:34:58Z | 5229 | `79b9a0d86231b7620831b5c09ebabf7abd06f5ecc02fc8fcbd0e1f2bd2611f8c` |
| 1811074 | `0001437749-26-028485` | 4 | 20260819 | 2026-08-19 11:29:45 | 2026-08-19T15:29:45Z | 2026-12-15T05:34:59Z | 5229 | `d06b98803bcd13e87004d39d3bc603e6ad96833b4866958a816113ff977da1c5` |
| 318833 | `0002019046-26-000003` | 4 | 20260817 | 2026-08-17 10:26:30 | 2026-08-17T14:26:30Z | 2026-12-15T05:30:35Z | 4525 | `49a58aa074d932ef05ff3662cdc9643e73ae57af693aaf218e22549ee2585531` |
| 318833 | `0001733544-26-000004` | 4 | 20260819 | 2026-08-19 10:10:59 | 2026-08-19T14:10:59Z | 2026-12-15T05:35:21Z | 4565 | `678e2abe42a0b0aec1e29edebca613ce2ffcc3d539d9f891f74a45aa1eafb7b6` |
| 1391437 | `0001510281-26-000266` | 4 | 20260813 | 2026-08-13 12:49:09 | 2026-08-13T16:49:09Z | 2026-12-15T05:34:24Z | 5055 | `d7f6adc7a034902490d0725d82c9e419393c85d0b96daf2d3ad9cdb137de8eac` |
| 1391437 | `0001510281-26-000268` | 4 | 20260817 | 2026-08-17 10:39:48 | 2026-08-17T14:39:48Z | 2026-12-15T05:30:03Z | 5056 | `7e4bcef9fabfc0d5761571e5958a69d7b04490809fb2ec534b3c365383e41440` |
| 65433 | `0001510281-26-000269` | 4 | 20260817 | 2026-08-17 10:41:14 | 2026-08-17T14:41:14Z | 2026-12-15T05:30:22Z | 4918 | `11d31ca99ac99892bd3fed0b74cba2afe1e5dd116e40040a9526d93dbab7b7ec` |
| 65433 | `0002123988-26-000006` | 4 | 20260817 | 2026-08-17 14:30:59 | 2026-08-17T18:30:59Z | 2026-12-15T05:30:21Z | 5978 | `5f927b3e0d00460213847f381f439ea7e5f9631f9a08b235d19dba8224235eb7` |
| 1951276 | `0001437749-26-028128` | 4 | 20260817 | 2026-08-17 10:45:56 | 2026-08-17T14:45:56Z | 2026-12-15T05:31:42Z | 4262 | `b0439c4b8aa8dcd830c8cdc45df06009aba428b9b9c2e02a8cdfad51697e12aa` |
| 1128281 | `0001104659-26-097681` | 4 | 20260817 | 2026-08-17 11:18:53 | 2026-08-17T15:18:53Z | 2026-12-15T05:26:39Z | 10012 | `27c8dcf31fb8266ddfc690de1fe2b94c5c4adb41367def1c940bdae1db311a16` |
| 724004 | `0000724004-26-000083` | 4 | 20260817 | 2026-08-17 11:27:07 | 2026-08-17T15:27:07Z | 2026-12-15T05:29:37Z | 4690 | `b03aa1c03088f0fbed3a319c458dab970d532d11e815adc4f62ed465cbdb07a4` |
| 724004 | `0000724004-26-000084` | 4 | 20260817 | 2026-08-17 11:49:47 | 2026-08-17T15:49:47Z | 2026-12-15T05:30:09Z | 5541 | `77b8e988dafcd487b467921c26892f18f0ea404161534e33c9eb3fd1974c6f18` |
| 724004 | `0000724004-26-000085` | 4 | 20260817 | 2026-08-17 12:18:22 | 2026-08-17T16:18:22Z | 2026-12-15T05:29:19Z | 6083 | `37ea13cf194e4ad8012d4f21cde3f169942734f43cd3b029fa76fe674f14f356` |
| 724004 | `0000724004-26-000086` | 4 | 20260817 | 2026-08-17 17:01:21 | 2026-08-17T21:01:21Z | 2026-12-15T05:29:19Z | 8262 | `bd2025782aa1ad3131d976c18d54f7ce52940891218a3f8822cfaa477eab8405` |
| 724004 | `0000724004-26-000087` | 4 | 20260817 | 2026-08-17 17:30:00 | 2026-08-17T21:30:00Z | 2026-12-15T05:29:38Z | 7121 | `7c4c47ac4703ea9cc2652e7d5043194f64e835b24d5d785120348d81f11b4220` |
| 724004 | `0000724004-26-000088` | 4 | 20260817 | 2026-08-17 17:46:25 | 2026-08-17T21:46:25Z | 2026-12-15T05:30:08Z | 7137 | `20186cd58e66e9f10720266b7086f60b129fa31c1c175bb790d86a9fd38b423a` |
| 724004 | `0000724004-26-000089` | 4 | 20260817 | 2026-08-17 17:55:18 | 2026-08-17T21:55:18Z | 2026-12-15T05:30:07Z | 7227 | `6d77191e3a1b660d1593b0c4cbe3de88f53e0f313c3e428a6cc061bdda58b449` |
| 724004 | `0000724004-26-000090` | 4 | 20260817 | 2026-08-17 19:32:20 | 2026-08-17T23:32:20Z | 2026-12-15T05:30:04Z | 7149 | `fcfdf0da454482bb6fc58a4f462c288fd18074337938695bb0f34add1b7f84b7` |
| 724004 | `0000724004-26-000091` | 4 | 20260817 | 2026-08-17 19:40:52 | 2026-08-17T23:40:52Z | 2026-12-15T05:29:44Z | 7148 | `d24ee22640d257281e44d5881396fcd53a730e70a134a61b36ed59d2117c47e7` |
| 63296 | `0000063296-26-000084` | 4 | 20260817 | 2026-08-17 11:38:55 | 2026-08-17T15:38:55Z | 2026-12-15T05:30:23Z | 4769 | `ee70c2c4f3686dbb05d923e7f54d614377428c499f6528b3e56b90519f22a1ea` |
| 1074902 | `0001437749-26-028149` | 4 | 20260817 | 2026-08-17 12:57:47 | 2026-08-17T16:57:47Z | 2026-12-15T05:27:19Z | 4281 | `ed051614ebc07fe481d372c8de12be7b4a9e3922321bc36668ebc34e6b8f4f84` |
| 1928446 | `0001628280-26-057291` | 4 | 20260817 | 2026-08-17 13:48:09 | 2026-08-17T17:48:09Z | 2026-12-15T05:28:04Z | 4689 | `54b29bee763c340e393aa98d8273f9e4daf8a5b02b5f6f059d3002a62d817260` |
| 1928446 | `0001628280-26-057414` | 4 | 20260817 | 2026-08-17 16:52:02 | 2026-08-17T20:52:02Z | 2026-12-15T05:33:16Z | 4693 | `7b258c59508b309cd6d9fe951f65c39fd48091b525974dc8f4d49eaa72ad83fc` |
| 1132651 | `0001434609-26-000002` | 4 | 20260817 | 2026-08-17 14:43:50 | 2026-08-17T18:43:50Z | 2026-12-15T05:27:46Z | 4411 | `1aa9aa2b6ebcb98b268530b5c31c54f194c1d17d217a3201382caad753e10ec8` |
| 842517 | `0000842517-26-000186` | 4 | 20260817 | 2026-08-17 15:46:20 | 2026-08-17T19:46:20Z | 2026-12-15T05:29:02Z | 4780 | `a01dd0e0bb7a62a2ee120a08ab658e4c222ac0f775f07147a9baef058443ca04` |
| 849145 | `0001193125-26-353994` | 4 | 20260817 | 2026-08-17 16:00:11 | 2026-08-17T20:00:11Z | 2026-12-15T05:28:58Z | 4760 | `0846faec297b6b31ba09358c31f54455393a3b8b27e507e0dc549516c7b62667` |
| 849145 | `0001193125-26-354151` | 4 | 20260817 | 2026-08-17 16:30:08 | 2026-08-17T20:30:08Z | 2026-12-15T05:28:58Z | 4802 | `69f72c9fa2cc82e4d270fe4cd0c2776b6e032ea6a5a138e98c1ba48132de18c6` |
| 1521332 | `0001193125-26-349129` | 4 | 20260813 | 2026-08-13 16:03:25 | 2026-08-13T20:03:25Z | 2026-12-15T05:34:36Z | 5274 | `7c4040dbca2dce94693a578a23beee39eb1d4ceb2801274eb11eea691a4089f1` |
| 1521332 | `0001193125-26-354007` | 4 | 20260817 | 2026-08-17 16:02:23 | 2026-08-17T20:02:23Z | 2026-12-15T05:31:41Z | 5087 | `892f69b686156f281e41405e85561d7682ffa69f2b58fb7c11f26e5fab23c1c6` |
| 1872529 | `0001193125-26-354021` | 4 | 20260817 | 2026-08-17 16:05:06 | 2026-08-17T20:05:06Z | 2026-12-15T05:33:17Z | 39404 | `e6806714bf54fd0c40e870d4a48ca23c7b1dd7b9918d80db5066c6b56aeee380` |
| 1306830 | `0002000487-26-000003` | 4 | 20260813 | 2026-08-13 16:01:48 | 2026-08-13T20:01:48Z | 2026-12-15T05:34:22Z | 5606 | `359806587fb3344fde05bb34e8a10c48e8d09e1a97d8a31c237bf53677961b3c` |
| 1306830 | `0002000660-26-000004` | 4 | 20260817 | 2026-08-17 16:10:57 | 2026-08-17T20:10:57Z | 2026-12-15T05:29:20Z | 7645 | `8a2c768fd1c094d016838c02f43860f47b713f897c1fcb6384b2cda18d87916a` |
| 1631569 | `0001628280-26-057376` | 4 | 20260817 | 2026-08-17 16:15:12 | 2026-08-17T20:15:12Z | 2026-12-15T05:32:54Z | 5307 | `77b228278854b22376fd2580d716bda41fd64b034a17b4cd362128501d73232a` |
| 1631569 | `0001628280-26-057650` | 4 | 20260818 | 2026-08-18 16:15:19 | 2026-08-18T20:15:19Z | 2026-12-15T05:34:42Z | 5379 | `2034532a70421604b41597f369eb5d5af0dc5030f8cd187287f4e5d823741390` |
| 1631569 | `0001628280-26-057651` | 4 | 20260818 | 2026-08-18 16:15:42 | 2026-08-18T20:15:42Z | 2026-12-15T05:34:43Z | 5380 | `ddedc7175355ed9eb3b8e24ae36f1960dc1f6873940171797a4538263873a21c` |
| 1631569 | `0001628280-26-057652` | 4 | 20260818 | 2026-08-18 16:16:06 | 2026-08-18T20:16:06Z | 2026-12-15T05:34:44Z | 6766 | `d6142202550c9d66981cda6c329a92fbef481e1e9ffa4cfe0bae4894bb8b48c7` |
| 880266 | `0000880266-26-000070` | 4 | 20260817 | 2026-08-17 16:21:58 | 2026-08-17T20:21:58Z | 2026-12-15T05:28:44Z | 467403 | `fa38d9cfb3d8e0a30c04347b5419d440dc4d7724ac4edb950e430cf281c9dea1` |
| 863894 | `0001042167-26-000060` | 4 | 20260817 | 2026-08-17 16:26:13 | 2026-08-17T20:26:13Z | 2026-12-15T05:28:46Z | 4850 | `3927e7aa156342ed34d65d982cd5f31d51ec90f26f6758998d96354824f0a71e` |
| 759944 | `0000759944-26-000168` | 4 | 20260817 | 2026-08-17 16:27:26 | 2026-08-17T20:27:26Z | 2026-12-15T05:29:39Z | 5625 | `9527213d5e23165d43dceee0d439b1e68935d578c00d0dda97ddaaea97584b45` |
| 759944 | `0000759944-26-000169` | 4 | 20260817 | 2026-08-17 16:27:33 | 2026-08-17T20:27:33Z | 2026-12-15T05:29:35Z | 4893 | `ca4fcf88485fdd251ef19f602c22f25e8355844dec9a402a1eaefb30c221fe29` |
| 759944 | `0000759944-26-000170` | 4 | 20260817 | 2026-08-17 16:27:40 | 2026-08-17T20:27:40Z | 2026-12-15T05:29:52Z | 4946 | `a357648647e4372b86a267b5833afe32fbdfb1b46cd7bae449084e473429f3bb` |
| 759944 | `0000759944-26-000171` | 4 | 20260817 | 2026-08-17 16:27:46 | 2026-08-17T20:27:46Z | 2026-12-15T05:29:50Z | 5744 | `6a628285ee903eeadeead82c21d959f1b41db033e60d3c2b0b27b129bba973a5` |
| 759944 | `0000759944-26-000172` | 4 | 20260817 | 2026-08-17 16:27:51 | 2026-08-17T20:27:51Z | 2026-12-15T05:29:46Z | 4900 | `267fd9e2d37c317f1ddd4c25bc809b7d7cbaf55ee01ba2e483a883d564f43cc0` |
| 759944 | `0000759944-26-000173` | 4 | 20260817 | 2026-08-17 16:27:57 | 2026-08-17T20:27:57Z | 2026-12-15T05:28:16Z | 5251 | `c589d62147313ff3f9df2f5a28b3018b5f15ae0f0400d597824154336eb4f4e9` |
| 759944 | `0000759944-26-000174` | 4 | 20260817 | 2026-08-17 16:28:03 | 2026-08-17T20:28:03Z | 2026-12-15T05:29:43Z | 8157 | `5c2916647ac6515a2adf082f2d845a472bf8f1c209c24a5d726f0e2cac127016` |
| 759944 | `0000759944-26-000175` | 4 | 20260817 | 2026-08-17 16:28:09 | 2026-08-17T20:28:09Z | 2026-12-15T05:27:54Z | 4943 | `071be8e655be49fc38057f5a5e6f188f5d40e6ff500a1aff731fc8671fb30cfa` |
| 759944 | `0000759944-26-000176` | 4 | 20260817 | 2026-08-17 16:28:15 | 2026-08-17T20:28:15Z | 2026-12-15T05:29:45Z | 4937 | `8734d36685642542409e4634ebcf5cc26c3757df29068202c03fe3646fe55ce3` |
| 759944 | `0000759944-26-000177` | 4 | 20260817 | 2026-08-17 16:28:23 | 2026-08-17T20:28:23Z | 2026-12-15T05:29:44Z | 6996 | `93675841376e1dc92817f621819a4059baba38e668e36673eb5ecf602a6f80e0` |
| 759944 | `0000759944-26-000178` | 4 | 20260817 | 2026-08-17 16:28:29 | 2026-08-17T20:28:29Z | 2026-12-15T05:29:41Z | 4947 | `715ff185a3b0efd258b61b6939fd761de080a732ea0b6605ed02dff91f97a3b3` |
| 1254699 | `0001193125-26-349518` | 4 | 20260813 | 2026-08-13 16:55:47 | 2026-08-13T20:55:47Z | 2026-12-15T05:34:19Z | 9222 | `9aa13c5c69c645cdae20a0da2865fccc7f0131944cfcc743218f15f8c98947b5` |
| 1254699 | `0001493152-26-038750` | 4 | 20260817 | 2026-08-17 16:30:18 | 2026-08-17T20:30:18Z | 2026-12-15T05:28:42Z | 11567 | `b2f5a6a6ad63466a878fee4df1aa97f1755d6f73baa1af9a1dd02e540b828636` |
| 1254699 | `0001493152-26-039223` | 4 | 20260819 | 2026-08-19 16:30:33 | 2026-08-19T20:30:33Z | 2026-12-15T05:34:21Z | 13294 | `80a78639ee297f131c722b9e47dba90a172ee2e86d7ed6eeb179bae374d585f6` |
| 1561921 | `0001481485-26-000006` | 4 | 20260817 | 2026-08-17 16:32:41 | 2026-08-17T20:32:41Z | 2026-12-15T05:31:24Z | 5259 | `401c5d3c40684bb7d8ee8dd23d700bfe1b1611a4f5f056d49c61dd1841e4ecfb` |
| 1561921 | `0001481485-26-000008` | 4 | 20260819 | 2026-08-19 16:10:13 | 2026-08-19T20:10:13Z | 2026-12-15T05:34:41Z | 5260 | `ab2f3b858e2799b1ef80a8adef4a07fd898afd22a2fdfbcd77fe36326ce02eba` |
| 2057463 | `0001225208-26-007139` | 4 | 20260817 | 2026-08-17 16:38:44 | 2026-08-17T20:38:44Z | 2026-12-15T05:27:55Z | 6937 | `9dab73b65089523f309b84184e4e50eee888525bbf0a211d3378b2c54cc44180` |
| 1422143 | `0001193125-26-354201` | 4 | 20260817 | 2026-08-17 16:45:03 | 2026-08-17T20:45:03Z | 2026-12-15T05:30:19Z | 6569 | `f0ed8ffee8fde09c83c7373e798fdc175581dc34e16d3e6d91b352dd05e5107e` |
| 1439124 | `0001213900-26-089558` | 4 | 20260814 | 2026-08-14 10:27:59 | 2026-08-14T14:27:59Z | 2026-12-15T05:34:26Z | 35685 | `89f00b683e0b8a5bf5a58f7e73c7d8fcda11f74dd36256356b23efcbbf7abdc1` |
| 1439124 | `0001213900-26-090811` | 4 | 20260817 | 2026-08-17 16:47:56 | 2026-08-17T20:47:56Z | 2026-12-15T05:30:35Z | 6869 | `23922c7fee5e17ac77e0fa78989d365fdcaa75b35dd0fb5c9537ef8270ae1bbc` |
| 1439124 | `0001213900-26-091716` | 4 | 20260819 | 2026-08-19 16:43:19 | 2026-08-19T20:43:19Z | 2026-12-15T05:34:28Z | 42714 | `08b92179107bf3209aaf7b0f6f6f7887a396780412e5eaad7d0dbb7e533f918c` |
| 1439124 | `0001213900-26-091727` | 4 | 20260819 | 2026-08-19 16:50:05 | 2026-08-19T20:50:05Z | 2026-12-15T05:34:30Z | 14288 | `e273e7c89fc094928567c3d621edcbd4591da0ffb677927c5389a960bca1a4e3` |
| 1439124 | `0001213900-26-091734` | 4 | 20260819 | 2026-08-19 16:53:38 | 2026-08-19T20:53:38Z | 2026-12-15T05:34:32Z | 9053 | `f53b2b2841cc96477b23a9f337311b29f82b3b34b0178d6d2858ea5de4c9c9b4` |
| 1439124 | `0001213900-26-091738` | 4 | 20260819 | 2026-08-19 16:55:54 | 2026-08-19T20:55:54Z | 2026-12-15T05:34:33Z | 8583 | `53b9fd9af4628f9c6ec18a8ef9fc2e232e3721581f880ec241e89e7fc5068d4b` |
| 1439124 | `0001213900-26-091742` | 4 | 20260819 | 2026-08-19 16:58:06 | 2026-08-19T20:58:06Z | 2026-12-15T05:34:34Z | 18144 | `0e4aec00b040005d2fd48dc59b1cbc5360c935be313e82fddf4d7423f238b4df` |
| 1439124 | `0001213900-26-091748` | 4 | 20260819 | 2026-08-19 17:00:53 | 2026-08-19T21:00:53Z | 2026-12-15T05:34:35Z | 8614 | `909bda6bc99996923c6dc8ad7327391845f5f14a963e62e1fde3b7d6e9e7a684` |
| 1822523 | `0001628280-26-057405` | 4 | 20260817 | 2026-08-17 16:48:25 | 2026-08-17T20:48:25Z | 2026-12-15T05:32:52Z | 4681 | `e1c301697a40a5ea2a4facce719a433617a474526369c13abd5d9f693f0062b4` |
| 1822523 | `0001628280-26-057419` | 4 | 20260817 | 2026-08-17 16:52:30 | 2026-08-17T20:52:30Z | 2026-12-15T05:28:18Z | 7192 | `1320d08d1f04170e728c450589d3fa138c0b81fd191cd93bf2dbb38bd88f9fd9` |
| 1822523 | `0001628280-26-057654` | 4 | 20260818 | 2026-08-18 16:17:09 | 2026-08-18T20:17:09Z | 2026-12-15T05:35:03Z | 6808 | `aca7fe818379af5a8cf624e93e6b5f787d4470c517bb063c5092186203f5536b` |
| 1822523 | `0001628280-26-058037` | 4 | 20260819 | 2026-08-19 18:00:13 | 2026-08-19T22:00:13Z | 2026-12-15T05:35:03Z | 7192 | `a10785236bdd9ad3b60a89efc28b16aeb49c912b5362e84d8f201d37089fd963` |
| 1805526 | `0001225208-26-007140` | 4 | 20260817 | 2026-08-17 16:48:49 | 2026-08-17T20:48:49Z | 2026-12-15T05:31:50Z | 6413 | `2a43070e3203fbab9aab223143cc43bd7a65cbaf5d351a02f4673fc65151615a` |
| 1805526 | `0001225208-26-007188` | 4 | 20260818 | 2026-08-18 18:21:58 | 2026-08-18T22:21:58Z | 2026-12-15T05:34:55Z | 6534 | `ef1ab9db01da694e53363c6a64ae6124eab85350539f60ff8b14868ac710e595` |
| 2012706 | `0001628280-26-056728` | 4 | 20260813 | 2026-08-13 16:13:39 | 2026-08-13T20:13:39Z | 2026-12-15T05:35:19Z | 4629 | `e00d500e0294b3aaace1b33a505b514ffc2f2034d53a6f39570af136d1293bf0` |
| 2012706 | `0001628280-26-056738` | 4 | 20260813 | 2026-08-13 16:16:53 | 2026-08-13T20:16:53Z | 2026-12-15T05:35:19Z | 10034 | `99ec14f12737f97c3b9e9fc9db8450c821ad3b750b6cacf9d1b8eaa79987479f` |
| 2012706 | `0001628280-26-057409` | 4 | 20260817 | 2026-08-17 16:50:24 | 2026-08-17T20:50:24Z | 2026-12-15T05:28:17Z | 9591 | `3082278d2491988cc8b5982928bb8728aca9fb7520c33400d62c0ffc89ef9b1b` |
| 1804176 | `0002064832-26-000274` | 4 | 20260817 | 2026-08-17 16:51:23 | 2026-08-17T20:51:23Z | 2026-12-15T05:31:14Z | 5776 | `f1ddcbc2c8cfdf6be2f5cd7e281ffad2c57b32053627a90f6d6ef7c9c4e0674d` |
| 1804176 | `0000905148-26-003784` | 4 | 20260817 | 2026-08-17 19:01:37 | 2026-08-17T23:01:37Z | 2026-12-15T05:28:30Z | 15783 | `b9d7f3471733e646b2556b2b66edd3205777173b302f057ea184e94ef0d6fffc` |
| 1891101 | `0001628280-26-057416` | 4 | 20260817 | 2026-08-17 16:52:20 | 2026-08-17T20:52:20Z | 2026-12-15T05:31:58Z | 4623 | `91a2ace694c41a9deacaa6cfdf9b905b0728d237be728cbc5fa61106c6069946` |
| 1891101 | `0001628280-26-057660` | 4 | 20260818 | 2026-08-18 16:19:14 | 2026-08-18T20:19:14Z | 2026-12-15T05:35:12Z | 5263 | `e497ffb35d94fb75720099fcdcd57c019486b8d26d1597dddfd497b48a79f0f5` |
| 1891101 | `0001628280-26-057670` | 4 | 20260818 | 2026-08-18 16:22:21 | 2026-08-18T20:22:21Z | 2026-12-15T05:35:12Z | 4880 | `f3085e3f5a8955e21f013358019df99124e078820d7f6395f60cfcfbf1c12216` |
| 1891101 | `0001628280-26-057956` | 4 | 20260819 | 2026-08-19 16:16:32 | 2026-08-19T20:16:32Z | 2026-12-15T05:35:13Z | 5178 | `2ef402baf62f010e735abce7b8d9f910f458b65746f9b56ef89340a514d49143` |
| 1680378 | `0001628280-26-057423` | 4 | 20260817 | 2026-08-17 16:54:31 | 2026-08-17T20:54:31Z | 2026-12-15T05:29:14Z | 4601 | `f4cb868f2bc7e8b2fd0b7f1dfbe6698e54298bbf7461508e0139f421ca73bb3c` |
| 1070050 | `0001683168-26-006536` | 4 | 20260817 | 2026-08-17 16:59:18 | 2026-08-17T20:59:18Z | 2026-12-15T05:26:55Z | 9507 | `0cb5b614a59a26308268276163fc53f9b05877d07c5dfe3db32f976855e38075` |
| 1812477 | `0001812477-26-000025` | 4 | 20260814 | 2026-08-14 13:44:25 | 2026-08-14T17:44:25Z | 2026-12-15T05:35:01Z | 5226 | `6d1023487efe44cd198fa79ca5d0fe17a1e93d7f502ca60617e9a0b6ae3423d3` |
| 1812477 | `0001812477-26-000027` | 4 | 20260817 | 2026-08-17 17:04:58 | 2026-08-17T21:04:58Z | 2026-12-15T05:33:41Z | 4682 | `f3da1f2e5222c256929b758c12709c9682bfcb7ed59c3c875426be3358d101f0` |
| 1865200 | `0001865200-26-000074` | 4 | 20260814 | 2026-08-14 16:18:20 | 2026-08-14T20:18:20Z | 2026-12-15T05:35:06Z | 5092 | `3aa9c9c9f407f06b7995246cee926a7db3d20beb4e67baad58c2269525687620` |
| 1865200 | `0001865200-26-000075` | 4 | 20260814 | 2026-08-14 18:05:59 | 2026-08-14T22:05:59Z | 2026-12-15T05:35:08Z | 6987 | `05d8e32ac4fd5b2e3cd092b26a38267d0a9676ac01651cb261c940807b7e9e17` |
| 1865200 | `0001865200-26-000079` | 4 | 20260817 | 2026-08-17 17:06:50 | 2026-08-17T21:06:50Z | 2026-12-15T05:32:43Z | 4986 | `63cad98224ae133debec6fa8cd5828d02fd7c2b3d3dc5509e27e909ac995befe` |
| 1865200 | `0001865200-26-000080` | 4 | 20260817 | 2026-08-17 17:08:35 | 2026-08-17T21:08:35Z | 2026-12-15T05:32:41Z | 7049 | `998424bdae4aee079d78f51daa9e1562ba332936e16c9ef487d6c0c3839c77ae` |
| 1865200 | `0001865200-26-000081` | 4 | 20260817 | 2026-08-17 17:10:12 | 2026-08-17T21:10:12Z | 2026-12-15T05:32:37Z | 5089 | `dda13a7b0716ae6dc9b1d97ab2ca792e1286bf6f4906ab3d64ec559b04e7890c` |
| 1089872 | `0001193125-26-350734` | 4 | 20260814 | 2026-08-14 09:15:03 | 2026-08-14T13:15:03Z | 2026-12-15T05:34:17Z | 4697 | `c8021e6cdf58bf8b05eb2571caef0df515129054b73214da8b5251e4a28e24ad` |
| 1089872 | `0001193125-26-354277` | 4/A | 20260817 | 2026-08-17 17:07:57 | 2026-08-17T21:07:57Z | 2026-12-15T05:27:34Z | 5015 | `7b17acdbb3163405bba44879981fbb40daa6d3f6c5789678ac681a66ddbe9567` |
| 1089872 | `0001193125-26-354800` | 4 | 20260818 | 2026-08-18 09:15:03 | 2026-08-18T13:15:03Z | 2026-12-15T05:34:18Z | 4695 | `c09666fc9fe926ab0825f3b39a0de7971b39c4c7559e1c0cac4992f529311a33` |
| 1089872 | `0001193125-26-356247` | 4 | 20260819 | 2026-08-19 09:15:03 | 2026-08-19T13:15:03Z | 2026-12-15T05:34:18Z | 4695 | `32d880f51448eed61700ddaaf93f058dd5ae9eb926fded33d76b16597cc3b3c3` |
| 1653384 | `0001104659-26-097933` | 4 | 20260817 | 2026-08-17 17:09:50 | 2026-08-17T21:09:50Z | 2026-12-15T05:30:57Z | 4874 | `2d6cb800a4fb6b7ef5f84fa70eb0d1513b7eb72c756217aa04b3f4ac33ba3b96` |
| 1653384 | `0001104659-26-098403` | 4 | 20260818 | 2026-08-18 17:10:42 | 2026-08-18T21:10:42Z | 2026-12-15T05:34:47Z | 5597 | `8bfee281e84046665c7abfc9f1d356ac38cdbfab7e4288a52e80063331e5c25c` |
| 881787 | `0001104659-26-095958` | 4 | 20260813 | 2026-08-13 16:26:59 | 2026-08-13T20:26:59Z | 2026-12-15T05:35:23Z | 11652 | `f34fc62325cf6aa9192e701eeadfc868a2f2bc68178badb04503358745badfde` |
| 881787 | `0001104659-26-097936` | 4 | 20260817 | 2026-08-17 17:17:55 | 2026-08-17T21:17:55Z | 2026-12-15T05:27:56Z | 11654 | `a3f1629652c688638fe05a92f039ef9b922ba824d76874e83275acbe2bc0deba` |
| 766011 | `0002123122-26-000004` | 4 | 20260817 | 2026-08-17 17:21:45 | 2026-08-17T21:21:45Z | 2026-12-15T05:29:40Z | 4993 | `4b424b41ceff0c05dfe0b032f0bc370d4f8f8bae7d7e1158a3d6fbd966a9bf6f` |
| 1533615 | `0001104659-26-095423` | 4 | 20260813 | 2026-08-13 07:00:14 | 2026-08-13T11:00:14Z | 2026-12-15T05:34:37Z | 5347 | `25a653a8e2ecf58e7ff017b44cd89818dfae4cca31a124d8c56f50b88bb57af3` |
| 1533615 | `0001104659-26-095430` | 4 | 20260813 | 2026-08-13 07:00:42 | 2026-08-13T11:00:42Z | 2026-12-15T05:34:37Z | 5590 | `0db04540c66583ca4f0cd54a71222a473e2bd21a4ebc57c6b28338e03632a96f` |
| 1533615 | `0001104659-26-096149` | 4 | 20260813 | 2026-08-13 20:14:55 | 2026-08-14T00:14:55Z | 2026-12-15T05:34:38Z | 4955 | `903fdd9a6de9dcca56e4633f12a52fcb328d52f6d307cda6c83f0846332a099e` |
| 1533615 | `0001104659-26-096150` | 4 | 20260813 | 2026-08-13 20:16:01 | 2026-08-14T00:16:01Z | 2026-12-15T05:34:40Z | 5591 | `843b1f37ec32668559930418f5b5c524d9b3b9f64bb70a31b6466e08ebaa71fa` |
| 1533615 | `0001104659-26-097945` | 4 | 20260817 | 2026-08-17 17:24:55 | 2026-08-17T21:24:55Z | 2026-12-15T05:30:52Z | 6414 | `7cecf63a40ce88c56bc4a44e382dc93c5dc3331a86ca63c6b6017c908b5ec571` |
| 2079999 | `0001213900-26-090850` | 4 | 20260817 | 2026-08-17 17:37:34 | 2026-08-17T21:37:34Z | 2026-12-15T05:31:07Z | 7562 | `f4e781bff398735589a758f3d17c9794dce787a41ee58c63feaf3aeeb38fe3f7` |
| 2079999 | `0001213900-26-090852` | 4 | 20260817 | 2026-08-17 17:38:08 | 2026-08-17T21:38:08Z | 2026-12-15T05:31:57Z | 5455 | `a234766dc6ba2eb95c5b95a7c2f62ebe326a558ded5d787df11f11d7769ecc58` |
| 2079999 | `0001213900-26-090854` | 4 | 20260817 | 2026-08-17 17:38:39 | 2026-08-17T21:38:39Z | 2026-12-15T05:31:43Z | 11758 | `fa547a6aa4a1098142908f6a570b464bc8f5b2b911123e9e596ba4aa021384df` |
| 2079999 | `0001213900-26-090855` | 4 | 20260817 | 2026-08-17 17:39:11 | 2026-08-17T21:39:11Z | 2026-12-15T05:31:04Z | 7555 | `fd7e66d6285621e1e51ac0082d346bde4a030f3c37e557c1b90a61d4219e7d07` |
| 2079999 | `0001213900-26-090856` | 4 | 20260817 | 2026-08-17 17:39:43 | 2026-08-17T21:39:43Z | 2026-12-15T05:31:48Z | 5492 | `2c88e763e83a7a5cd9224da08ccb3f8f139a52792bceaf0e8009b51bb540bf32` |
| 2079999 | `0001213900-26-090858` | 4 | 20260817 | 2026-08-17 17:40:18 | 2026-08-17T21:40:18Z | 2026-12-15T05:31:44Z | 7536 | `08702f7c04b39d47b84b7097bee1d7caf6a060684d36378f4dbe4c8c556b474a` |
| 2079999 | `0001213900-26-091325` | 4 | 20260818 | 2026-08-18 17:26:41 | 2026-08-18T21:26:41Z | 2026-12-15T05:35:21Z | 5460 | `8ebc919ae5fa22ace2fc7e9867debb7c69564f630d2064c198ed70e80befcb45` |
| 1934114 | `0001140361-26-033407` | 4 | 20260817 | 2026-08-17 17:38:24 | 2026-08-17T21:38:24Z | 2026-12-15T05:33:18Z | 10824 | `bc4849954b2ce9d188d9a3e9cad944d99a79f16431a999312c522e264bb8ae77` |
| 1083301 | `0001083301-26-000169` | 4 | 20260817 | 2026-08-17 18:10:33 | 2026-08-17T22:10:33Z | 2026-12-15T05:27:29Z | 7566 | `c2c0c05c3f4d69568fe6de16db2f09034bd54115f6c580ac64688a08d65b6b21` |
| 1083301 | `0001083301-26-000170` | 4 | 20260817 | 2026-08-17 18:11:48 | 2026-08-17T22:11:48Z | 2026-12-15T05:27:30Z | 6137 | `1c1c37a57f3b0a1d3b87dfc42872a803fdcf93ebf3a0093eb21f752ccd257f1c` |
| 1940177 | `0001213900-26-090890` | 4 | 20260817 | 2026-08-17 18:37:13 | 2026-08-17T22:37:13Z | 2026-12-15T05:26:27Z | 9428 | `9a2682103eadfd9234d6923572d03735ccd83914f7dd035ab89cbe5d9ff1eb60` |
