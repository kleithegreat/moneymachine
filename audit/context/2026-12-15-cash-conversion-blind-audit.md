# Rank 2 · Blind 100-pair cash-conversion kill test (8-K Item 2.02 → 10-Q/10-K)

2026-12-15, worker W14 (Claude Opus 5.5). Spec: Astra Run 2, Rank 2
([run 2](2026-12-15-astra-run2-high-n.md), line 30): *"Kill: the 10-Q/K contains little economically material
information beyond the release and baseline. $0: blind-review 100 recent matched filing/release pairs for extraction
feasibility, without inspecting subsequent returns. Reject if fewer than **27%** contain usable, materially
incremental information."*

## 0. Pre-registered protocol (written with the rule freeze, before any EDGAR request)

Code: `pods/ocaml/cash_conv.{ml,mli}`; driver and 97 synthetic checks: `pods/ocaml/cash_conv_test.ml`
(`cash-conv run CACHE CURLRC 2026-07-01 2026-10-30 100`).

- **Sources, all point-in-time.** Daily `form.YYYYMMDD.idx` files for business days from 31 days before
  `2026-07-01` through `2026-10-30`. For each frame row, its `-index.htm` page (acceptance, SIC, primary document),
  the full-submission `.txt` of candidate 8-Ks (header items, `EX-99*` release text) and the 10-Q/10-K primary
  document (inline XBRL facts, cover `dei` fields). We don't use the live submissions JSON. It lists filings after
  `2026-11-01` and carries current, not as-of, exchange and filer-category fields. The driver refuses non-`www.sec.gov`
  URLs and aborts on a window, index row or acceptance at or after `2026-11-01`. No price, return or volume data.
- **Frame and order.** 10-Q and 10-K rows dated `2026-07-01..2026-10-30`, ascending SHA-256 of the accession; the
  first row per issuer only.
- **Pair.** SIC not in 6000-6799, 9995 or missing; an 8-K of the same CIK indexed within 22 days before, whose
  header lists Item 2.02, accepted before the filing and at most 21 days earlier (latest such 8-K wins); the cover
  lists a Nasdaq or NYSE class; not a shell; not a large accelerated filer above $10bn assets; not a non-accelerated
  filer below $50m assets. Stop at 100 judged pairs.
- **Usable.** Release found (≥1,500 characters, mentions net income/loss), and filing CFO, net income and assets
  extracted.
- **Strong 20-line baseline** (`screen`). Tagged values only: CFO/NI, accruals/assets, earnings and revenue growth,
  AR and inventory growth vs revenue growth. The announcement return is left out because this audit reads no market
  data.
- **Primary count: structural.** Usable pairs with at least one flag that neither the release nor the screen carries:
  `financing_program` (active factoring, securitisation or supplier finance; release silent; a tagged supplier-finance
  obligation must be ≥0.5 % of assets), `acquisition_distortion` (screen reads bloat; acquisitions ≥1 % of assets),
  `deferred_revenue` (release silent; change ≥ max(25 % |CFO|, 1 % assets)), `restructuring_cash` (non-GAAP release;
  cash paid ≥ max(10 % |CFO|, 0.5 % assets)), `revision` (period-aligned CFO or net income changed).
- **Secondary count: any flag.** Adds `cash_flow_reveal` and `balance_sheet_reveal`: new relative to the release
  only, since the screen reads them directly from tagged values.
- **Hand review.** The first 10 structurally flagged rows in run order, plus the first 8 usable rows without a
  structural flag. A flag is *confirmed* when the item is in the filing, absent from the release, and over the frozen
  threshold by a correct reading (no parse error, boilerplate or stale period). Misses among unflagged rows are
  reported and do not change the call.
- **Call** (`Cash_conv.call`): **PASS** only if structural ≥ 27 of the judged pairs, and structural × confirmed ÷
  inspected (rounded down) ≥ 27, with at least 10 inspected. Otherwise **KILL**.
- **Fixes after the freeze.** Parser and plumbing fixes are allowed if they leave the rules and thresholds
  untouched. Each one is logged below with its reason and with what had been seen when it was made.

## 1. Result: **KILL**

Results appended 2026-12-15 from `11:04Z` (`06:04` EST), worker W14 (Claude Opus 5.5). Everything above this heading
was committed with the freeze, commit `0ec70c1f` at `2026-12-15T10:42:12Z` (`05:42:12` EST), before the first
request.

**Bottom line:**

- **Frozen criterion: KILL.** 20 of 100 judged pairs carry a structural flag (20 %, floor 27 %). Hand review
  confirmed 5 of the first 10 flags. The precision-adjusted count is 20 × 5 ÷ 10 = **10 %**.
  `call ~structural:20 ~total:100 ~confirmed:5 ~inspected:10 = "KILL"`.
- **It is KILL on every reading we computed.** With the frozen binary before the parser fix (run 1): 23 structural.
  Any flag after the fix, including the release-only reveals the screen also sees: 24. Only one reading clears 27:
  any flag *with* the parser bug (34). That count was inflated by releases misread as silent (§3).
- **What survives is narrow but real.** Three of the 5 confirmed flags would change a cash-conversion reading:
  Kennametal's supplier-finance draw (about $80M on CFO of –$4M), Kopin's customer advance (about the same size as
  its CFO) and MaxLinear's restructuring cash ($11.7M paid against $0.5M charged). That suggests a confirmed
  structural rate around 10 %, below half of what Astra's 400-decision throughput assumes.
- **Timing undercuts the mechanism.** 63 of 100 10-Q/10-Ks were accepted within 12 hours of their release: 42 within
  an hour, 25 within 15 minutes. For those issuers, the release is never public for long without the filing.
  Whatever the filing adds mostly arrives with the earnings news, not after it.

This is evidence against the hypothesis, not failed machinery. Extraction worked on 96 of 100 pairs, and the
sampler, pairing and point-in-time checks ran as specified (§2).

## 2. Run log and protected data

- **Requests.** 1,391 GETs to `www.sec.gov` only: 1,383 × 200 and 8 × 403. The 403s are missing daily indexes for
  SEC holidays (`2026-06-19`, `07-03`, `09-07`, `10-12`), each requested once per run. Fetches started
  `2026-12-15T10:42:25Z` (`05:42:25` EST) and ended `11:00:44Z` (`06:00:44` EST). Spacing was at least 0.3 s, so at
  most 3.3 requests/s. Bodies totalled 1,484,430,549 bytes after gzip decoding. The SHA-256s in Appendix A are of
  the decoded bodies. The full log is Appendix A; the SHA-256 of the raw `fetch.tsv` is
  `22bc9b80819da8ad5bdbd81e74ca4d5af1c8e2db522995d5c361a5f48c4b8040`.
- **Point in time.** 110 business-day indexes, `2026-06-01` (the first weekday after `07-01` minus 31 days) to
  `2026-10-30`. The 32,410 index rows are all dated before `2026-11-01`, and so is every acceptance stamp read; the
  driver would have aborted otherwise. The live submissions JSON was never requested. The frame held 6,617 10-Q/10-K
  rows.
- **Blind.** No prices, returns, volumes or market-data endpoints. Dollar figures come from the filings and
  releases themselves.
- **Protected paths.** `data/holdout/` and `~/embargo/` were not touched. Payloads stay in the job's scratch
  directory and are not committed. The User-Agent was read from `.keys.env` into a mode-600 curl config in scratch.
  It was never printed or committed, and it was deleted after the run.
- **Selection funnel** (frame rows visited until 100 pairs were judged): 171 size or shell, 138 no 8-K in the index
  window, 112 SIC 6000-6799/9995, 75 no Item 2.02 8-K within 21 days, 5 repeat issuer, 5 no Nasdaq/NYSE class on the
  cover. Judged: 96 10-Qs and 4 10-Ks; 49 large accelerated, 24 accelerated, 27 non-accelerated filers.
- **Usable.** 96 of 100. Two releases weren't found (rows 50 and 83), one filing had no net income extracted (31)
  and one had no assets (63).

## 3. Fix after the freeze

- **`5ce40a4a`** (`2026-12-15T11:00:09Z`, `06:00:09` EST): `html_lines` kept a table row whole when cells wrap their
  text in `<p>` or `<div>`. Why: while run 1 was still fetching, the first structural flag (row 4, Comfort Systems,
  `deferred_revenue`) turned out wrong. Its release shows "Billings in excess of costs and estimated earnings and
  deferred revenue … 3,872,012", exactly the filing value. But each cell came out on its own line, so the release
  read as silent. What had been seen when the fix was written: run 1 rows 1–31. The run-1 summary (23 structural,
  34 any) was seen before the fix was committed. No label lists, thresholds or rules changed.
- **Effect** (same 100 pairs; selection doesn't depend on release parsing; run 2 used cached bodies plus 4 holiday
  re-requests). Twelve rows changed. Twelve flags fell away across eleven rows: rows 4, 51 and 84
  `deferred_revenue`, row 38 `revision`, and eight release-only flags (rows 8, 10, 19, 23, 34 ×2, 39, 53). One new
  `revision` appeared (row 100, a false positive, §4). Structural
  23 → 20; any 34 → 24. Run-2 rows file SHA-256:
  `a1cbc79f431244ce346ccab58af93b0b441e55bd7fe097ba9171a5cfbf91d346`.

## 4. Counts and hand review

Run 2 (binary from `5ce40a4a`): judged 100, usable 96, **structural 20**, any flag 24. Flag counts: financing
program 10, restructuring cash 5, acquisition distortion 3, deferred revenue 2, revision 2, cash-flow reveal 5,
balance-sheet reveal 0. Releases without CFO or FCF: 20. Screen: weak 8, bloat 15.

Structural rows (run order; CFO, NI and assets from the filing's XBRL in USD; ✓ confirmed, ✗ not confirmed, — not
in the hand sample):

| Row | Issuer | Flag(s) | CFO | NI | Assets | Hand |
|---:|---|---|---:|---:|---:|---|
| 11 | O-I Glass | restructuring_cash | −200.0M | −1,046.0M | 8.09B | ✗ |
| 17 | Kewaunee Scientific | revision | 2.0M | 1.7M | 0.18B | ✗ |
| 25 | Kopin | cash_flow_reveal + deferred_revenue | −5.1M | −2.9M | 0.11B | ✓ |
| 27 | MaxLinear | restructuring_cash | −4.1M | −43.4M | 0.82B | ✓ |
| 36 | Deluxe | financing_program | 133.9M | 54.9M | 2.56B | ✗ |
| 43 | Cerence | restructuring_cash | 72.0M | −2.0M | 0.62B | ✗ (contestable) |
| 44 | Kennametal (10-K) | financing_program | −4.0M | 342.4M | 3.17B | ✓ |
| 49 | NWPX Infrastructure | acquisition_distortion | 70.7M | 44.6M | 0.69B | ✗ |
| 54 | Materion | financing_program | 70.5M | 58.1M | 1.87B | ✓ (marginal) |
| 55 | Dorman Products | financing_program | 196.4M | 131.3M | 2.50B | ✓ (stale) |
| 62 | Six Flags | deferred_revenue | 152.7M | −471.2M | 7.44B | — |
| 67 | Bath & Body Works | financing_program | 316.0M | 301.0M | 5.16B | — |
| 75 | Seagate (10-K) | financing_program | 3,674.0M | 3,184.0M | 9.97B | — |
| 76 | RH | financing_program | 197.7M | 46.5M | 5.13B | — |
| 79 | A10 Networks | acquisition_distortion | 31.3M | 20.9M | 0.68B | — |
| 80 | Cooper-Standard | financing_program + restructuring_cash | −39.0M | −52.1M | 1.88B | — |
| 82 | LSI Industries (10-K) | acquisition_distortion | 44.1M | 22.6M | 0.83B | — |
| 94 | Schneider National | financing_program | 264.3M | 70.1M | 5.00B | — |
| 96 | FMC | financing_program + restructuring_cash | −237.9M | −467.9M | 9.14B | — |
| 100 | Apyx Medical | revision | −4.1M | −5.4M | 0.06B | ✗ (outside sample) |

Hand review: the first 10 structural rows, plus the first 8 usable rows without a structural flag (rows 1–8).

- **11 O-I Glass ✗.** The release itself shows "Cash paid for restructuring activities (90)" YTD, the filing's figure.
- **17 Kewaunee ✗.** Parse artefact. The first "Net Earnings" row in the release is a segment table whose
  prior-year total (3,093) matches. Consolidated net earnings (1,706) equal the filing.
- **25 Kopin ✓.** Contract liabilities rose $1.17M → $6.96M (Fabric.AI advance funding), a change of $5.05M against
  CFO of –$5.1M. Underlying burn is about double the reported CFO. The release has no balance sheet or cash-flow
  statement and doesn't mention the advance.
- **27 MaxLinear ✓.** $11.7M restructuring cash paid YTD against $0.5M charged. CFO of –$4.1M is about +$7.6M
  before it. The release shows only charges.
- **36 Deluxe ✗.** The securitization facility is accounted for as a secured financing. Receivables stay on the
  balance sheet, so CFO is unaffected.
- **43 Cerence ✗ (contestable).** The release shows restructuring charges of $9.2M YTD. The filing's $10.8M cash
  paid adds little.
- **44 Kennametal ✓.** Supplier-finance confirmed obligations rose $17.3M → $96.8M in the year, flattering CFO
  (–$4.0M) by about $80M. The release is silent on it.
- **49 NWPX ✗.** The release names both acquisitions and shows the balance sheet and the cash-flow change in
  receivables. Most of the AR growth is organic (–$30.8M in CFO against +$37.4M on the balance sheet).
- **54 Materion ✓ (marginal).** Off-balance-sheet factoring sold $8.1M in the half (about 11 % of CFO), none in Q2.
  Release silent.
- **55 Dorman ✓ (stale).** Customer-sponsored factoring with $25.2M of factoring cost in the half (receivables sold
  well above CFO of $196M). Release silent, but the program has appeared in Dorman's filings for years.
- **Unflagged rows 1–8** (DHI, Liberty Energy, Helen of Troy, Comfort Systems, Array Digital Infrastructure,
  Infleqtion, NeoGenomics, Geospace). No misses found. None of the 8 filings mentions factoring, securitization or
  supplier finance. Tagged restructuring cash is immaterial (DHI $0.31M) or absent. Comfort Systems' $1.69B
  deferred-revenue swing and Helen of Troy's CFO of –$0.6M against NI of $35.8M are both visible in their releases.
- **Row 100 Apyx ✗** (outside the pre-registered sample, checked because the fix created it). The release's
  "Net loss" includes the non-controlling interest; the filing tag is net loss attributable to stockholders. The
  figures are identical.

Precision 5/10 (Wilson 95 % interval about 24–76 %). Even at 76 % the adjusted count is 15, well below 27. Under a
stricter "news" reading, Dorman's persistent program and Materion's small, shrinking one would drop out, leaving
3/10.

## 5. What this does and does not show

- **Shows.** For pre-embargo, Nasdaq/NYSE, non-financial issuers with assets roughly $50m–$10bn, the structural
  information the 10-Q/10-K adds beyond the release and a 20-line XBRL screen is uncommon. About 20 % is flagged
  mechanically and about 10 % survives a hand reading, against Astra's 27 % floor. The release-relative channel is
  smaller than Astra assumed too: 78 of the 98 releases found already carry CFO or free cash flow, and 91 of the 96
  usable releases carry a balance sheet.
- **Does not show.** Whether the rare confirmed cases predict returns: by design, no market data was read.
  Precision rests on 10 hand-checked flags, so it is wide. Detection has its own gaps: factoring text is matched
  without a size test, supplier-finance and factoring language outside the frozen keyword lists is missed, and
  revisions are prone to segment and non-controlling-interest artefacts. A better extractor could lift recall, but
  it cannot fix the timing (42 % within an hour) or the low base rate.
- **Cheapest overturn test.** Re-run the frozen code (`5ce40a4a`) on a fresh pre-`2026-11-01` window, for example
  10-Q/10-Ks dated `2026-04-15..2026-06-30`, with the same N, and hand-check 20 flags instead of 10. It would take
  a structural count ≥ 27 with confirmed precision ≥ 90 % to reopen Rank 2.

## Appendix A. Fetch log

All 1,391 requests in order. Columns: UTC, EST, HTTP code, decoded bytes, SHA-256 of the decoded body, and the URL
path under `https://www.sec.gov/Archives/edgar/` (`daily-index/` is abbreviated to `di/`, `data/` to `d/`).

```text
2026-12-15T10:42:25Z	2026-12-15T05:42:25	200	1343789	ec4afaebc7c5087eb4a02b2315ffa56dde844cee0742b6d2b4126db503ebe183	di/2026/QTR2/form.20260601.idx
2026-12-15T10:42:26Z	2026-12-15T05:42:26	200	1422842	2883bfba04a4853b44813f9c77a3764a1c1650556c3ec5d06f2bc1a10c69803b	di/2026/QTR2/form.20260602.idx
2026-12-15T10:42:26Z	2026-12-15T05:42:26	200	1235168	73ac973871a21afbd87eed00a90b478f1ad28a6ffd2c06da1a35ba1b04e0d150	di/2026/QTR2/form.20260603.idx
2026-12-15T10:42:28Z	2026-12-15T05:42:28	200	907300	80d52eb538c01f81e6a974e71282f917f666736fb34f45ff8fb3ba5d69b8dc2e	di/2026/QTR2/form.20260604.idx
2026-12-15T10:42:28Z	2026-12-15T05:42:28	200	1011833	85dd138a959457588e087aac6da005db37200a80943f657971aecc0ef75af346	di/2026/QTR2/form.20260605.idx
2026-12-15T10:42:31Z	2026-12-15T05:42:31	200	911436	9d4cf685f4f0705386b9b18fd79f162e0a1c71008c769929aa5dbfb7196b1a12	di/2026/QTR2/form.20260608.idx
2026-12-15T10:42:31Z	2026-12-15T05:42:31	200	876325	ffb4843f71675afde79ff7bd675f5791765391c6e6674a806810a179ad0230f4	di/2026/QTR2/form.20260609.idx
2026-12-15T10:42:32Z	2026-12-15T05:42:32	200	875992	e357502de7a96b3630272ef4422df5034274d734e17b3fab5ec89a18415e030f	di/2026/QTR2/form.20260610.idx
2026-12-15T10:42:32Z	2026-12-15T05:42:32	200	882048	9e1f3404e1fe9e6d80318f8b7c2c3a6723124b590694e780b3b582c44b366942	di/2026/QTR2/form.20260611.idx
2026-12-15T10:42:33Z	2026-12-15T05:42:33	200	1069463	b37f44c21c5660c5fe3d09aa15313a200c77d0b9c967d97909b9387582a62bdd	di/2026/QTR2/form.20260612.idx
2026-12-15T10:42:33Z	2026-12-15T05:42:33	200	1015687	39d9724b5f5279d7f58fffd61d1b64aba91e8e191d1361b024c29bdcf7965cfb	di/2026/QTR2/form.20260615.idx
2026-12-15T10:42:34Z	2026-12-15T05:42:34	200	945612	e9ebeefd6e03dd72aadb76795a508f62fe0e5a6d90bce23569a2e244cbfc984e	di/2026/QTR2/form.20260616.idx
2026-12-15T10:42:37Z	2026-12-15T05:42:37	200	905364	de3fe6673248ac81791b0bc3238251cabd5c67b4e800c73186a4794afc7e32a1	di/2026/QTR2/form.20260617.idx
2026-12-15T10:42:37Z	2026-12-15T05:42:37	200	942184	a9cf004a74b89970ae5909e59f9e07fe4022a3cb1ce5b1ef29f4e6fe1ace5fe9	di/2026/QTR2/form.20260618.idx
2026-12-15T10:42:38Z	2026-12-15T05:42:38	403	263	52ed7b7f6dc02a8da487c6b2e7df975bf58234efb17955acd128ada1d230d805	di/2026/QTR2/form.20260619.idx
2026-12-15T10:42:40Z	2026-12-15T05:42:40	200	914266	1b6a58583a1c36953ee7ca923aaa14f899e03df07bef9966164556e475c7096d	di/2026/QTR2/form.20260622.idx
2026-12-15T10:42:40Z	2026-12-15T05:42:40	200	874381	54c9b83fe5664687f813846605f07b7990bccd8a3ad9baa1a6fe1440aaf2a0d8	di/2026/QTR2/form.20260623.idx
2026-12-15T10:42:43Z	2026-12-15T05:42:43	200	809995	d089908358aaaf3a1d2d313ec79a4088c4e7850fcdea0f26936f019bab574e79	di/2026/QTR2/form.20260624.idx
2026-12-15T10:42:44Z	2026-12-15T05:42:44	200	982285	58df2b30eba8a819b87712d64f92044c4d2db2cb62d7f3fee4963d79aa763ff4	di/2026/QTR2/form.20260625.idx
2026-12-15T10:42:44Z	2026-12-15T05:42:44	200	1154172	d08eadf46703b1917bf29ab46d4ada05d1680c04df77a36dcd14d79c940125cf	di/2026/QTR2/form.20260626.idx
2026-12-15T10:42:45Z	2026-12-15T05:42:45	200	1222651	166632f9e7e3cc87d39df02f0427b319914cef040b83a32edca5887c68705af6	di/2026/QTR2/form.20260629.idx
2026-12-15T10:42:46Z	2026-12-15T05:42:46	200	1030875	0ba7a8c95302a625bc6686725f0a23038ea6a07d818ff4f7b0d82e7bcb94934d	di/2026/QTR2/form.20260630.idx
2026-12-15T10:42:47Z	2026-12-15T05:42:47	200	1284032	b44e0b92a6e5ddd7e97712681c69150dde1a8964d9ac5c1d32c90c8d62b1c379	di/2026/QTR3/form.20260701.idx
2026-12-15T10:42:47Z	2026-12-15T05:42:47	200	1725532	68e82e67720d525e38fea8f1cf8495de13a96e5f650afef73ede107ec050087c	di/2026/QTR3/form.20260702.idx
2026-12-15T10:42:48Z	2026-12-15T05:42:48	403	243	aec8d295269b646106b552d19ccc8187af13cad2d1dbd81e71588ba7575f3cdd	di/2026/QTR3/form.20260703.idx
2026-12-15T10:42:49Z	2026-12-15T05:42:49	200	982066	c824eaaf2125ead7fb708b448ee4ab2d795c9e41d3d30646ddb178f2b58a31d5	di/2026/QTR3/form.20260706.idx
2026-12-15T10:42:50Z	2026-12-15T05:42:50	200	700083	469d548d0c7db1c3039d8b83e324e00c7fd8b9576802b0f99d9259e03e6e6ba7	di/2026/QTR3/form.20260707.idx
2026-12-15T10:42:51Z	2026-12-15T05:42:51	200	765722	a01628ffa563512c4e0ba6f2df94dd6606b487b92a106bf5d0e8789d154da218	di/2026/QTR3/form.20260708.idx
2026-12-15T10:42:54Z	2026-12-15T05:42:54	200	607390	a4d2f715fc1046c9f133ce79b4544c5a4ce9cbe4d4d8b53e3f3fabacb12129dc	di/2026/QTR3/form.20260709.idx
2026-12-15T10:42:58Z	2026-12-15T05:42:58	200	653557	63f0a4166a7d63cb9f43e45078425c03a588aadb1188b874329030097cbc7c98	di/2026/QTR3/form.20260710.idx
2026-12-15T10:42:59Z	2026-12-15T05:42:59	200	582478	962337f8f7f92df434c962adbd97b5007363b8bcff6d255b6ae4ba33a1c92ab8	di/2026/QTR3/form.20260713.idx
2026-12-15T10:42:59Z	2026-12-15T05:42:59	200	732612	9ff45b075d9ff9fb933967a50e660e17b2f568329e004ff3b0ae246e8f6e1387	di/2026/QTR3/form.20260714.idx
2026-12-15T10:42:59Z	2026-12-15T05:42:59	200	633359	acd775217f4a870ca7bbf1bd65e5951f71b6cb4f58c12b93b0938d856db51f0a	di/2026/QTR3/form.20260715.idx
2026-12-15T10:43:01Z	2026-12-15T05:43:01	200	730049	b92bf5dd3b9fba8f61f596c6251639f4292d6113e17c345cdf24c492680c0e95	di/2026/QTR3/form.20260716.idx
2026-12-15T10:43:11Z	2026-12-15T05:43:11	200	795621	25cf815beed24b7dc43e0545a1c071cdec36370e91d65bfe68ab8aa5fd5f9cac	di/2026/QTR3/form.20260717.idx
2026-12-15T10:43:12Z	2026-12-15T05:43:12	200	591607	28eeb8bd531f6ff6fcea3a63db4c3c92e62a5a50dd3f63c3d228815db994876b	di/2026/QTR3/form.20260720.idx
2026-12-15T10:43:12Z	2026-12-15T05:43:12	200	643791	bf457029ff3428966f7683ae46160973bdb1efe27dd7a36a94697425a38e7f12	di/2026/QTR3/form.20260721.idx
2026-12-15T10:43:13Z	2026-12-15T05:43:13	200	686710	1c02bf17c0258d0e6849a2f33884cf351de341e20abc5056b4cdb7fe949ef750	di/2026/QTR3/form.20260722.idx
2026-12-15T10:43:13Z	2026-12-15T05:43:13	200	721360	d1ea872c7fed63af1be57574433a0b8a1bd3df1768a9813c72fbf8abae1d21fa	di/2026/QTR3/form.20260723.idx
2026-12-15T10:43:15Z	2026-12-15T05:43:15	200	780047	44cc822f66fa3577ad141274e30f02d1b111d5fd09e4b7a0fa371ca5f056233b	di/2026/QTR3/form.20260724.idx
2026-12-15T10:43:17Z	2026-12-15T05:43:17	200	798399	a27b76df2015db7159ff9ba4270bbbf59c25268dcde94387f71abaf5c5a68351	di/2026/QTR3/form.20260727.idx
2026-12-15T10:43:18Z	2026-12-15T05:43:18	200	1174318	fd83ff53b628da2dcc1045723d63ad4761da3b9530c16a3b33948ca27976eb7d	di/2026/QTR3/form.20260728.idx
2026-12-15T10:43:18Z	2026-12-15T05:43:18	200	1162553	bba65dd55b946395dc6f7d64eb2749cabb5f9639ae1d9fc65e6330dbc851d969	di/2026/QTR3/form.20260729.idx
2026-12-15T10:43:19Z	2026-12-15T05:43:19	200	1103384	65332c36759c064a11c32d11561c600b7c3bc17992c92649ac400aaf66e0adb7	di/2026/QTR3/form.20260730.idx
2026-12-15T10:43:20Z	2026-12-15T05:43:20	200	1123731	59969e865d03a9071c451cb52f1433ffbb8bed45cdc3c479c65c0e17c62b2a17	di/2026/QTR3/form.20260731.idx
2026-12-15T10:43:20Z	2026-12-15T05:43:20	200	1186817	2a18b281fffb31174ae67812b08a5091917d3a024bca6e71054e52c6ff06b3c8	di/2026/QTR3/form.20260803.idx
2026-12-15T10:43:20Z	2026-12-15T05:43:20	200	1358334	6dc0e24a2f5613b0fe942542068f8c9c1e68a7ff02b544521b556362443a61a5	di/2026/QTR3/form.20260804.idx
2026-12-15T10:43:21Z	2026-12-15T05:43:21	200	1088113	4794f934093d8242ceecbdc8a646a33973dc369571a070946c8369fcc1ae240b	di/2026/QTR3/form.20260805.idx
2026-12-15T10:43:23Z	2026-12-15T05:43:23	200	1334559	163f75c1b47e304ff150e5d266c4e375aafb83e70129e1e9b51bfd6dfedc1ba2	di/2026/QTR3/form.20260806.idx
2026-12-15T10:43:24Z	2026-12-15T05:43:24	200	1191071	fb00a16002ac84d6f72fa9af6dd5fc67eece9c62677c27deb4faa5b984a7f370	di/2026/QTR3/form.20260807.idx
2026-12-15T10:43:25Z	2026-12-15T05:43:25	200	1003818	e03d743ede23f0c9af3b6cf5f181a23c1d1c1603c808df4cd3e916e145583c6b	di/2026/QTR3/form.20260810.idx
2026-12-15T10:43:25Z	2026-12-15T05:43:25	200	1129030	f6883e68e03c02505a8bf2cdddbb2d727415761c89871b4e1a9438fe89479b9f	di/2026/QTR3/form.20260811.idx
2026-12-15T10:43:27Z	2026-12-15T05:43:27	200	1087239	5f52f3c3e2a7540c1a4860d4030a845641a0fd02390d15a09cbe57193ba702c5	di/2026/QTR3/form.20260812.idx
2026-12-15T10:43:27Z	2026-12-15T05:43:27	200	1389521	a082308877c01939422fcda38e959d630cb5e1119414e1d25a14ff3deb2e8ba9	di/2026/QTR3/form.20260813.idx
2026-12-15T10:43:29Z	2026-12-15T05:43:29	200	2170569	016f566ebd67005c0554970907890094687b9f97edb785253d961883faf333b3	di/2026/QTR3/form.20260814.idx
2026-12-15T10:43:32Z	2026-12-15T05:43:32	200	921613	d20950e13bbb60bad423ab854ae39a4dbc7b8f0513cb78f1868573be979f8287	di/2026/QTR3/form.20260817.idx
2026-12-15T10:43:32Z	2026-12-15T05:43:32	200	1081012	c13eb949a41c268457a9b32769d37856778fa6d1893583590f538a5bff4990b2	di/2026/QTR3/form.20260818.idx
2026-12-15T10:43:34Z	2026-12-15T05:43:34	200	861842	3a3bbb3b4a39541428119f2aa47e3f2df9903ab233be40dda8824b2c4ca23e95	di/2026/QTR3/form.20260819.idx
2026-12-15T10:43:34Z	2026-12-15T05:43:34	200	814980	c8239dac18c7db462df2eb41a6f89fa9746a29a47c4821f828b621193c6cefd3	di/2026/QTR3/form.20260820.idx
2026-12-15T10:43:35Z	2026-12-15T05:43:35	200	970887	2f202fbfcc8aabb559facef21e77085cd69783ee9e691812f0a4fa36563d6afc	di/2026/QTR3/form.20260821.idx
2026-12-15T10:43:37Z	2026-12-15T05:43:37	200	1022564	40b557e6e6782c79084c6d7256d81dff8a498ebf8040d9b65f05cdcaeea7f649	di/2026/QTR3/form.20260824.idx
2026-12-15T10:43:39Z	2026-12-15T05:43:39	200	939766	a0abd733ad7ab9f7c2a347cfab7fdbb07e86f075b273dd2b39c8c04072c4e0bf	di/2026/QTR3/form.20260825.idx
2026-12-15T10:43:42Z	2026-12-15T05:43:42	200	1107973	2f478e364b7f1507fac873e63b5422ed4f98b15f692f6abe6a24bccf09490400	di/2026/QTR3/form.20260826.idx
2026-12-15T10:43:42Z	2026-12-15T05:43:42	200	1287806	b1b3b50f6609f28094234eab8701cdd99dc3834d1c928597445fbb336d060fc6	di/2026/QTR3/form.20260827.idx
2026-12-15T10:43:43Z	2026-12-15T05:43:43	200	1443868	68e44d8e4b4c3cdbb0e5c9ba185c6d9d3762181a48ef23addf97b663c40529aa	di/2026/QTR3/form.20260828.idx
2026-12-15T10:43:44Z	2026-12-15T05:43:44	200	1172135	73b283fa823edc6295861741db02cd86d948ef7362e259623c89b061691ffcd6	di/2026/QTR3/form.20260831.idx
2026-12-15T10:43:45Z	2026-12-15T05:43:45	200	1012527	42653755c518e033046af3d4298553fd1509397d2a91e4ab9bfa12128da1c16f	di/2026/QTR3/form.20260901.idx
2026-12-15T10:43:45Z	2026-12-15T05:43:45	200	1023819	d8196946c4252d915e23c473b11c4cdbe544d55a1b200f62cbe5ea9c29149dc1	di/2026/QTR3/form.20260902.idx
2026-12-15T10:43:46Z	2026-12-15T05:43:46	200	930967	f6024fbb4cde64d0f31dc75ce7d1213e2237e9de56c16836276c8cd504aebdee	di/2026/QTR3/form.20260903.idx
2026-12-15T10:43:46Z	2026-12-15T05:43:46	200	776662	5f21d5f7379acc49963ee8308717348d17a9f38f8927409a2875f91aab2bd389	di/2026/QTR3/form.20260904.idx
2026-12-15T10:43:46Z	2026-12-15T05:43:46	403	263	b1331d8b0e39dd98761657a816cbd54d972527b77921986c4af3947c0532f222	di/2026/QTR3/form.20260907.idx
2026-12-15T10:43:47Z	2026-12-15T05:43:47	200	800561	86f94d56082850b0f085d4656ea88f18a3c14193d7db636c9fe684784d9edd51	di/2026/QTR3/form.20260908.idx
2026-12-15T10:43:47Z	2026-12-15T05:43:47	200	709041	601483b78944a63cba0fff5092105d2132eaadf841053b968d3896d8f2c2b848	di/2026/QTR3/form.20260909.idx
2026-12-15T10:43:48Z	2026-12-15T05:43:48	200	752764	13952a6df12bda2957af03ec7ea3a5f0f21e99240eb656239b060af7b148572c	di/2026/QTR3/form.20260910.idx
2026-12-15T10:43:50Z	2026-12-15T05:43:50	200	737184	8657399957d72ef5d8dba84fbc22c4fc968d290840867ef96640d5191ad3431f	di/2026/QTR3/form.20260911.idx
2026-12-15T10:43:50Z	2026-12-15T05:43:50	200	775388	c2061c7247124295e90f1c63096f126d5c3a8a120b6a3afa9ef0071f4d09dfa9	di/2026/QTR3/form.20260914.idx
2026-12-15T10:43:51Z	2026-12-15T05:43:51	200	839025	7a63ffdaa007a2f16faa6259fb38b96f7c64d1042cf1d71f1f1806f58638512f	di/2026/QTR3/form.20260915.idx
2026-12-15T10:43:51Z	2026-12-15T05:43:51	200	704731	d0118ed09cd808d38ed9e04a4b24f4d244ee7e9f38f5e55d9db1a3a6a70d0f9c	di/2026/QTR3/form.20260916.idx
2026-12-15T10:43:52Z	2026-12-15T05:43:52	200	808298	181548f6e46d9cd78c87a3e415dd07c53c7ed96760e5e3084ea4eca6e015c272	di/2026/QTR3/form.20260917.idx
2026-12-15T10:43:52Z	2026-12-15T05:43:52	200	744263	2cb2440b94581054a84645c9f7e3347fcf20e1ef581aa6e36ed5cb05323e94d9	di/2026/QTR3/form.20260918.idx
2026-12-15T10:43:53Z	2026-12-15T05:43:53	200	558749	c9c780a661e7d1d4ab29847a17776bd4f21d07a9c40cb0b9601bc93ae89c3cbb	di/2026/QTR3/form.20260921.idx
2026-12-15T10:43:53Z	2026-12-15T05:43:53	200	663678	f8d0b15b56fb59d09630fcb918238538425772000b2b8de9bdc81f802b32bdc0	di/2026/QTR3/form.20260922.idx
2026-12-15T10:43:54Z	2026-12-15T05:43:54	200	630335	794bb9ca1d96984ea6412493681a25da26d280fd493839f61c6484dd3e443bf6	di/2026/QTR3/form.20260923.idx
2026-12-15T10:43:54Z	2026-12-15T05:43:54	200	720324	ad9787cdc041165fe82da512ba547b78678d2c52e3e3038f24604c4b32c170c6	di/2026/QTR3/form.20260924.idx
2026-12-15T10:43:55Z	2026-12-15T05:43:55	200	858789	f7962a73b80234608c45f53cc5aac19b2374d5085e3fa73aa262448dce6d10a5	di/2026/QTR3/form.20260925.idx
2026-12-15T10:43:55Z	2026-12-15T05:43:55	200	990904	7157b94453a49941f09115f7f8f8a12cf63b573e02ce1b3b1b6e82bb8935a216	di/2026/QTR3/form.20260928.idx
2026-12-15T10:43:56Z	2026-12-15T05:43:56	200	1116348	a07b10b9d83271da002091855ba751bfc104d0c24957de6fa865732faed3c2fd	di/2026/QTR3/form.20260929.idx
2026-12-15T10:43:57Z	2026-12-15T05:43:57	200	699971	1cfdb33846031f63d101f5efc8cb3286ba355051094254f7cffabb257762ac40	di/2026/QTR3/form.20260930.idx
2026-12-15T10:43:57Z	2026-12-15T05:43:57	200	1076081	fbf26111e66b2bda8eb097b9b6575aa4dc3e3121a5c80961723b7c8dca4cb1f1	di/2026/QTR4/form.20261001.idx
2026-12-15T10:43:58Z	2026-12-15T05:43:58	200	1393682	1014527677368ba6a6f0319c0bf8a4b6041678ef5f5a625b0b1ae4b960ead2e4	di/2026/QTR4/form.20261002.idx
2026-12-15T10:43:58Z	2026-12-15T05:43:58	200	951571	c170a25cdb207bd69fd1bbc6adf10f7edf01555c0b888222b55563a4e5fe0fa8	di/2026/QTR4/form.20261005.idx
2026-12-15T10:43:59Z	2026-12-15T05:43:59	200	682020	f5ec796d2c8066e35a52a2dc39e53efbe04f3215c6b5ecb210703962f06bf177	di/2026/QTR4/form.20261006.idx
2026-12-15T10:44:00Z	2026-12-15T05:44:00	200	615324	dbf68c2cfdde34c3e249b5cde998df40a9612d871600a1e81758a434726a1eb5	di/2026/QTR4/form.20261007.idx
2026-12-15T10:44:00Z	2026-12-15T05:44:00	200	621982	560e87541e94edc5bf56932f04b5f5ceeacd99226ec4acd51e67962987688fc2	di/2026/QTR4/form.20261008.idx
2026-12-15T10:44:01Z	2026-12-15T05:44:01	200	626694	385793e747ef3184713ee25334c497ec7e894be944e1df72a10036fac3a4f5a6	di/2026/QTR4/form.20261009.idx
2026-12-15T10:44:01Z	2026-12-15T05:44:01	403	263	69049005dbadcd56014177143ffe5a8a81c35bbed3cdc69a9dae4e3d9abe0f50	di/2026/QTR4/form.20261012.idx
2026-12-15T10:44:02Z	2026-12-15T05:44:02	200	883215	6caff2586d7fe712915af82121192fd88f30e17614250d8d19846893ed45941f	di/2026/QTR4/form.20261013.idx
2026-12-15T10:44:02Z	2026-12-15T05:44:02	200	627391	a17f0a1aaba0d1b6dad96d521a48cbe0b7f83930b411c1c6833197e34d5e1918	di/2026/QTR4/form.20261014.idx
2026-12-15T10:44:03Z	2026-12-15T05:44:03	200	711380	d8203c56843bf96b33dc806efa8a6bd523701aa67d653da6112fa0469b93eaef	di/2026/QTR4/form.20261015.idx
2026-12-15T10:44:03Z	2026-12-15T05:44:03	200	646408	661e769fd8a71cb5e0ee4ebd90e893a79aaaa9f101bb01c4b2beec538bfd2a30	di/2026/QTR4/form.20261016.idx
2026-12-15T10:44:04Z	2026-12-15T05:44:04	200	674725	74b63b247a2a8e0ba3f54edc5436898108381586fcf5421a11705ba2b99f6be5	di/2026/QTR4/form.20261019.idx
2026-12-15T10:44:04Z	2026-12-15T05:44:04	200	696609	143936fa17d5dc8a66d88f90d207b2c04d1fff612c9b53b96fe7588bd2d9b62b	di/2026/QTR4/form.20261020.idx
2026-12-15T10:44:05Z	2026-12-15T05:44:05	200	639706	8d063de03864c3eaa6d81241812070fccbbe7907e27763b13d5ffa8f8497d352	di/2026/QTR4/form.20261021.idx
2026-12-15T10:44:05Z	2026-12-15T05:44:05	200	604868	483df85a913b9a3dc621ab953b062f496484b378838f28eee8f90cb4a68f88eb	di/2026/QTR4/form.20261022.idx
2026-12-15T10:44:06Z	2026-12-15T05:44:06	200	663978	488d649bf83c7196636ce771b6e760209852d996bbe6e042a12452a2a18cea64	di/2026/QTR4/form.20261023.idx
2026-12-15T10:44:07Z	2026-12-15T05:44:07	200	690290	1e35f092e876782b0bead25692553ea5aa6a5c41dc90b1868934470e0bb5a787	di/2026/QTR4/form.20261026.idx
2026-12-15T10:44:08Z	2026-12-15T05:44:08	200	987517	1a0b77df59b0d10f1e4342ab9f9e4f958b0da4d0851b1c3f2b71abb075acd0c5	di/2026/QTR4/form.20261027.idx
2026-12-15T10:44:09Z	2026-12-15T05:44:09	200	871147	6c449dca606cbb6ee4df53b8094aadd29bea0f12ed4bb825f5f907615d9abfd5	di/2026/QTR4/form.20261028.idx
2026-12-15T10:44:10Z	2026-12-15T05:44:10	200	1081045	91b9d003920bc7d5c19f0f8e39ef0165fec669459dc676f99a4b63b3e970cbcf	di/2026/QTR4/form.20261029.idx
2026-12-15T10:44:10Z	2026-12-15T05:44:10	200	1160110	01dbdb714dc5f6ef178b045de323c1485988c3b8666e7a73f176088c0b33b653	di/2026/QTR4/form.20261030.idx
2026-12-15T10:44:11Z	2026-12-15T05:44:11	200	10435	369c6ce516f683335b9a66db9a782c0ab2774697ddb3d805e072b709c0cdeb15	d/1404281/000119312526349314/0001193125-26-349314-index.htm
2026-12-15T10:44:11Z	2026-12-15T05:44:11	200	430027	333f64c6320332505d80730a3c61d041f4df39cd05a5162faa7c37ea0cac8ac6	d/1404281/0001193125-26-349170.txt
2026-12-15T10:44:12Z	2026-12-15T05:44:12	200	2870990	9b01eba4cb05709960aa8de984a59473f4384e5dd4b27b33119e47e704e64386	d/1404281/000119312526349314/eldn-20260630.htm
2026-12-15T10:44:13Z	2026-12-15T05:44:13	200	12031	57e40d9ace397f1d0e81b0d21a78a9ab58abafc2bc79a1719df5bc6af276f2f6	d/1047340/000104734026000042/0001047340-26-000042-index.htm
2026-12-15T10:44:13Z	2026-12-15T05:44:13	200	786786	26ca4055d1a9d0827f91a6e3695acc4413a9201d11b4937badf5ca8e56252f20	d/1047340/0001047340-26-000039.txt
2026-12-15T10:44:14Z	2026-12-15T05:44:14	200	1891812	440944bcfbe7da3a59014c59afd345eefe66b8013ef65975a332ac71b697e909	d/1047340/0001047340-26-000033.txt
2026-12-15T10:44:15Z	2026-12-15T05:44:15	200	1719813	14d8a5dd3ae9b8415aa4f35fa099fd03dc2c89a8705b8b28a333606f4b2e248f	d/1047340/000104734026000042/fdp-20260626.htm
2026-12-15T10:44:15Z	2026-12-15T05:44:15	200	11770	06002814eddadd7520a8d07975e155dd5b3ec1650878c16b9b2d5dfab1bdc5b5	d/861842/000143774926026554/0001437749-26-026554-index.htm
2026-12-15T10:44:15Z	2026-12-15T05:44:15	200	12323	724f38cdec27aa9f95b9f8425bd6cd8b233127580ea314b245912e043540cf4a	d/49196/000004919626000090/0000049196-26-000090-index.htm
2026-12-15T10:44:16Z	2026-12-15T05:44:16	200	12500	e5fe901e1b0dd4add2ecfbbe4fda3546e4abf21c8ebf36d3bd745436e41d5a87	d/1393883/000139388326000108/0001393883-26-000108-index.htm
2026-12-15T10:44:16Z	2026-12-15T05:44:16	200	1064300	36c531f6d4f5366528a25d31022ddbd6dd944cdf8860d345d5c79fb83a81b3c4	d/1393883/0001393883-26-000106.txt
2026-12-15T10:44:19Z	2026-12-15T05:44:19	200	1783712	9ebdc8eb4267999366f72b57ce93e8f4145878150526c93a55d20c5e54cee0c9	d/1393883/000139388326000108/dhx-20260630.htm
2026-12-15T10:44:19Z	2026-12-15T05:44:19	200	10313	033144ee17321b9174005887a9709b1254db699136f2d67297317d70dff23b4b	d/1590877/000119312526336725/0001193125-26-336725-index.htm
2026-12-15T10:44:20Z	2026-12-15T05:44:20	200	574068	95900dce9d0bf604575197f7b494892e0cc0e59c5ca9160427dc32f74fbd082f	d/1590877/0001193125-26-336716.txt
2026-12-15T10:44:20Z	2026-12-15T05:44:20	200	495424	04e2a97e1f0f55fc69b3818da7e4c953fbacabc8e553c27aced0b09f79f8f44a	d/1590877/0001193125-26-308342.txt
2026-12-15T10:44:21Z	2026-12-15T05:44:21	200	3511932	65627a7e43110ca0d02e1c7ca95aca4bee850145928107e9003f5754b6c9a950	d/1590877/000119312526336725/rgnx-20260630.htm
2026-12-15T10:44:22Z	2026-12-15T05:44:22	200	13327	9aba1a2574eafdd4b0ccbc42a4eaec9bfdda8a7e875e3592a9cde1548cc21d81	d/1694028/000169402826000062/0001694028-26-000062-index.htm
2026-12-15T10:44:22Z	2026-12-15T05:44:22	200	630358	d8cce0bec724b2c1dc15e97b2540b94166212135c5a00d0a97afea898f01063c	d/1694028/0001694028-26-000055.txt
2026-12-15T10:44:23Z	2026-12-15T05:44:23	200	1272373	1dcdff9c2421dd9c42871886b1cebc32b2fc278652a3c928141c926cc73d5116	d/1694028/000169402826000062/lbrt-20260930.htm
2026-12-15T10:44:24Z	2026-12-15T05:44:24	200	13149	c15a3d15d4ea64cd2e976ac81bd744aa5c1423422ae1e160609cb647372f7367	d/1826000/000182600026000048/0001826000-26-000048-index.htm
2026-12-15T10:44:24Z	2026-12-15T05:44:24	200	540674	4a104b0c32847803d4599d851fdb7657640b738b7d1bfdadcbc2260ad8c41396	d/1826000/0001826000-26-000050.txt
2026-12-15T10:44:26Z	2026-12-15T05:44:26	200	206103	1121af6d60ecd5c9989981acf9a1565025582a8df2770d76bc201dcb5eb79c5c	d/1826000/0001104659-26-091071.txt
2026-12-15T10:44:29Z	2026-12-15T05:44:29	200	528082	efb043f4aed09b096e12b2bdb5a230271b680365c4535c5f88910ca5b906ca14	d/1826000/0001104659-26-088410.txt
2026-12-15T10:44:30Z	2026-12-15T05:44:30	200	11879	e19e286b0fb6f667432a4f2b4c687e4be6cb4eb491447e1c9efd79ba12c3e7ae	d/750574/000119312526345021/0001193125-26-345021-index.htm
2026-12-15T10:44:30Z	2026-12-15T05:44:30	200	10279	d73a6d0bb91826baeee6379f1be96e4b2f5a00277ba4bf0f62bd62195cf86d1c	d/1394056/000119312526435152/0001193125-26-435152-index.htm
2026-12-15T10:44:31Z	2026-12-15T05:44:31	200	2491318	a92bdcb52f885165d4c557d301a440fc6767b681019056512326f865ba620dd2	d/1394056/0001193125-26-435262.txt
2026-12-15T10:44:32Z	2026-12-15T05:44:32	200	1283160	795df867426e02532192783388a102d854bd146376f847dbf2bd8e264a0a20e6	d/1394056/0001193125-26-435175.txt
2026-12-15T10:44:34Z	2026-12-15T05:44:34	200	11882	40cb3445b8c4a92dde3d668388d59afc17e454a519a80f0214f9a7ff26c952cc	d/927628/000092762826000089/0000927628-26-000089-index.htm
2026-12-15T10:44:34Z	2026-12-15T05:44:34	200	10025	d278deb39b046499c1cbeb1ec7e556c890b2f5e914266186a1934030109ec574	d/1598646/000119312526339171/0001193125-26-339171-index.htm
2026-12-15T10:44:34Z	2026-12-15T05:44:34	200	239042	a8820ed5b97b58ee0007224d3266364e356568b7222f12666dfb1a75e4894a39	d/1598646/0001193125-26-339147.txt
2026-12-15T10:44:35Z	2026-12-15T05:44:35	200	1867367	06f41c84c264d48d1107014ea9872bd5ea846c4f2673932fafd7914e42d37a91	d/1598646/000119312526339171/nerv-20260630.htm
2026-12-15T10:44:35Z	2026-12-15T05:44:35	200	12074	3defb16d92eda6dafcb8488fdf87fd02279a302225c76acd45e27602f721f611	d/916789/000091678926000096/0000916789-26-000096-index.htm
2026-12-15T10:44:36Z	2026-12-15T05:44:36	200	887400	bfe7d1de5c091bef1d05cb1cce8f3c8149804caa96956d6201baa61493aaa98e	d/916789/0000916789-26-000094.txt
2026-12-15T10:44:37Z	2026-12-15T05:44:37	200	1293719	b98c2396f9b6d21f56c4cdfbecf527a1752ca58f88fed058bbd6dcd70f700456	d/916789/000091678926000096/hele-20260531.htm
2026-12-15T10:44:37Z	2026-12-15T05:44:37	200	41793	7993c61c087e13020f6d6908622c26bec650b09845520335264396622079555b	d/788816/000078881626000046/0000788816-26-000046-index.htm
2026-12-15T10:44:38Z	2026-12-15T05:44:38	200	125552	09223d42d19870684ca114073448668f80a18007ff155cdd6aee2f0673c68ea5	d/788816/0000788816-26-000040.txt
2026-12-15T10:44:38Z	2026-12-15T05:44:38	200	13184	00e4ff425e350503f62745c5888ac4c2379fdd69414dd791ac7018dc4ece5a05	d/1735707/000173570726000034/0001735707-26-000034-index.htm
2026-12-15T10:44:38Z	2026-12-15T05:44:38	200	607574	eeeb92145769b1d452b4db0123b063a444385786ab5e70084e0edb8a3bf7c99e	d/1735707/0001735707-26-000033.txt
2026-12-15T10:44:39Z	2026-12-15T05:44:39	200	247073	fc28163720ebff34451b3872f0d749639cbb7d25ebac3723ba688dbfa5e1c631	d/1735707/0000950157-26-001131.txt
2026-12-15T10:44:40Z	2026-12-15T05:44:40	200	1553832	9ca2aa98409eb3303e9b2ca73491b9f0575d5af6591d5fc3aafde3282f38eafc	d/1735707/000173570726000034/gtx-20260930.htm
2026-12-15T10:44:40Z	2026-12-15T05:44:40	200	13845	a33bf1332c28ca4496ae1c5bf96ad2b11e92d7388d0c569b5791f6ffe5b75184	d/1533615/000110465926093347/0001104659-26-093347-index.htm
2026-12-15T10:44:41Z	2026-12-15T05:44:41	200	11419	cf33491f7c775ebe76ecc4cc0e4ecf34af44ba7c26510d218607fd602635e19f	d/1868516/000110465926097005/0001104659-26-097005-index.htm
2026-12-15T10:44:41Z	2026-12-15T05:44:41	200	11852	849fac8d9c98549353754eaacf1a5f9924f397d5d1100e84a77ef6bf0bb59b06	d/1316944/000131694426000134/0001316944-26-000134-index.htm
2026-12-15T10:44:41Z	2026-12-15T05:44:41	200	11678	16fd40e1a38ca9648cf7784455426c96fdaa9f381e7798d5672590ffccbf5e2b	d/1035983/000110465926118159/0001104659-26-118159-index.htm
2026-12-15T10:44:42Z	2026-12-15T05:44:42	200	681028	52c3593207cae52de48b9acaa02888d83a0b1d0adda72d798a595b4f61dfe86a	d/1035983/0001104659-26-118156.txt
2026-12-15T10:44:42Z	2026-12-15T05:44:42	200	227486	f289894e840ad08660310b69f94e0457cec43248e7b26132b9b04fba6e673a72	d/1035983/0001104659-26-118149.txt
2026-12-15T10:44:42Z	2026-12-15T05:44:42	200	2119781	5926c54d5b8e8325b5208cba5baeb24058734d24eb82c45f684a3cdc331f84ce	d/1035983/000110465926118159/fix-20260930x10q.htm
2026-12-15T10:44:43Z	2026-12-15T05:44:43	200	19736	9bbeefeebb8386b2074d40623adbadaa48b7f4f3bb5c583a806b5fa7413a7690	d/821130/000082113026000046/0000821130-26-000046-index.htm
2026-12-15T10:44:44Z	2026-12-15T05:44:44	200	1088700	6e9f065407356947ae252432977fbfccfc702cdda555e967fd3b39f243d6f064	d/821130/0000821130-26-000045.txt
2026-12-15T10:44:44Z	2026-12-15T05:44:44	200	1119974	282e1dfbe1617779bc39fe5e02ac823806e78c5f91abb8cd9da0c37add742b9a	d/821130/000082113026000046/ad-20260630.htm
2026-12-15T10:44:45Z	2026-12-15T05:44:45	200	11561	59f35694411ad7a1f5d64dfccb4d806e7cdd8214aa322e15467b304d4ba01a9b	d/1856365/000185636526000106/0001856365-26-000106-index.htm
2026-12-15T10:44:45Z	2026-12-15T05:44:45	200	28807	5d7d06ff524e279a2ae17baa6ca255523df6996b64c005f058507dc8ad9c9735	d/1309108/000130910826000043/0001309108-26-000043-index.htm
2026-12-15T10:44:46Z	2026-12-15T05:44:46	200	8116461	e63f51078593349f3edee40d14e66606ef7005ddc1f4453e1a06c858fc91015c	d/1309108/0001309108-26-000039.txt
2026-12-15T10:44:47Z	2026-12-15T05:44:47	200	2556925	c00415108068a0b1f75d8caf925137081156b3d8a094fef72839295e1b39ab8a	d/1309108/000130910826000043/wex-20260930.htm
2026-12-15T10:44:47Z	2026-12-15T05:44:47	200	11704	152ef14a21f500479bfc2484b4dd9fa617da88e44e531078eca24d635fc03530	d/2007825/000162828026057508/0001628280-26-057508-index.htm
2026-12-15T10:44:48Z	2026-12-15T05:44:48	200	471655	d3e09a25871d16dfd3bb57e215a407415700c97be3a68211518b01edf758cc98	d/2007825/0001628280-26-056222.txt
2026-12-15T10:44:48Z	2026-12-15T05:44:48	200	1924420	762f3c8f67bb0fb128866281df029e9f145963cb1aaf823721821a0ce1c8cb2b	d/2007825/000162828026057508/infq-20260630.htm
2026-12-15T10:44:49Z	2026-12-15T05:44:49	200	12352	7cdeae6dcef9bcbd5a4fb2a6f74e4728fbd282a635e3d0ceafa42fb147133f68	d/1873835/000149315226036643/0001493152-26-036643-index.htm
2026-12-15T10:44:49Z	2026-12-15T05:44:49	200	197069	b2c27963599e83ebcc52af190b15f83b265b5d7c4a2f87b59ebe3ce6b0ee87ad	d/1873835/0001493152-26-033829.txt
2026-12-15T10:44:51Z	2026-12-15T05:44:51	200	11595	3a2fd231b385812987bdd14ea348fe37520670b29ca2dfcf38557b7f3420ae02	d/737468/000073746826000114/0000737468-26-000114-index.htm
2026-12-15T10:44:51Z	2026-12-15T05:44:51	200	11607	09dc76e482dc19c4832e18b67ee0f63eeb29f6347240800f9b8856d6828c3fd6	d/791963/000162828026068450/0001628280-26-068450-index.htm
2026-12-15T10:44:51Z	2026-12-15T05:44:51	200	11178	4c69a7a88aaf17879b62368024c76a9165a34028fe99aa76d7afda7b7fdba2b8	d/1077183/000107718326000059/0001077183-26-000059-index.htm
2026-12-15T10:44:52Z	2026-12-15T05:44:52	200	727818	46f77c6bf54cb8f66de4c2d196a2f3db4e12428a1c10ece81c98347c712eeb2c	d/1077183/0001077183-26-000058.txt
2026-12-15T10:44:52Z	2026-12-15T05:44:52	200	192604	2a6ae05c2be36282e0866cd64ebbdf3a483044af1d54e179ba96052f6de29f3b	d/1077183/0001077183-26-000045.txt
2026-12-15T10:44:53Z	2026-12-15T05:44:53	200	1438518	f1d16c625fe6360ea67f9f1e11f590404a319ff53d3ddc3eaade3c2425ebd9b0	d/1077183/000107718326000059/neo-20260630.htm
2026-12-15T10:44:53Z	2026-12-15T05:44:53	200	11318	3d5acef4e0a03e36ba20cc12fbdd4b6f0fa26bdb8766e2e2f30e4b81e0e4324b	d/1085913/000114036126031718/0001140361-26-031718-index.htm
2026-12-15T10:44:54Z	2026-12-15T05:44:54	200	10378	5701ff0814a0f265f0f73b0b9415207e1e28e5496d5fd7583d0d61c96250caaa	d/1819133/000119312526343424/0001193125-26-343424-index.htm
2026-12-15T10:44:54Z	2026-12-15T05:44:54	200	154167	3a65db70daa7df6825adc4f5435d23fa88055038abc987b36a1798b5d13ac465	d/1819133/0001193125-26-344997.txt
2026-12-15T10:44:55Z	2026-12-15T05:44:55	200	405066	d469113bd1c5f096fee7db1a894e6f008ae846a36fbb2a9adaf9cd0669ab7fb3	d/1819133/0001193125-26-343434.txt
2026-12-15T10:44:56Z	2026-12-15T05:44:56	200	143211	ecc51ac33358ac71e47f47fecaf9885dfe7138f9df3efd798096839930bdb8f5	d/1819133/0001193125-26-338480.txt
2026-12-15T10:44:56Z	2026-12-15T05:44:56	200	11585	153eec41c8d4a64513a5bb2ec2989a5864bd37a181ad01af7600c1afc588b529	d/1680367/000162828026055483/0001628280-26-055483-index.htm
2026-12-15T10:44:56Z	2026-12-15T05:44:56	200	264333	de3bff9ec67fccdb74cc92da852090ac5f18409abc5f13c471b53fa68632e65c	d/1680367/0001628280-26-055484.txt
2026-12-15T10:44:57Z	2026-12-15T05:44:57	200	12129	b12008d88e6b2fdf1ee67a9beaf9ef0b7bd1f894ffea14460a9f017fd24da959	d/7084/000000708426000042/0000007084-26-000042-index.htm
2026-12-15T10:44:58Z	2026-12-15T05:44:58	200	1061506	97a84e7e361d3d9aaa20c3c9d167d92ecd7265b326765a1f03fdfeadd7be7ae5	d/7084/0000007084-26-000040.txt
2026-12-15T10:44:58Z	2026-12-15T05:44:58	200	301539	b7b36f3ae20cbd55ea64f07eedcde8633c1098e55d3a1cd900ce546f1cbf4616	d/7084/0001193125-26-314103.txt
2026-12-15T10:44:59Z	2026-12-15T05:44:59	200	2300172	fcb2fc9abaade39e9665be4a26be8fa71c8fdac8ba5fefc71f1334bb4081e237	d/7084/000000708426000042/adm-20260630.htm
2026-12-15T10:45:00Z	2026-12-15T05:45:00	200	11908	95782595d18c30eb521e3a8ca7f84413bf5fe72b35252dede5ca7ae767cd9dea	d/913142/000091314226000042/0000913142-26-000042-index.htm
2026-12-15T10:45:00Z	2026-12-15T05:45:00	200	477484	751026f3df8039ad7d69867aa51ade814b2a30fe60f6fb9bd157fdc370c5a7fa	d/913142/0000913142-26-000039.txt
2026-12-15T10:45:00Z	2026-12-15T05:45:00	200	1223488	03beb7fe4f78d20e9092e2fd2ef50b937eb0b4a2d487c5e1860b07a56075bf57	d/913142/000091314226000042/bdc-20260927.htm
2026-12-15T10:45:01Z	2026-12-15T05:45:01	200	11256	27873cf048714e41057dd6c8ced11f223e0b239026dd6a6cc0e21aa4b67a4570	d/1698022/000143774926027027/0001437749-26-027027-index.htm
2026-12-15T10:45:02Z	2026-12-15T05:45:02	200	21821	2728a743ebaa20308cef28d24295e859e6fd94f0b3d74de9882058dc3220cc7f	d/1035443/000103544326000076/0001035443-26-000076-index.htm
2026-12-15T10:45:03Z	2026-12-15T05:45:03	200	11520	08f1953439751c7e8d07528b64f9f40c750a8c2d7728ee661a275250f8015260	d/2109150/000162828026067448/0001628280-26-067448-index.htm
2026-12-15T10:45:03Z	2026-12-15T05:45:03	200	7141245	6c568bd3ec4efecf79a9e00d4dc37c7a9789373499f5deece340213de778e783	d/2109150/0001628280-26-067394.txt
2026-12-15T10:45:09Z	2026-12-15T05:45:09	200	2436454	705b04155d96761f18c72acb76c7750e60a52b56b88b288bef321a614f65cad7	d/2109150/000162828026067448/inio-20260930.htm
2026-12-15T10:45:10Z	2026-12-15T05:45:10	200	10024	6932506fdc39aae02e585328774d136f596bcba09d18359e83ca64276ee5675f	d/1835579/000119312526333920/0001193125-26-333920-index.htm
2026-12-15T10:45:11Z	2026-12-15T05:45:11	200	256310	19cad4e316b54c4629303673a065f0ba12ba40a8517dc3714ca5b9702096addf	d/1835579/0001193125-26-333912.txt
2026-12-15T10:45:11Z	2026-12-15T05:45:11	200	313111	4f49e6d11c7d6a5d99223696c81218b518e13b7246f3e37fef07801ecd7a51c8	d/1835579/0001193125-26-314167.txt
2026-12-15T10:45:12Z	2026-12-15T05:45:12	200	2804760	831700676631137b7d4dca65a1e01f08388241e9681b4a08ff31eecc1aa0f4ae	d/1835579/000119312526333920/ima-20260630.htm
2026-12-15T10:45:13Z	2026-12-15T05:45:13	200	11828	3dedef2c60821682d8e492f8d2aebf13fb96b479611f9a02d4bd0f12436f7ad4	d/1001115/000143774926026485/0001437749-26-026485-index.htm
2026-12-15T10:45:14Z	2026-12-15T05:45:14	200	616849	8dbaf9ad223f240a717eccd41d2f8b5c3bed46f4c812c7d081bda209d1b6235c	d/1001115/0001437749-26-026445.txt
2026-12-15T10:45:16Z	2026-12-15T05:45:16	200	1517610	70c6f083f4e4aaf5fcf6d2df83fdd9b64a79cdfa3ac7c8635434b7cb2da7b4d7	d/1001115/000143774926026485/geos20260630_10q.htm
2026-12-15T10:45:16Z	2026-12-15T05:45:16	200	11962	e4baaea4986c38d1cc460895955e2a980117999d2ceb5877af13bbffc0e06fb2	d/921738/000092173826000022/0000921738-26-000022-index.htm
2026-12-15T10:45:17Z	2026-12-15T05:45:17	200	498190	100a62ea540a38f45ac2d6d1e2c159e53d01cc37ef29466c76d7415410bd9bad	d/921738/0000921738-26-000019.txt
2026-12-15T10:45:17Z	2026-12-15T05:45:17	200	2423983	c104b99c3859563dbaa662ccc52ec2397cb8eefb192b294f9e14a2b4ed25179a	d/921738/000092173826000022/penn-20260630.htm
2026-12-15T10:45:18Z	2026-12-15T05:45:18	200	14457	89a3372f050c5d1ceba8d4e61f5026879af31b358dc428d199cbb04e4bb25e55	d/1048911/000104891126000131/0001048911-26-000131-index.htm
2026-12-15T10:45:19Z	2026-12-15T05:45:19	200	943655	45907d7a04f3a6f466020667be087354c8c1e29b04d2efdc07bf72eebb2d695a	d/1048911/0001048911-26-000128.txt
2026-12-15T10:45:19Z	2026-12-15T05:45:19	200	678750	b6a50384c3655822f979d5b2410571738f723b0786e999fb6957a5c026354fa3	d/1048911/0001048911-26-000126.txt
2026-12-15T10:45:19Z	2026-12-15T05:45:19	200	330094	c7defc4c7f14f29b54246fe1e1d1712d0f38038b8fad5719a9aac4accb3ab409	d/1048911/0001104659-26-118604.txt
2026-12-15T10:45:20Z	2026-12-15T05:45:20	200	1814186	3337bacd979a6c69c15b6ef167bf71116faf205665415f1fb0baaad131aa5332	d/1048911/000104891126000131/fdx-20260930.htm
2026-12-15T10:45:20Z	2026-12-15T05:45:20	200	12500	04971480de88fe960d1728b41f9be4cd7af2925f14dd0fac43f3571caa5ec967	d/903651/000110465926092021/0001104659-26-092021-index.htm
2026-12-15T10:45:21Z	2026-12-15T05:45:21	200	532159	6cc08e49693a6491cb683e08b659fe60cffef49584908e4c2662dec8133609cb	d/903651/0001104659-26-092133.txt
2026-12-15T10:45:22Z	2026-12-15T05:45:22	200	384303	82900fc24e2cb69eb64d927ca00c0add756d07a861d0ec132e35d74960518c88	d/903651/0001104659-26-092010.txt
2026-12-15T10:45:23Z	2026-12-15T05:45:23	200	2193573	26d7fec179a41bcf9391ce074d1cda3b5dff03bae812fbbca535dd0b271b1176	d/903651/000110465926092021/inod-20260630x10q.htm
2026-12-15T10:45:24Z	2026-12-15T05:45:24	200	11741	2286268f44234879736473f1279573176304bed5ca6d8d07d23f2c87337f3c9f	d/1075415/000107541526000030/0001075415-26-000030-index.htm
2026-12-15T10:45:24Z	2026-12-15T05:45:24	200	12257	15871ab5ccaafdb98aecb70edc708351aa8a1fa6cce2726df19574f4ea18a8f6	d/1934850/000193485026000085/0001934850-26-000085-index.htm
2026-12-15T10:45:24Z	2026-12-15T05:45:24	200	11663	e7b62104f4d0141fe2b056d768a81625e339ba1fadf3e35f6ceaadcb96593911	d/1512922/000149315226038477/0001493152-26-038477-index.htm
2026-12-15T10:45:24Z	2026-12-15T05:45:24	200	410158	c2331bec56e51b716d1804917125d6d33f43b1d9612ec88974e63bf38af4dbf8	d/1512922/0001493152-26-035053.txt
2026-12-15T10:45:25Z	2026-12-15T05:45:25	200	542990	0ab846b3f3c2b87ed07fc9a0649c7d8e1a950f2ad70f1cf01ecb32fbfb6c6b74	d/1512922/0001493152-26-034762.txt
2026-12-15T10:45:26Z	2026-12-15T05:45:26	200	11072	6c9e849b178ba807d2bf6069187533ce39a32512cfd3e7a1cc104ef6436b2ea6	d/1658551/000119312526336682/0001193125-26-336682-index.htm
2026-12-15T10:45:26Z	2026-12-15T05:45:26	200	353229	738c174701fb584289a5945c281ce8ba6ad002bfda7d72405b88858011dba952	d/1658551/0001193125-26-336670.txt
2026-12-15T10:45:27Z	2026-12-15T05:45:27	200	2694900	15f6e9ba0dab823dfc4b4ee1f10e0370092abda7cae6c487cc161f54ee6d19fa	d/1658551/000119312526336682/amlx-20260630.htm
2026-12-15T10:45:28Z	2026-12-15T05:45:28	200	11711	d4f89edaf9fc625c4be2043e41a09f4ee7453f94e754a81fa1ed413b91d81eb9	d/1750704/000175070426000022/0001750704-26-000022-index.htm
2026-12-15T10:45:28Z	2026-12-15T05:45:28	200	455893	d44e89ba022c9791a647d5e6fdaa81a1639dfc2d1f2106682c6b7ba61f15732e	d/1750704/0001750704-26-000018.txt
2026-12-15T10:45:29Z	2026-12-15T05:45:29	200	2137809	4b00743812b392adb9f12d8af5009ee5f17e76857ea36a557f0d91e850dacc87	d/1750704/000175070426000022/hawk-20260630.htm
2026-12-15T10:45:30Z	2026-12-15T05:45:30	200	12010	d91af9ac1e7172808b2008619defde684044aca4238a64b5b326b37fcb38bf49	d/744452/000110465926095910/0001104659-26-095910-index.htm
2026-12-15T10:45:30Z	2026-12-15T05:45:30	200	11613	fddd0f1c20c8f31fcb37aa22ed7b3f7d41c738858c7bc7e94c2d303d7075cb46	d/1679788/000167978826000122/0001679788-26-000122-index.htm
2026-12-15T10:45:30Z	2026-12-15T05:45:30	200	11909	ed1bdc62f9bfe0cb9a6a4a2af9498ced7df9aeb57567750d9b5d3a628770b25b	d/1554818/000168316826006478/0001683168-26-006478-index.htm
2026-12-15T10:45:30Z	2026-12-15T05:45:30	200	621441	eb9213eeb868d86575fce2bf0b001f48ab39a2218d53393ef7b58143acb50bfd	d/1554818/0001683168-26-005735.txt
2026-12-15T10:45:31Z	2026-12-15T05:45:31	200	11808	8c6af79bee80979d030116574e38c0856d770b48bf80456bf2c8ef9599b0b97c	d/887905/000110465926091183/0001104659-26-091183-index.htm
2026-12-15T10:45:31Z	2026-12-15T05:45:31	200	13586	8d60c1836a62b36d4ef3bc27c1a4ebe907de370ed9ea68573778c2dca397c3e4	d/1718500/000152013826000360/0001520138-26-000360-index.htm
2026-12-15T10:45:32Z	2026-12-15T05:45:32	200	336898	4f163601a926f1eab5058165e93f1efc0b823a7b230c8eddb54543f84d50b1c8	d/1718500/0001520138-26-000361.txt
2026-12-15T10:45:34Z	2026-12-15T05:45:34	200	11568	4f4ec256f8ff3fbeef805d7e75146ecbee1b036a47e47814f191055eed93804c	d/1940177/000143774926028050/0001437749-26-028050-index.htm
2026-12-15T10:45:34Z	2026-12-15T05:45:34	200	332433	680ca592f45c295445b6fa48d9b4df6e6c0429bc5a8814228fddf29f1b54236e	d/1940177/0001213900-26-088073.txt
2026-12-15T10:45:35Z	2026-12-15T05:45:35	200	986974	3a550e8da8ce0c575463e75b77f4e8974acb384dd010f229b6ff6587c64e7817	d/1940177/000143774926028050/podc20260630c_10q.htm
2026-12-15T10:45:35Z	2026-12-15T05:45:35	200	10411	1026fd1da36b093063d00c8947fec5f3468e1b88757055786149720186f4e206	d/944745/000119312526338386/0001193125-26-338386-index.htm
2026-12-15T10:45:36Z	2026-12-15T05:45:36	200	13226	e96f7eeacb27f0e995ddef2742c2a9c4d99c02e71799eb8258c9164740d58e9e	d/1737287/000162828026056213/0001628280-26-056213-index.htm
2026-12-15T10:45:36Z	2026-12-15T05:45:36	200	213105	791787ef2636d3cad1893b9749f3d4d4a492ef49a8cfbd25321345eec8b2642d	d/1737287/0001628280-26-056198.txt
2026-12-15T10:45:38Z	2026-12-15T05:45:38	200	1533863	7d800702a06379be8bcea04e68a22c5b5e05d72827f266272ba86f6a7e778539	d/1737287/000162828026056213/allo-20260630.htm
2026-12-15T10:45:38Z	2026-12-15T05:45:38	200	12967	8fef44f188ca503581918beca1a306dd380ca34ae314c1cb994bf12058e7bcba	d/719955/000071995526000208/0000719955-26-000208-index.htm
2026-12-15T10:45:39Z	2026-12-15T05:45:39	200	549222	4294b4b768be03ff24ce2256445ebd8629e636eac63e4e07ab81db529e1f6946	d/719955/0000719955-26-000203.txt
2026-12-15T10:45:39Z	2026-12-15T05:45:39	200	835017	701cf45861fd5411e7e917fe9f5dacab14dcde5ef62d2fd9c45214da8ab78c65	d/719955/000071995526000208/wsm-20260802.htm
2026-12-15T10:45:40Z	2026-12-15T05:45:40	200	11997	b604a2eff7b57faf0c1f786270f2f5a395845f850649e934e54135ee9585f24f	d/39263/000003926326000046/0000039263-26-000046-index.htm
2026-12-15T10:45:40Z	2026-12-15T05:45:40	200	10927	a0c4158988baf37fe4962abe77818efa54362f7231abc4e7358403f45771cc36	d/799288/000119312526381873/0001193125-26-381873-index.htm
2026-12-15T10:45:40Z	2026-12-15T05:45:40	200	1156133	4e1d7e52fcb262a33c2928d58c8fae409c9ded0078a3d0c755213a6fe1a88e1b	d/799288/0001193125-26-380961.txt
2026-12-15T10:45:41Z	2026-12-15T05:45:41	200	3327490	a43f4c98f996077bb432eb7395360865d976d835ccd1d364bdfa9119d2966052	d/799288/000119312526381873/le-20260731.htm
2026-12-15T10:45:42Z	2026-12-15T05:45:42	200	13138	4a857acdfbcbd25207b82e95ddeebd234f65d102a19cd8cfb2ff311c2c37130c	d/1376227/000110465926092626/0001104659-26-092626-index.htm
2026-12-15T10:45:42Z	2026-12-15T05:45:42	200	11770	0c4773b385fdd4975d24bee96adace71e68bf2ed3fddabeed9ba504e5437eb12	d/1930021/000121390026108211/0001213900-26-108211-index.htm
2026-12-15T10:45:42Z	2026-12-15T05:45:42	200	270268	dbf3cdd9d5afd62eb75c2a7940523c7c6585f1914982318f9592acb66d4e21a6	d/1930021/0001213900-26-108213.txt
2026-12-15T10:45:43Z	2026-12-15T05:45:43	200	10087	6333d03ca7a179e58193f2b1d23f38eff86eaa661f6975e3d59403e34faaa6be	d/355948/000035594826000019/0000355948-26-000019-index.htm
2026-12-15T10:45:43Z	2026-12-15T05:45:43	200	698832	af7b004f322946b048dcebcabb34cc47697378b396e2ca4a76eae3ee57a30512	d/355948/0000355948-26-000017.txt
2026-12-15T10:45:44Z	2026-12-15T05:45:44	200	11922	17e1b5a20179541486449bf17a9ba88b683bbc170a0068bf089d5a12d8b61adc	d/1462056/000162828026051818/0001628280-26-051818-index.htm
2026-12-15T10:45:44Z	2026-12-15T05:45:44	200	4345898	0d2c072b1ca61b3443bf0543e73beecb5bc7339c8dcdd4183fcad541bbfee4a0	d/1462056/0001628280-26-051812.txt
2026-12-15T10:45:46Z	2026-12-15T05:45:46	200	1970971	4ed631accacdf680187e7d3f0a8946770745b3e49b0e92b14661322525d1a426	d/1462056/000162828026051818/blze-20260630.htm
2026-12-15T10:45:47Z	2026-12-15T05:45:47	200	11976	2f1324a9f37e17e054cccd3a8fcb5d33897365ca398a05a29f913d643c0eab10	d/1603015/000160301526000026/0001603015-26-000026-index.htm
2026-12-15T10:45:47Z	2026-12-15T05:45:47	200	1030049	5feb1ce9dad6e631fd132fdb030f6a960976eae1e0d774e17c392fcf3d86c2f1	d/1603015/0001603015-26-000027.txt
2026-12-15T10:45:48Z	2026-12-15T05:45:48	200	11999	23a4fb3c0f5232abf53cba24acc9c0c76fb0a28d26a48bc89965c6abbe769da4	d/1835856/000162828026055745/0001628280-26-055745-index.htm
2026-12-15T10:45:48Z	2026-12-15T05:45:48	200	11129	bb862652c4a67c7a6317652b7616e291b3ab3136fd198d1a2002987880aeaffa	d/1463208/000149315226039210/0001493152-26-039210-index.htm
2026-12-15T10:45:49Z	2026-12-15T05:45:49	200	201421	1d4909c33fe98372a64ec39c24352e8ef95eb1bd8393430144d49cc1d64ac2f8	d/1463208/0001493152-26-037418.txt
2026-12-15T10:45:49Z	2026-12-15T05:45:49	200	227441	ea8706d78173287143dd0435b66ba7ff016a84d4b54d15abff8d9b83d9473bcb	d/1463208/0001493152-26-036359.txt
2026-12-15T10:45:50Z	2026-12-15T05:45:50	200	187814	765d227220326ca5adf79c1dcfb6edf7d3cbeea0abe62a6a51d6f7d5e789d1bf	d/1463208/0001493152-26-036183.txt
2026-12-15T10:45:52Z	2026-12-15T05:45:52	200	12000	b77869f94790e839484eea4b0b81342778a693ce137260b8a2e6b24907e0727f	d/812074/000110465926088166/0001104659-26-088166-index.htm
2026-12-15T10:45:53Z	2026-12-15T05:45:53	200	2937203	fd2229377a1edd0ec643ec3d66c1586fae31a32a7ca198d88e3bc3ba0755ded0	d/812074/0001104659-26-087559.txt
2026-12-15T10:45:54Z	2026-12-15T05:45:54	200	195269	3097f5598dbb5f45dbb37c1af5a5902bd23b5d477a6cb1d62711f22278998656	d/812074/0001104659-26-082678.txt
2026-12-15T10:45:54Z	2026-12-15T05:45:54	200	3129693	0f672773814f2d2fa99d050c73730684e69ea65823c6a05879102780662a8782	d/812074/000110465926088166/oi-20260630x10q.htm
2026-12-15T10:45:55Z	2026-12-15T05:45:55	200	11908	a60dba38a216f40e126935667c52129dba94c27a4b1e33c950d71b9a04cf520c	d/1798749/000119312526341242/0001193125-26-341242-index.htm
2026-12-15T10:45:55Z	2026-12-15T05:45:55	200	241070	4acff05cc1bda5b5a6e4eef20ac5297ec9bb9c99988e480726358549b43e63a0	d/1798749/0001193125-26-341229.txt
2026-12-15T10:45:56Z	2026-12-15T05:45:56	200	3174223	7d7e20a4a3e32ee020f312cf10151a2640da6e20b7124d5991bce0e7d79fae73	d/1798749/000119312526341242/ck0001798749-20260630.htm
2026-12-15T10:45:57Z	2026-12-15T05:45:57	200	12291	2f3fb648e0454f674035eff8fcc598d60cf2c8d5eacd2628a45f291a36c36b64	d/1783879/000178387926000114/0001783879-26-000114-index.htm
2026-12-15T10:45:57Z	2026-12-15T05:45:57	200	12034	464b4877a553c2d9d4a962227d43521c3b9c2593f4e9dfb39c08aed4040048d3	d/1704715/000170471526000031/0001704715-26-000031-index.htm
2026-12-15T10:45:58Z	2026-12-15T05:45:58	200	5139021	0c4607e771690f1877d2fe392d84db3a7d2ab27b6d81df31c8ea14e94087c523	d/1704715/0001704715-26-000032.txt
2026-12-15T10:46:00Z	2026-12-15T05:46:00	200	753905	a79c7ce68db3dcf48980f2b49e9c764e0d53dcedf747264ebf5fbd42076783d7	d/1704715/0001704715-26-000030.txt
2026-12-15T10:46:01Z	2026-12-15T05:46:01	200	460775	370fc14d617d7b09a1286608077dd8d73e8982ec260a371bfe68efa5b969f4c8	d/1704715/0001704715-26-000025.txt
2026-12-15T10:46:02Z	2026-12-15T05:46:02	200	1279292	f04b4d27f480a0ffc04dabcdb95101d39306a905c67124fc7c23d05e824649fc	d/1704715/000170471526000031/amr-20260630.htm
2026-12-15T10:46:03Z	2026-12-15T05:46:03	200	12282	b35901a94c6a9d536dd7d9aec23e28795173f4fa6d58fe6af7930f695c7fbcce	d/1809987/000162828026067882/0001628280-26-067882-index.htm
2026-12-15T10:46:03Z	2026-12-15T05:46:03	200	448718	e2ecc9f17f8d5609290b86c85edfc240a4087061bb35f0729cbdb0c53f605d6c	d/1809987/0001628280-26-067591.txt
2026-12-15T10:46:04Z	2026-12-15T05:46:04	200	2355905	bc16a55275824a5a754efd316ee0dbebdbf2ba573b1e946a0fb1c8b1938c1bae	d/1809987/000162828026067882/mir-20260930.htm
2026-12-15T10:46:05Z	2026-12-15T05:46:05	200	13260	25885c8ee28188344e116c0399f9522ef0d48fee5677ee496bf60e2f02388249	d/1397911/000162828026051542/0001628280-26-051542-index.htm
2026-12-15T10:46:06Z	2026-12-15T05:46:06	200	12616	2abda6ffde20e5f56c427b0f473e6380341042319cf708b62b61091ffecf2010	d/717423/000162828026053437/0001628280-26-053437-index.htm
2026-12-15T10:46:06Z	2026-12-15T05:46:06	200	1122199	22bafb3a105c63e6bf20cce10a853f6a6c168ba3654637aff1fa0c72110b0046	d/717423/0001628280-26-053431.txt
2026-12-15T10:46:07Z	2026-12-15T05:46:07	200	2189787	1f0ee15834b94eb0c6c309bc209e7ff1fcc5a39c3ad1edf08b07dce65a895964	d/717423/000162828026053437/mur-20260630.htm
2026-12-15T10:46:08Z	2026-12-15T05:46:08	200	9813	6be1f6877fe0e3219e497404771d675c288d7d6b660333eaadd8522bd896ea9f	d/1817713/000119312526338078/0001193125-26-338078-index.htm
2026-12-15T10:46:08Z	2026-12-15T05:46:08	200	410370	e8c08cec9b528a4e1f9cf242acfa17b8b5472c373cc7a6a710d90714d006fe44	d/1817713/0001193125-26-337977.txt
2026-12-15T10:46:10Z	2026-12-15T05:46:10	200	2667451	4658d41595bd8f29e11dfd331675d0f245e398d21a191d92bf6e9521d97393f8	d/1817713/000119312526338078/janx-20260630.htm
2026-12-15T10:46:10Z	2026-12-15T05:46:10	200	15155	941cb15332585074847fbf15a0fb5596b14c0c3df0aa95a41e4e7608ef8d1159	d/1935979/000193597926000066/0001935979-26-000066-index.htm
2026-12-15T10:46:11Z	2026-12-15T05:46:11	200	300988	73c849bb04de38791faae3fef702d463ff0702a7b47137b49ee7e9c5b7225d9a	d/1935979/0001935979-26-000067.txt
2026-12-15T10:46:12Z	2026-12-15T05:46:12	200	136951	11a08d069715cdf141cf26235b557e029bd513b7cd378cfcd13b3e016a7fe93d	d/1935979/0001935979-26-000060.txt
2026-12-15T10:46:13Z	2026-12-15T05:46:13	200	16797	922aab40ba0f7dfd4809e40cde622ecbe5b19d25e1fc73d7ceb8077bae7d5c16	d/1506929/000149315226042498/0001493152-26-042498-index.htm
2026-12-15T10:46:13Z	2026-12-15T05:46:13	200	235660	b98e41841f70f2cdaeeacb7af99c4a8ebb2a4e9181bb4a1b184962d86c87324c	d/1506929/0001493152-26-040832.txt
2026-12-15T10:46:14Z	2026-12-15T05:46:14	200	11915	32329b14bff17167cac3c2c925015e50c3be892598265142392ee0e8324e8339	d/1775734/000177573426000030/0001775734-26-000030-index.htm
2026-12-15T10:46:15Z	2026-12-15T05:46:15	200	9784	09f51ae74c2150fda0c4ad6381bb6fcff7af8ff6159d9a5d2d2e64256e745395	d/1285550/000119312526330842/0001193125-26-330842-index.htm
2026-12-15T10:46:15Z	2026-12-15T05:46:15	200	17799499	957648b0d5fbb56f7b9ca4d02da8e181455daba8c4ecb14dbf030c947be92396	d/1285550/0001193125-26-330541.txt
2026-12-15T10:46:17Z	2026-12-15T05:46:17	200	2101347	cfbe1c5d6aa4e8af9284139fe5056355b55771fce28aad1afc4f59728ec1d70f	d/1285550/000119312526330842/clpt-20260630.htm
2026-12-15T10:46:18Z	2026-12-15T05:46:18	200	11697	5edeca7166378951c3ec556e800cc0c9b5d53be21cdf85e50d35208b84e8f88b	d/920148/000092014826000222/0000920148-26-000222-index.htm
2026-12-15T10:46:18Z	2026-12-15T05:46:18	200	736497	450741068656d4f4422bfa4a557e8884c4e70f01e07bc9ff1c45ee5b72ddbc25	d/920148/0000920148-26-000213.txt
2026-12-15T10:46:19Z	2026-12-15T05:46:19	200	156189	d76ff872ab75723460d22b5c62c8bbf465b5d70b3bd8f1ef46cca0b2dbe0ff5c	d/920148/0000920148-26-000210.txt
2026-12-15T10:46:20Z	2026-12-15T05:46:20	200	1643173	2498d295675e189b010921179ca4011c9327a1061faeecbd344292e4048c4399	d/920148/000092014826000222/lh-20260930.htm
2026-12-15T10:46:21Z	2026-12-15T05:46:21	200	13635	9c88824de67dcdf1c3513c48b70e9aa4a91e1e5b4ef542ee9d6a47c6f695fbc7	d/1235912/000162828026054336/0001628280-26-054336-index.htm
2026-12-15T10:46:21Z	2026-12-15T05:46:21	200	291285	98eacabeca386101d9d8973c01167aec774ba23daa85dc6b8bafe2eaaa87ae85	d/1235912/0001104659-26-092005.txt
2026-12-15T10:46:22Z	2026-12-15T05:46:22	200	877357	6e7c27070568a58c6d6700ca3e70fda2f7789984307b9e23236ccfa1bfca8773	d/1235912/000162828026054336/cvrx-20260630.htm
2026-12-15T10:46:22Z	2026-12-15T05:46:22	200	12133	06cea0ea229c94b561b72f1dd18cc45863a9a82c16c91144a3ee3e4536144c0e	d/8177/000114036126039933/0001140361-26-039933-index.htm
2026-12-15T10:46:23Z	2026-12-15T05:46:23	200	11824	5e4b12ee5e8a0831ef566a413bcadd7476342471516ccea7e077e2db2d96d367	d/1944013/000194401326000186/0001944013-26-000186-index.htm
2026-12-15T10:46:23Z	2026-12-15T05:46:23	200	769236	adef8e0e32dad800ab0e514a818e07a958af46968e08bc9ed019fdb6d8538e13	d/1944013/0001944013-26-000181.txt
2026-12-15T10:46:24Z	2026-12-15T05:46:24	200	1442451	8157e19e9c70d9494a365e6a94fec54b44c8750cd80862dba2d8cc00a71ceafa	d/1944013/000194401326000186/cr-20260630.htm
2026-12-15T10:46:24Z	2026-12-15T05:46:24	200	12950	3989903b5da5fa281d99d2d6adb9cceaf0be100615420e85d5ebd14c51ba52c7	d/1484778/000148477826000025/0001484778-26-000025-index.htm
2026-12-15T10:46:25Z	2026-12-15T05:46:25	200	946850	0b61443e7985c46f840e5f58d6298af61ed6579c99623173fbc9749ea9a7377f	d/1484778/0001484778-26-000024.txt
2026-12-15T10:46:26Z	2026-12-15T05:46:26	200	899716	636552f19794e7bb0718bc80d65f75c05ab6a7590900ffa018918a6f8240407c	d/1484778/000148477826000025/tdup-20260630.htm
2026-12-15T10:46:27Z	2026-12-15T05:46:27	200	11232	e9e30f6184ad8bc82a31dc489e7e2da06deb548e7eba8cf34eb3177b785640cb	d/1424929/000142492926000049/0001424929-26-000049-index.htm
2026-12-15T10:46:27Z	2026-12-15T05:46:27	200	573967	07463c58c37d9c6a6246f6c7794cb34674309239e24750bed8d5122867d7fdcc	d/1424929/0001424929-26-000048.txt
2026-12-15T10:46:29Z	2026-12-15T05:46:29	200	1442578	9af182d54fd50f1a4655c0830f8f676011c7c25819a483a7a7ac683f626c20a8	d/1424929/000142492926000049/foxf-20260703.htm
2026-12-15T10:46:29Z	2026-12-15T05:46:29	200	12623	5b884ba51afb6b4b1d99cf76473cce12ec1e41afd24b9ec4139ea2cd728380b3	d/2007919/000200791926000042/0002007919-26-000042-index.htm
2026-12-15T10:46:30Z	2026-12-15T05:46:30	200	271610	37ba59837063a47e36d317650fd97e306f4a2f538acfe1d47d805728e3b0a324	d/2007919/0002007919-26-000044.txt
2026-12-15T10:46:30Z	2026-12-15T05:46:30	200	11927	e97cca18ef8cb5f3839241ea4e4e276413bfb030612df805a8b6b0a476c6f5bd	d/1637873/000163787326000034/0001637873-26-000034-index.htm
2026-12-15T10:46:31Z	2026-12-15T05:46:31	200	441265	f696f834cdac391a18d994eef8eae1efb015205b5ffb08c33d08e0c920866399	d/1637873/0001637873-26-000031.txt
2026-12-15T10:46:32Z	2026-12-15T05:46:32	200	1168844	34783d193028f484aeb32ea3e88b6df098da548cefbe55a3ae287347a0a0b6ad	d/1637873/000163787326000034/acva-20260630.htm
2026-12-15T10:46:33Z	2026-12-15T05:46:33	200	13131	178161a29501b482630c07c79244b240f73c668b2c96d41090d03673f2c685c6	d/55529/000005552926000035/0000055529-26-000035-index.htm
2026-12-15T10:46:33Z	2026-12-15T05:46:33	200	684811	a4f65db9093eccec3d3f695004e79178ae64380caf406d7d3334576e373ee075	d/55529/0000055529-26-000031.txt
2026-12-15T10:46:34Z	2026-12-15T05:46:34	200	149269	1bbe5089561728ee6305d6d38b18801536f1cf2c5d2c084f65ab028d23ab2b3e	d/55529/0000055529-26-000028.txt
2026-12-15T10:46:35Z	2026-12-15T05:46:35	200	5102314	d317c1addf1ab0ad8e480d89d2e1b4b943a8f078efc5f805df53e76ab3e04fcb	d/55529/0000055529-26-000025.txt
2026-12-15T10:46:38Z	2026-12-15T05:46:38	200	533491	a589ffaf1421d45fd8c2d3781c0290a73e8ed13b0d24e9c7ece0e8707b7a734d	d/55529/0000055529-26-000023.txt
2026-12-15T10:46:39Z	2026-12-15T05:46:39	200	734952	d1e19c0071f9145211c211550cfd913b149eb17fb3b64f44186cd3bee0e1ecc2	d/55529/000005552926000035/kequ-20260731.htm
2026-12-15T10:46:40Z	2026-12-15T05:46:40	200	11535	309966f3feb0e72607c8a02db5679c4d3f22af5c6e4ff2e3193efc476b1774fb	d/1759509/000162828026054499/0001628280-26-054499-index.htm
2026-12-15T10:46:40Z	2026-12-15T05:46:40	200	621834	f54b0295d4034fa6b61ba7e69faeac29a6620ec28fe8365b0df35334ebac795b	d/1759509/0001628280-26-054305.txt
2026-12-15T10:46:41Z	2026-12-15T05:46:41	200	147291	7f51c5cdb6c14cbafa88e73220af9fe3797510794106158c283752421bb8f98b	d/1759509/0001628280-26-049801.txt
2026-12-15T10:46:42Z	2026-12-15T05:46:42	200	1891539	843fce218b871e9c51e279061cc36737225afa27dd6fa34b8191d26f5f5329f5	d/1759509/000162828026054499/lyft-20260630.htm
2026-12-15T10:46:42Z	2026-12-15T05:46:42	200	11908	a3bf36a4fd15244ee9ba9013eb58f29241534a3682751f7812d88f6620cc5e65	d/2029118/000202911826000098/0002029118-26-000098-index.htm
2026-12-15T10:46:43Z	2026-12-15T05:46:43	200	555572	66bf50c722538f4dcc22daf24809048412d60a77a0f6ec9304af33d45516ab8e	d/2029118/0002029118-26-000096.txt
2026-12-15T10:46:44Z	2026-12-15T05:46:44	200	363501	2a995d4b1da98d9b1440bd2e6fea9a1c1b526156c21ae8e31bd69cd3eb77ca32	d/2029118/0002029118-26-000090.txt
2026-12-15T10:46:47Z	2026-12-15T05:46:47	200	1462653	aca8153712d4935f9c86349ed8ca0aa42536125c61745af694218493c80d7300	d/2029118/000202911826000098/inr-20260630.htm
2026-12-15T10:46:47Z	2026-12-15T05:46:47	200	12251	3adf89b05d577968fdce01cdf769ea1ed6dba31cc5715f20b9aa27e8a4c547a6	d/1870600/000187060026000044/0001870600-26-000044-index.htm
2026-12-15T10:46:47Z	2026-12-15T05:46:47	200	556929	8462f543e95d98dcc0fa49ab5b5fe0ba594baa4f4dd09a572760deaae3a4f774	d/1870600/0001870600-26-000043.txt
2026-12-15T10:46:48Z	2026-12-15T05:46:48	200	1384309	9861ed6531a8e70ebb434b9b5459032eee6b559e7fe5512ff76f202101f3b30b	d/1870600/000187060026000044/dtc-20260630.htm
2026-12-15T10:46:49Z	2026-12-15T05:46:49	200	12139	682e12b0d1db3c5d9d87f77293d7d767133e9c3eba974a17240f3936cd8b1acd	d/101199/000010119926000052/0000101199-26-000052-index.htm
2026-12-15T10:46:50Z	2026-12-15T05:46:50	200	14394	bd3ecfebbfc35879e4f4245941881fd75354dee2a3ca8f7141d674b5253d0f8e	d/1710340/000143774926027684/0001437749-26-027684-index.htm
2026-12-15T10:46:50Z	2026-12-15T05:46:50	200	649864	53f53b0c37f03ce5d5705b4747342b629d336fc8aeab64a8e4fb63330c408f41	d/1710340/0001437749-26-027672.txt
2026-12-15T10:46:52Z	2026-12-15T05:46:52	200	202285	1ae08d9c069fc95aba844122ad291a836f7a0d59a28c8cd2081851e4573b81c8	d/1710340/0001437749-26-025781.txt
2026-12-15T10:46:54Z	2026-12-15T05:46:54	200	153844	c384faf48ab413b18bba2da8792abf48bcdd00f4fe532de1c057d31213ba7546	d/1710340/0001437749-26-025506.txt
2026-12-15T10:46:54Z	2026-12-15T05:46:54	200	195311	b8d0930eaa6aa0b0848e0bb69f6fa032deeb0746e3501806c6979658b1645351	d/1710340/0001437749-26-024746.txt
2026-12-15T10:46:55Z	2026-12-15T05:46:55	200	1209251	9a7b6842060de18206dec46d2aef3f1e3565f5e5121bde28ed46f28136e07ac5	d/1710340/000143774926027684/eton20260630_10q.htm
2026-12-15T10:46:55Z	2026-12-15T05:46:55	200	11238	70043b8454e8bcbbda7f07fe9bbc9e394780354cea07626bd5b62bd4692ba284	d/908937/000090893726000022/0000908937-26-000022-index.htm
2026-12-15T10:46:56Z	2026-12-15T05:46:56	200	263166	e10636c5ef0c20edbfefa072f2c2525728f7e2017de1b6c0f2602b17d1a7ab58	d/908937/0001104659-26-088449.txt
2026-12-15T10:46:59Z	2026-12-15T05:46:59	200	891147	2acbb3c798a195dd2336aa3e5f34a3c4b2bde18f80e73c690ec7bb635964f86c	d/908937/0000908937-26-000020.txt
2026-12-15T10:47:00Z	2026-12-15T05:47:00	200	2029190	8dc8b6082bf6a285bbb892ac1cb268bad0a1be63f7503cecb1a25924e07092bd	d/908937/000090893726000022/siri-20260630.htm
2026-12-15T10:47:01Z	2026-12-15T05:47:01	200	10355	b74fd77f7a65b2a1b4ec0fd3cf89d3dbc534eaaf1fab9b547478ab74963c1cc5	d/1192448/000119312526324201/0001193125-26-324201-index.htm
2026-12-15T10:47:01Z	2026-12-15T05:47:01	200	2220299	a08143c6a0fedf5841784ef26ac4be9b970fe80ff728e137aaab4146c67e9937	d/1192448/0001193125-26-323729.txt
2026-12-15T10:47:04Z	2026-12-15T05:47:04	200	2935406	5cfeddd35fed669428539d46277dab6cd89750b50ea27568de46782c42fa2085	d/1192448/000119312526324201/gkos-20260630.htm
2026-12-15T10:47:05Z	2026-12-15T05:47:05	200	13671	42bc0e868e12332a13731b325bdf6b3502fbfac085e7b9fe89f7ed9e21f3a006	d/66004/000162828026051038/0001628280-26-051038-index.htm
2026-12-15T10:47:05Z	2026-12-15T05:47:05	200	231888	061c3fd1c200169d9851785d140b6c013d5eb38fe846705131d87c592eb1630b	d/66004/0001628280-26-051031.txt
2026-12-15T10:47:06Z	2026-12-15T05:47:06	200	1124105	caa0540c8e10ac63a3e8349206303721c50243b9ff447e21a15c7bc9d949db95	d/66004/000162828026051038/msex-20260630.htm
2026-12-15T10:47:07Z	2026-12-15T05:47:07	200	11950	384b1500899b3f1b0e05033decc57fc0e911984c8c8190253f53640d5501605d	d/1875444/000187544426000030/0001875444-26-000030-index.htm
2026-12-15T10:47:08Z	2026-12-15T05:47:08	200	8770740	85547f20ddfc50225b302fcc6766326f7a62a48f5c85e28712a1f896a0d2735f	d/1875444/0001875444-26-000028.txt
2026-12-15T10:47:11Z	2026-12-15T05:47:11	200	141026	5224de8f61201a2f68da18b57fde5471fd56194a0739985fcfffe7959893027d	d/1875444/0001875444-26-000025.txt
2026-12-15T10:47:13Z	2026-12-15T05:47:13	200	1139467	28ebb3177e4c765bb2ab57931133d8e15964d506ca23e2fcd6468087be9cba9e	d/1875444/000187544426000030/arhs-20260630.htm
2026-12-15T10:47:15Z	2026-12-15T05:47:15	200	11387	0002a2002943cbba79d4723f5afa4e3d72f6e0efdc92f629f056913ecbece80c	d/1031316/000110465926119172/0001104659-26-119172-index.htm
2026-12-15T10:47:16Z	2026-12-15T05:47:16	200	12523	bf9d85d84479fd2046e0ae0c39245c5a2f5eb17f21c474c0c7e85c7c1fa651a9	d/1948056/000194805626000065/0001948056-26-000065-index.htm
2026-12-15T10:47:17Z	2026-12-15T05:47:17	200	12951	44bf7509eec4fd044156d795d9e9a6915b7b9157fb4c979502a15b7343cb2331	d/799292/000079929226000033/0000799292-26-000033-index.htm
2026-12-15T10:47:18Z	2026-12-15T05:47:18	200	444017	6d78be9254ca52d1ac24cac937ac5ede7e6c62c3f43e6d38a07cfefe88be2fac	d/799292/0000799292-26-000030.txt
2026-12-15T10:47:20Z	2026-12-15T05:47:20	200	1527544	6d06f4e671304ce7ebb2977d754dcbf11cf1ed4f3538030581bc658463feed53	d/799292/000079929226000033/mho-20260930.htm
2026-12-15T10:47:21Z	2026-12-15T05:47:21	200	10129	87aa00c5cffecd9e402ef05e508e93fafc87c27eadd5ec1143ea2c7311774c8a	d/1840229/000119312526349309/0001193125-26-349309-index.htm
2026-12-15T10:47:21Z	2026-12-15T05:47:21	200	215849	775f96df352bad60b6beaadaf5ef8fda075588143ce9b1fffec38512f0a2935c	d/1840229/0001193125-26-347907.txt
2026-12-15T10:47:23Z	2026-12-15T05:47:23	200	1372346	f6101f79d7cb24340775cb942d6d398f21bb05d7206ae1638099c3fdec1b513d	d/1840229/000119312526349309/inkt-20260630.htm
2026-12-15T10:47:23Z	2026-12-15T05:47:23	200	11828	e389c11d372ba6d7949f735e33bab80ab3a6505cdb952c9e579b02a53dc05fea	d/2123475/000121390026088621/0001213900-26-088621-index.htm
2026-12-15T10:47:24Z	2026-12-15T05:47:24	200	10653	0c869c1813ee23517b04253038f3caa2cd8da95e34e6ed05b6afff7fb0f28632	d/1837014/000119312526333924/0001193125-26-333924-index.htm
2026-12-15T10:47:24Z	2026-12-15T05:47:24	200	983388	6098ecda1339a5d0c09945e25cad15ccf4b04d1dec0c391e9038e274fafa5df6	d/1837014/0001193125-26-333913.txt
2026-12-15T10:47:25Z	2026-12-15T05:47:25	200	4328722	7b9b4c476225b21084d2b615e4042f8ef908f26cfa8a5179a81d0fba3a0035f0	d/1837014/000119312526333924/smrt-20260630.htm
2026-12-15T10:47:25Z	2026-12-15T05:47:25	200	12858	ece7ced943c6923eea13e23e4476cb04d5babee348bcd70bd84b451e086f649a	d/789570/000078957026000076/0000789570-26-000076-index.htm
2026-12-15T10:47:26Z	2026-12-15T05:47:26	200	545385	b495fcad9f955c54305c39a44ee7fa87517446579ff760651a07ec780f418c1a	d/789570/0000789570-26-000075.txt
2026-12-15T10:47:27Z	2026-12-15T05:47:27	200	1544197	bcb0bad170d00581991f957a8f6f625f4784e8703a1ec782951257e7f84c0bcf	d/789570/000078957026000076/mgm-20260630.htm
2026-12-15T10:47:28Z	2026-12-15T05:47:28	200	11939	65d9ab3caec96032e7cc82d514a4313ed79ce14a86ba674150d61f483b6e941b	d/810332/000162828026068594/0001628280-26-068594-index.htm
2026-12-15T10:47:28Z	2026-12-15T05:47:28	200	358183	cb9e9b2abf5a9e7b8a2a0477a9306493f22082bfc29ab52de7ca23fac037c498	d/810332/0001628280-26-068028.txt
2026-12-15T10:47:29Z	2026-12-15T05:47:29	200	1346142	528531cb486fed9217fc5e9412e4c8efcbfc8a77a17b0ee3f751d1b077d9e565	d/810332/000162828026068594/rjet-20260930.htm
2026-12-15T10:47:30Z	2026-12-15T05:47:30	200	12598	c52ed4d9f51adc119bfd1763dbaa352f05c584408a46b6778042864e3decde0e	d/1460329/000143774926027702/0001437749-26-027702-index.htm
2026-12-15T10:47:30Z	2026-12-15T05:47:30	200	588620	b9c286880fb16f898b1e8677cc8701f2c175943d398afb9c67f8f163948d38d0	d/1460329/0001437749-26-026782.txt
2026-12-15T10:47:32Z	2026-12-15T05:47:32	200	2240881	30a19b0d861f2e84b6a7dc5de21898c16ed518bd931c3557f61cc877755bc6ca	d/1460329/000143774926027702/flnt20260630c_10q.htm
2026-12-15T10:47:33Z	2026-12-15T05:47:33	200	11773	c8e87e7c0882a6b849cc3ec1a6b879cd947fe09abd1a6f1370000d3ddb28a79a	d/2053641/000110465926115843/0001104659-26-115843-index.htm
2026-12-15T10:47:34Z	2026-12-15T05:47:34	200	308400	390ed7af5bd0fc3f9659463d3545b9ced04cd5710d87702be5cc9ebd13a38b17	d/2053641/0001104659-26-115847.txt
2026-12-15T10:47:34Z	2026-12-15T05:47:34	200	12733	4b82dc7eb040a359116112afa04808ccd020314d6597b49c2bd7b1d9d5af61ff	d/1462418/000146241826000045/0001462418-26-000045-index.htm
2026-12-15T10:47:35Z	2026-12-15T05:47:35	200	775659	c7ff7089211acddc65ad3ed23d0cf3db63290a9036b447d6c555293eed7d0c2d	d/1462418/0001462418-26-000047.txt
2026-12-15T10:47:36Z	2026-12-15T05:47:36	200	12612	b4ae056de57d8d962d2e2a4f3888dd030cbc283f580319d61dd86da26037c08e	d/1590714/000159071426000073/0001590714-26-000073-index.htm
2026-12-15T10:47:36Z	2026-12-15T05:47:36	200	1736310	f8a42c72b5959cd6386223445243370d8f6b9df2c40ed9d2c831eab63c50199d	d/1590714/0001590714-26-000069.txt
2026-12-15T10:47:38Z	2026-12-15T05:47:38	200	1511029	8c7485945fb192894201b1b321455c75798dc9d271761b6e9635bd538fdc327b	d/1590714/000159071426000073/esi-20260930.htm
2026-12-15T10:47:39Z	2026-12-15T05:47:39	200	11434	5f5945757864803a5371f0ccf4e50445662fe123b945f923e6cb892f3cfdf72d	d/1540159/000117184326005502/0001171843-26-005502-index.htm
2026-12-15T10:47:39Z	2026-12-15T05:47:39	200	297703	1d60fd22e1d4517cad892950c0d95ba47d3d3238cbd3dda973cb3edbc09adbb3	d/1540159/0001171843-26-005499.txt
2026-12-15T10:47:40Z	2026-12-15T05:47:40	200	1058037	d5b03f40417221492e2e7e9b581cb8f43ab18fcab5a1262717d4e4d9fc63a1e0	d/1540159/000117184326005502/edsa20260630_10q.htm
2026-12-15T10:47:41Z	2026-12-15T05:47:41	200	12523	4c2779384c8443125ca236d91b87ec1c4d81bad3b3a9ec1fe8d344a54b4120fa	d/1425205/000110465926091716/0001104659-26-091716-index.htm
2026-12-15T10:47:41Z	2026-12-15T05:47:41	200	7621268	b50e2554ca0146f2bde13684026f41fe1da9a7fbe1c91dc36238a802992971db	d/1425205/0001104659-26-092145.txt
2026-12-15T10:47:42Z	2026-12-15T05:47:42	200	309101	a16f3960a43a624bb31e923ba931e449ebe63d250e66159992b166d016f3fc36	d/1425205/0001104659-26-091619.txt
2026-12-15T10:47:43Z	2026-12-15T05:47:43	200	3009732	7a80546a6527f9c17b7ccd79ea4b887aa436e02e392e9127630c62f620b1c15e	d/1425205/000110465926091716/iova-20260630x10q.htm
2026-12-15T10:47:44Z	2026-12-15T05:47:44	200	11479	4b02f64362e05251958364755eb1093f932e279d481fd967fef374436ed57987	d/1842556/000143774926032510/0001437749-26-032510-index.htm
2026-12-15T10:47:45Z	2026-12-15T05:47:45	200	247583	f990fb876914beab3c4883995a2a29a212272fcd4febb5cb7b268ca787c85817	d/1842556/0001213900-26-108614.txt
2026-12-15T10:47:45Z	2026-12-15T05:47:45	200	12328	07d3ee3f5971866ac55621d7db50ac81349c21870d26bbfc728588577d14b725	d/1673743/000162828026054327/0001628280-26-054327-index.htm
2026-12-15T10:47:45Z	2026-12-15T05:47:45	200	642659	f3fb720d212f9bcd46057bedd64eb6b21353e14f35e4a06ec035e4e53cac8e9b	d/1673743/0001628280-26-052558.txt
2026-12-15T10:47:47Z	2026-12-15T05:47:47	200	2077835	82c2a164565c554bdbc562319759af6836dda8140e74390cf3ccd8f216a5c510	d/1673743/000162828026054327/hnge-20260630.htm
2026-12-15T10:47:48Z	2026-12-15T05:47:48	200	12101	2550c99942495261d56039a9153f4b7da3fadab46c50dd6b63ec2ef3a1709051	d/1094285/000109428526000059/0001094285-26-000059-index.htm
2026-12-15T10:47:48Z	2026-12-15T05:47:48	200	654720	8b011ccbf66264e258d5add146cf29abab5507800878afdb97354d9bd55bce2e	d/1094285/0001094285-26-000055.txt
2026-12-15T10:47:49Z	2026-12-15T05:47:49	200	1866621	b844334b93eac0bc5e836878c9febeb3864b509dccc805a2eca77ce9b88da7dd	d/1094285/000109428526000059/tdy-20260927.htm
2026-12-15T10:47:50Z	2026-12-15T05:47:50	200	10604	6512d6db746dc9ea3c50da87321867451119d82179afa5ba183cb165c6edf62f	d/1995807/000119312526335650/0001193125-26-335650-index.htm
2026-12-15T10:47:50Z	2026-12-15T05:47:50	200	10763	80d6c3151acb21e8ad9e6428e029811b9af2733c5f55f81324a37af4cd7a164f	d/1720116/000119312526342598/0001193125-26-342598-index.htm
2026-12-15T10:47:51Z	2026-12-15T05:47:51	200	830606	36deb9602ff6a7ce84570f8316223ccf1b8c04cdc446835736113aa9e3b9f5a0	d/1720116/0001193125-26-340311.txt
2026-12-15T10:47:54Z	2026-12-15T05:47:54	200	216945	d512cdcc600456dee863c131d6709439fcd9cbb0e58b644b4587c54a5563e221	d/1720116/0001193125-26-335043.txt
2026-12-15T10:47:55Z	2026-12-15T05:47:55	200	2041718	7a9c567caa62c10e733d25246c89ec43748dc22b006b139a73c2d55fe94c54d5	d/1720116/000119312526342598/rdvt-20260630.htm
2026-12-15T10:47:55Z	2026-12-15T05:47:55	200	10916	93ebd9e5e2923a2d948ac6de8ec7c95263266ea55240adf1adbeb465d8a654ce	d/1021860/000119312526322979/0001193125-26-322979-index.htm
2026-12-15T10:47:56Z	2026-12-15T05:47:56	200	8001843	9a66a5ad062533559b90110c859501f75f70c98a81b8a0ffcfc5b340df74924f	d/1021860/0001193125-26-322315.txt
2026-12-15T10:47:58Z	2026-12-15T05:47:58	200	3517612	8a0189d66df0de5964a3c35bff99f6f8d1cc9a045b9267cdb2e7552e2a7c6603	d/1021860/000119312526322979/nov-20260630.htm
2026-12-15T10:47:59Z	2026-12-15T05:47:59	200	12150	33d66ec8819c1ee46c65f10d17c1eb8083bf5eee7d3297cdb39f545c1f1c4c5f	d/746838/000074683826000027/0000746838-26-000027-index.htm
2026-12-15T10:48:00Z	2026-12-15T05:48:00	200	798797	dc7b5f655859b2918640fda327967301035a092a69fa8e4fa822c87f0a19efd4	d/746838/0000746838-26-000025.txt
2026-12-15T10:48:00Z	2026-12-15T05:48:00	200	1260549	7a53837f0464bf1c238de7d1aadfaeff0461773d7b3ce6c2c9ef708b52e1aab4	d/746838/000074683826000027/uis-20260630.htm
2026-12-15T10:48:01Z	2026-12-15T05:48:01	200	11590	07c678668c691a0ad6b643d47d721af1f8cd6719fea3da5bfa34bb5117745afe	d/771266/000149315226037194/0001493152-26-037194-index.htm
2026-12-15T10:48:01Z	2026-12-15T05:48:01	200	254599	0637d4bf26b38adef5a95798f9177dfaa5327958beaf03654a58be0beb144f91	d/771266/0001493152-26-036857.txt
2026-12-15T10:48:02Z	2026-12-15T05:48:02	200	1191434	678479301b94e55749e02f6f9adb481de3cb2e0b14e887468ae730a0d87db7d8	d/771266/000149315226037194/form10-q.htm
2026-12-15T10:48:03Z	2026-12-15T05:48:03	200	11585	e7819eaa621b83442cd88e9260e5e5b0d0b4746dadf6de2c9c22b9fbd59808fe	d/1941536/000194153626000025/0001941536-26-000025-index.htm
2026-12-15T10:48:03Z	2026-12-15T05:48:03	200	3430502	beea919d6d377d785988b614628c27cbb5f1eecd17ec88759cc7c1aa2ef34e4a	d/1941536/0001941536-26-000023.txt
2026-12-15T10:48:04Z	2026-12-15T05:48:04	200	1054516	e3c57f6162cfb82a079f0731ce6b7de566e9decfe3fc7ad30ca22f77de97fe19	d/1941536/0001941536-26-000017.txt
2026-12-15T10:48:06Z	2026-12-15T05:48:06	200	1860606	040bd6d40db38d194a5b86c3680f19afe7b5a622f3037ffa3ff27af916db54be	d/1941536/000194153626000025/baer-20260630.htm
2026-12-15T10:48:07Z	2026-12-15T05:48:07	200	12437	21b866cb5bcf695699665879f9c43862f1e1340e5ae877cd46dbc7674d9014c6	d/1828108/000182810826000094/0001828108-26-000094-index.htm
2026-12-15T10:48:08Z	2026-12-15T05:48:08	200	3859408	a26fdb9d88977af181d14255f3039292b2bf2373aa23da95fba8cd2cec150297	d/1828108/0001828108-26-000092.txt
2026-12-15T10:48:09Z	2026-12-15T05:48:09	200	795742	218091aa554b5a4ca0b60952878666e44fbbcea48484ef905db0acc1acd89882	d/1828108/000182810826000094/aur-20260930.htm
2026-12-15T10:48:09Z	2026-12-15T05:48:09	200	11408	7d99d48a8c6030b8b156833089cf05fed36237302c09cc0e5a35577533607428	d/1872371/000187237126000013/0001872371-26-000013-index.htm
2026-12-15T10:48:10Z	2026-12-15T05:48:10	200	11720	28fbcf08f5dec96ba10ecb8d7638b7c2f306cc7566991d9e62d127a295915756	d/1781983/000110465926094544/0001104659-26-094544-index.htm
2026-12-15T10:48:11Z	2026-12-15T05:48:11	200	6045569	395e414e8067444cffc5ae96c7585df8fe179724ba9d9827ed6333117681407d	d/1781983/0001104659-26-094542.txt
2026-12-15T10:48:14Z	2026-12-15T05:48:14	200	189004	d102f22b341f75ad6b1b2183239fab31dc6e170a2092ef93ce95b2196665334f	d/1781983/0001104659-26-086254.txt
2026-12-15T10:48:15Z	2026-12-15T05:48:15	200	1580703	12291639c60f9755eb858524e8a844bab75980fc49b541cde304b50a2fdfa7d4	d/1781983/000110465926094544/apre-20260630x10q.htm
2026-12-15T10:48:16Z	2026-12-15T05:48:16	200	12411	9a3958e8693c921031a96b87334779515c20f43cc77beb62b6f7926ce844a487	d/1718405/000171840526000020/0001718405-26-000020-index.htm
2026-12-15T10:48:16Z	2026-12-15T05:48:16	200	281362	70ab4ab41ae59115f0c7897ba2d80e24ab398fdb027f35852f8454fa0d232dc2	d/1718405/0001493152-26-034923.txt
2026-12-15T10:48:18Z	2026-12-15T05:48:18	200	32803723	f9acdbb208fe3c2d12addc3cf5da5c899051dd8cfe4756d7d7f94744464d2f24	d/1718405/0001493152-26-033587.txt
2026-12-15T10:48:21Z	2026-12-15T05:48:21	200	600840	924e347de7f4346afbb3adbb5e836f7741f208427ebaae0a9c6457164eb4a7b8	d/1718405/0001493152-26-033283.txt
2026-12-15T10:48:22Z	2026-12-15T05:48:22	200	11107	64b4917b35da0b3960ca5a4955d1493c22378add514d56bf1e3a0813df08a67a	d/1070050/000168316826006441/0001683168-26-006441-index.htm
2026-12-15T10:48:22Z	2026-12-15T05:48:22	200	270047	3ad08064355ea1a25eb586f8707c10a90b9f70e8c6d8924201a4398b713bceba	d/1070050/0001683168-26-006467.txt
2026-12-15T10:48:23Z	2026-12-15T05:48:23	200	13141	c235e1630d4af4c19b28f3d63d6440ae41fdab0dc00be8ea132700908370e9d9	d/1405528/000110465926092628/0001104659-26-092628-index.htm
2026-12-15T10:48:23Z	2026-12-15T05:48:23	200	11500	ca62cc78ba7ec5cab0b042cf1bcf89a52351a3e86d7fa1dee9d09ced7e3f5a4e	d/1288469/000128846926000051/0001288469-26-000051-index.htm
2026-12-15T10:48:24Z	2026-12-15T05:48:24	200	659114	dc15f5d8426ad97461da2e6a355114b250d978ecada00265a5cbbca9e894e8cf	d/1288469/0001288469-26-000050.txt
2026-12-15T10:48:25Z	2026-12-15T05:48:25	200	1623343	c7fae941510c6026e981e69e1f5c38c57d4e6f066bd41ab08ba82e4d64445031	d/1288469/000128846926000051/mxl-20260630.htm
2026-12-15T10:48:25Z	2026-12-15T05:48:25	200	11984	eb780f27996cec55d82dd3ccdd6d04f94db3339055210eb6ccce9c1bb23b3512	d/1528287/000152828726000030/0001528287-26-000030-index.htm
2026-12-15T10:48:26Z	2026-12-15T05:48:26	200	664395	5343f2a620559d16e199d3db22b0ce87a329fd92e0dc7b017bfaa18ec749e35f	d/1528287/0001528287-26-000027.txt
2026-12-15T10:48:28Z	2026-12-15T05:48:28	200	170595	86405145422321334fea2fe4f6ee79308add2e94be208b4a62213924c2c3b805	d/1528287/0001193125-26-321083.txt
2026-12-15T10:48:28Z	2026-12-15T05:48:28	200	1356304	75a23ed904282440af5a3e649bb4450fd8623af3a63216c9931c0360218b37dd	d/1528287/000152828726000030/npce-20260630.htm
2026-12-15T10:48:29Z	2026-12-15T05:48:29	200	11186	c6de5c57230a0c23cc3f642d49e40febbfad4846d03f899a0367812f2f9bfe46	d/898437/000117184326005012/0001171843-26-005012-index.htm
2026-12-15T10:48:29Z	2026-12-15T05:48:29	200	408721	d7f162b3a3705143cbe64fc6f1d8bbb13c02049da52163ac71a93fe22943dabe	d/898437/0001171843-26-004977.txt
2026-12-15T10:48:30Z	2026-12-15T05:48:30	200	1616694	aa549f94073e1ed3f4a4d3fe9804ab04ef6843c39313d3d1418b244921caa43a	d/898437/0001171843-26-004635.txt
2026-12-15T10:48:32Z	2026-12-15T05:48:32	200	1407306	cfe619117f7ff5ea3d9b25874a0bc328d9942111228ea81ee37738a393be6239	d/898437/000117184326005012/anik20260630_10q.htm
2026-12-15T10:48:32Z	2026-12-15T05:48:32	200	10964	203a2e4bf27c1e317c8a60b421437b1fb69444bd6b802dfe303bb1cb8872df9b	d/1318742/000110465926120228/0001104659-26-120228-index.htm
2026-12-15T10:48:33Z	2026-12-15T05:48:33	200	548782	e768b804ea84d2f7a885422c62ea3e213db7312d4bac2756576d365284eabfc6	d/1318742/0001171843-26-006954.txt
2026-12-15T10:48:33Z	2026-12-15T05:48:33	200	634337	90c64d87970d762d89f74996f218282cdca31eb5996e75257ef9715c9705e40f	d/1318742/0001104659-26-119845.txt
2026-12-15T10:48:34Z	2026-12-15T05:48:34	200	229498	06ffb3b55bd7601e27ca3456c63ff321903897c91498c005306ee29495b34f45	d/1318742/0001104659-26-116266.txt
2026-12-15T10:48:34Z	2026-12-15T05:48:34	200	2370388	448fbe61b430567eaa4e40f105882debcd439b0508796a08c098395ffc88684d	d/1318742/000110465926120228/nclc-20260930x10q.htm
2026-12-15T10:48:35Z	2026-12-15T05:48:35	200	13632	8231787070f39329d2f08c46541323dd4d77cbf4c0adf759678a259aeffbd497	d/1907982/000190798226000129/0001907982-26-000129-index.htm
2026-12-15T10:48:35Z	2026-12-15T05:48:35	200	5944823	13e99a5a27ca4991a1c35117fe2a5390909057122255b4070432bd0d3fab6d72	d/1907982/0001907982-26-000127.txt
2026-12-15T10:48:38Z	2026-12-15T05:48:38	200	166292	63099f7f03079b5dee194cd589baa853a157de92c21c98d0d3ac833dde0bda44	d/1907982/0001907982-26-000123.txt
2026-12-15T10:48:39Z	2026-12-15T05:48:39	200	159683	89daa0e9792edc10520623c6850ad8b7c983654f2877f62a8ee64f1b40c17cc7	d/1907982/0001907982-26-000119.txt
2026-12-15T10:48:39Z	2026-12-15T05:48:39	200	161231	5b18e262391faeaeb18038bd133712c16c368ee0500f84246825a311b43d362c	d/1907982/0001907982-26-000117.txt
2026-12-15T10:48:40Z	2026-12-15T05:48:40	200	155771	2acec88da333d3ef81acb8035e31e4033a5b319711997d900ea01414827134ba	d/1907982/0001907982-26-000109.txt
2026-12-15T10:48:41Z	2026-12-15T05:48:41	200	1229553	2d337262920acac0de0b0f6de368adeb17140069e8760785349f0f2f0367d609	d/1907982/000190798226000129/qbts-20260630.htm
2026-12-15T10:48:41Z	2026-12-15T05:48:41	200	11638	2c1f69f4d4919c55341f74f29688191a54042935c8257cec1952a14d6565996e	d/1843724/000162828026056933/0001628280-26-056933-index.htm
2026-12-15T10:48:42Z	2026-12-15T05:48:42	200	492710	3e79b487a8065aa0f0e4301d83aae342141b97cac1739e20932c5af893a143f5	d/1843724/0001628280-26-056930.txt
2026-12-15T10:48:42Z	2026-12-15T05:48:42	200	1638068	87e39e3603e172a8774cb5897e50bce3e090d225e9b70d72805a7f79d4a88ba8	d/1843724/000162828026056933/lnza-20260630.htm
2026-12-15T10:48:43Z	2026-12-15T05:48:43	200	13311	02d3ca9ba3ca36db091cd76d775390dff1c8d4e5581f24053588efe628b644e1	d/1534120/000153412026000049/0001534120-26-000049-index.htm
2026-12-15T10:48:43Z	2026-12-15T05:48:43	200	431126	fc60c9ab38d7bba3a713cccb15f3af672900650ee85bb732c38462554046c7a3	d/1534120/0001534120-26-000048.txt
2026-12-15T10:48:44Z	2026-12-15T05:48:44	200	1346198	d2b48ed7f81ae2a806bc56259f93a55235b0d0634fb24954ead670267c7abd35	d/1534120/000153412026000049/avtx-20260630.htm
2026-12-15T10:48:45Z	2026-12-15T05:48:45	200	11474	de84aeee8e0377533f6d08ed60513673f6865f2a2319ae28d88a91d5ba4636aa	d/1798562/000110465926096051/0001104659-26-096051-index.htm
2026-12-15T10:48:45Z	2026-12-15T05:48:45	200	578295	9a207b38a0f96769bc7c77c7a4f1aac1cd8da32fe00f69e616da360d2a9ce653	d/1798562/0001104659-26-095883.txt
2026-12-15T10:48:49Z	2026-12-15T05:48:49	200	2088354	4ece6b24c5bee55172cf60e0b6499953c4a8aeaff54ca6e70bf804cfdda43db8	d/1798562/000110465926096051/tmc-20260630x10q.htm
2026-12-15T10:48:50Z	2026-12-15T05:48:50	200	34219	28f2b85756b1f191eff78af1ba10e021f635e5ced7a700d451841759d7a6c550	d/8192/000110935726000080/0001109357-26-000080-index.htm
2026-12-15T10:48:50Z	2026-12-15T05:48:50	200	8970440	f5f7547577c3adf78b0666e2f371ed08687da7689ee739670b796b838b75f781	d/8192/0001109357-26-000077.txt
2026-12-15T10:48:51Z	2026-12-15T05:48:51	200	9535010	8df430e084d694be1b0289af468c81c2dfdc424869017fd2f432add5cdee303e	d/8192/000110935726000080/exc-20260630.htm
2026-12-15T10:48:52Z	2026-12-15T05:48:52	200	11713	f4fdcd2d1320892dc6f28c2499eb4c12edb3c63480da8e7cdc7e5c0e7ff5e094	d/1818844/000110465926096719/0001104659-26-096719-index.htm
2026-12-15T10:48:53Z	2026-12-15T05:48:53	200	368902	121c779b7bf82f1b7aa9b2017489d10ac25af04fdf4fc82c756aca0e4f8c0615	d/1818844/0001104659-26-095512.txt
2026-12-15T10:48:53Z	2026-12-15T05:48:53	200	1747441	cdb1fb1bc7496013ce7f15fc3a275430b70fe6a90ff5e1fea6dc3d91a831eb92	d/1818844/000110465926096719/dwtx-20260630x10q.htm
2026-12-15T10:48:54Z	2026-12-15T05:48:54	200	11853	6e7b783285507a256a6a0e4e1e19a66bf30b63d16f7d3825a6ba3aae202fc322	d/799233/000079923326000039/0000799233-26-000039-index.htm
2026-12-15T10:48:54Z	2026-12-15T05:48:54	200	369145	afdd2ca2a430691006d20cae61f657b28aac5978853f2a2c575949743366b2ac	d/799233/0000799233-26-000037.txt
2026-12-15T10:48:55Z	2026-12-15T05:48:55	200	759926	be8042937a778c19b4c5dd0313e08cdef66ee7fcc99ee8c66f3821f7deb16a27	d/799233/000079923326000039/htld-20260630.htm
2026-12-15T10:48:55Z	2026-12-15T05:48:55	200	11486	d28686f87921aa7306c8b9829b5c45212d0dffa113ad7e128e2488a4ba6e173e	d/1693577/000143774926026460/0001437749-26-026460-index.htm
2026-12-15T10:48:56Z	2026-12-15T05:48:56	200	10921	9bc7ddbd767df68cd84583bd3399828eef1010809a9bdcdd29eb6e34bc4cc442	d/88000/000119312526349320/0001193125-26-349320-index.htm
2026-12-15T10:48:56Z	2026-12-15T05:48:56	200	11888	abea66dbe10bc685a8d09fdbb7c233a57ee3c91212b233e9a17b201d9a807d75	d/2022308/000147793226004932/0001477932-26-004932-index.htm
2026-12-15T10:48:56Z	2026-12-15T05:48:56	200	201183	6a4ec9991d1000735d5ac94f616c726381107b369bd9d1db0919303d1a0b9f6f	d/2022308/0001477932-26-004990.txt
2026-12-15T10:48:57Z	2026-12-15T05:48:57	200	180371	2e47e5fd7e85900db311d9517e102803cf905a7c8d489b0f38868ba895241be6	d/2022308/0001477932-26-004846.txt
2026-12-15T10:48:58Z	2026-12-15T05:48:58	200	181168	a9f662cc406ebff301dd1bd83c493bf9adf51cdf168a8a08a27dbebf093e5a9f	d/2022308/0001477932-26-004535.txt
2026-12-15T10:48:58Z	2026-12-15T05:48:58	200	204529	21736adc902708cecdfb410f7466e413342c710c8ab0af2965e44233fe5c9e1f	d/2022308/0001477932-26-004512.txt
2026-12-15T10:48:59Z	2026-12-15T05:48:59	200	11892	f8bc5f864da93ac1358967b461fd42353872fb337de81dc89d6c1b5884cea875	d/1800227/000162828026051881/0001628280-26-051881-index.htm
2026-12-15T10:49:00Z	2026-12-15T05:49:00	200	1248283	1623ec911db910c422e4fc4ae5f832a4076bd7b187839af083fe27b908eddc01	d/1800227/0001628280-26-051836.txt
2026-12-15T10:49:00Z	2026-12-15T05:49:00	200	217382	44565fdd856fe26b4fe89441e886ff49c26a4bc2fa66f9bfda8f9e32f7904104	d/1800227/0001104659-26-084634.txt
2026-12-15T10:49:00Z	2026-12-15T05:49:00	200	3670211	46bd59c7bf4661b6049b4b64d6169db1b134b4be21ac3e95f2e1abdd00fdb01e	d/1800227/000162828026051881/ppli-20260630.htm
2026-12-15T10:49:01Z	2026-12-15T05:49:01	200	11093	d6e3620cad03108e7b9acb81fd9e6733708bda9fc8681d04723920d7ae0bb495	d/1519751/000119312526335205/0001193125-26-335205-index.htm
2026-12-15T10:49:02Z	2026-12-15T05:49:02	200	1984317	1f22a2d5c3c162ff838ffd9d9c58173e4a0b4af92331b2ebba67d90abba9996e	d/1519751/0001193125-26-332793.txt
2026-12-15T10:49:02Z	2026-12-15T05:49:02	200	149179	11aa57a0be3d7c6fee0d15f87a2a655c64df483048c99cc1541e2411c35dbea0	d/1519751/0001193125-26-326086.txt
2026-12-15T10:49:02Z	2026-12-15T05:49:02	200	3123913	343d021a33d2b1856193067cc10a207044711299dc5d76227f0cacdd6ea2455c	d/1519751/000119312526335205/fbin-20260627.htm
2026-12-15T10:49:03Z	2026-12-15T05:49:03	200	12357	b7ec9b1d345f1d5e720dcc4117a90fd168989f052809d50458af7c40b962ce41	d/898173/000089817326000045/0000898173-26-000045-index.htm
2026-12-15T10:49:03Z	2026-12-15T05:49:03	200	816170	bca12beedd87a205c41869774637e9210241e69dcadc7055b6a20d408d96e156	d/898173/0000898173-26-000042.txt
2026-12-15T10:49:04Z	2026-12-15T05:49:04	200	1635209	c97f2f9ecbffa5fa9f1a1fce95461430e1c79671dfd890a7f2fe596e4c255f79	d/898173/000089817326000045/orly-20260630x10q.htm
2026-12-15T10:49:04Z	2026-12-15T05:49:04	200	12300	2d36b6965af8549276d3ebb09601687096cef59362bcd9893f05166075a42933	d/1347178/000134717826000002/0001347178-26-000002-index.htm
2026-12-15T10:49:04Z	2026-12-15T05:49:04	200	371875	48c144d9e64e1c23f3112f99bf8b3387fb390609612cbc2d327041ed20357c47	d/1347178/0001628280-26-067886.txt
2026-12-15T10:49:05Z	2026-12-15T05:49:05	200	1217563	95baf3c7794bb4cebeae0c91c6856827e90c5f60bd7fd1518cfd61066e3caf09	d/1347178/000134717826000002/vnda-20260930.htm
2026-12-15T10:49:06Z	2026-12-15T05:49:06	200	11705	202fccbd9b5f33c1b913e625ad7ac4535be9f67dc0b41cb6e80c615827dbeb0e	d/1973056/000149315226044953/0001493152-26-044953-index.htm
2026-12-15T10:49:06Z	2026-12-15T05:49:06	200	259851	c3082fa0d51f6842e91db807486b250ba4744912612bc7bf1319732fa268ba1d	d/1973056/0001493152-26-043719.txt
2026-12-15T10:49:06Z	2026-12-15T05:49:06	200	10315	266fa71b96ae955fa61da854ec675f71c5fd551c12cd66f6e8dd8acaa73fe9ec	d/893949/000119312526331513/0001193125-26-331513-index.htm
2026-12-15T10:49:07Z	2026-12-15T05:49:07	200	1638210	f523f45bc311b333a254af3e319b2d3be4a6eaa1d1a9c7af1486393f2d9bc22b	d/893949/0001193125-26-331488.txt
2026-12-15T10:49:08Z	2026-12-15T05:49:08	200	929125	bc5e24ec08a4893fbcfabbec66c7a3fabc459611c0cc7876a9fd190810e1f49a	d/893949/0001193125-26-316225.txt
2026-12-15T10:49:08Z	2026-12-15T05:49:08	200	1212608	c3e357b237054dd2a93c6b3f67dce85c4ab56c3c49d04acbc43ab0fb498ec106	d/893949/0001193125-26-304033.txt
2026-12-15T10:49:09Z	2026-12-15T05:49:09	200	1695685	96d50aeda178912bf2b907583e54f91e4902ba7c4ff14ab3e0f85acf57c8926f	d/893949/000119312526331513/md-20260630.htm
2026-12-15T10:49:09Z	2026-12-15T05:49:09	200	10027	940f0a548ab34967ffd7cf1f761724da98202ce5daecd5f2324d37965ee5a278	d/1791145/000119312526349269/0001193125-26-349269-index.htm
2026-12-15T10:49:10Z	2026-12-15T05:49:10	200	11715	0b50658ec8863837f881949d623ba2cb94e49efe8c9b9cd441aa2f18a3b09af1	d/1716947/000149315226037817/0001493152-26-037817-index.htm
2026-12-15T10:49:10Z	2026-12-15T05:49:10	200	285886	4f66fbe0d8bfb228da366b9ba6fce369a97031a72ed159fbab23cfaf9190f413	d/1716947/0001493152-26-037794.txt
2026-12-15T10:49:11Z	2026-12-15T05:49:11	200	6187820	eb2a57e2eae1203408974f8cd867444849f2af4a70c0759f2ed0e38bebfbfa85	d/1716947/0001493152-26-036268.txt
2026-12-15T10:49:12Z	2026-12-15T05:49:12	200	1112505	933d8733636f8f57fe910bf77c7d59305e30c73f81453ba9831d29964ee0a9dc	d/1716947/000149315226037817/form10-q.htm
2026-12-15T10:49:13Z	2026-12-15T05:49:13	200	11331	6d4289ec879d3a93e26e06ce62469be6c178afb67df724608cdcac08ef54b71c	d/62709/000006270926000258/0000062709-26-000258-index.htm
2026-12-15T10:49:13Z	2026-12-15T05:49:13	200	11806	d7a51ca5302c30dec8981eeac83898273c61ee6c6ac2f185c8c1adfe10218936	d/1347858/000110465926097172/0001104659-26-097172-index.htm
2026-12-15T10:49:13Z	2026-12-15T05:49:13	200	395506	c19d090b32487f6b029eecf3c9d16bcf7dd1e842d09e32650d1d92534406bd19	d/1347858/0001493152-26-037524.txt
2026-12-15T10:49:14Z	2026-12-15T05:49:14	200	208641	b43fccd721aa4f76594aae28720242178e957a99149d71d4bdedd1185b09068d	d/1347858/0001493152-26-036144.txt
2026-12-15T10:49:15Z	2026-12-15T05:49:15	200	2415790	215a12220eba794b0deda2b9d5e6aebe0bd149dc49811ec10341dc62cb7f8a41	d/1347858/000110465926097172/xxii-20260630x10q.htm
2026-12-15T10:49:15Z	2026-12-15T05:49:15	200	11685	79dbece3e89ee981c2c6094481d267943a062739ce06073bafeb016244e04b72	d/1083522/000149315226037522/0001493152-26-037522-index.htm
2026-12-15T10:49:16Z	2026-12-15T05:49:16	200	237242	dc7939ba11da941b7b40155153f6878f9091e37dc297ef074cfa09384f2ed059	d/1083522/0001493152-26-037154.txt
2026-12-15T10:49:16Z	2026-12-15T05:49:16	200	11653	abcde6df2423ec6cddea7e636f21ff73991f4d45efdf11ea85d4ad85b315db87	d/1397016/000149315226037119/0001493152-26-037119-index.htm
2026-12-15T10:49:16Z	2026-12-15T05:49:16	200	326053	78f4a10681c14dd176b551f9d48a304eb66d2312e8dc3cd373d3bd0519510ceb	d/1397016/0001493152-26-037114.txt
2026-12-15T10:49:17Z	2026-12-15T05:49:17	200	453828	7b760827f6d901142f2b0c0f63cf38a1d2d27b38ff25a95d20b0c50ee22d228d	d/1397016/0001493152-26-033931.txt
2026-12-15T10:49:18Z	2026-12-15T05:49:18	200	1987884	a50e20b0818e65fea193fd5f677dfa653924a71da1428e63de87b0e320a84553	d/1397016/000149315226037119/form10-q.htm
2026-12-15T10:49:19Z	2026-12-15T05:49:19	200	11562	6ddd20d61a60b8bd1d60e41f97b850e32f715a46a972f63616f006320bf6e53f	d/1650664/000165066426000083/0001650664-26-000083-index.htm
2026-12-15T10:49:19Z	2026-12-15T05:49:19	200	323398	35044a532ec74be7d4ed08ecaf80a210993bd294902e0d640b97faa02900feb2	d/1650664/0001650664-26-000082.txt
2026-12-15T10:49:21Z	2026-12-15T05:49:21	200	1060763	b0307374d2aed904996b417f69f60ca09bcb3a99d7825ece0ed8802ba6ab1080	d/1650664/000165066426000083/edit-20260630.htm
2026-12-15T10:49:21Z	2026-12-15T05:49:21	200	11207	130b56cbc3a13e725a9282aad5cbc0758f0e2d5f740db99dd1075e6328efb34a	d/874396/000087439626000043/0000874396-26-000043-index.htm
2026-12-15T10:49:22Z	2026-12-15T05:49:22	200	560619	8d37cc11392315731e4a5912cae081a506de72feaab7c4ffd803c50348718c2d	d/874396/0000874396-26-000039.txt
2026-12-15T10:49:23Z	2026-12-15T05:49:23	200	1343580	44ea102d942864247c0ae419386b9d9b220cc0a639ea38c1472989915ce81d72	d/874396/000087439626000043/lcut-20260630.htm
2026-12-15T10:49:24Z	2026-12-15T05:49:24	200	11838	ea4a9068d52cf25d8fcc283dcbdc20535fcdb6196712dd22f5d09bf17a14b09f	d/2093507/000182912626008774/0001829126-26-008774-index.htm
2026-12-15T10:49:25Z	2026-12-15T05:49:25	200	264945	fcaa4a7172012a0a1ea5cbcc867abcd8d6491e7130fd3322e9ac60d0cebcf6bc	d/2093507/0001829126-26-008636.txt
2026-12-15T10:49:26Z	2026-12-15T05:49:26	200	293803	c83a60e73c0ce758850e3fe52888ee33bbda07b909368c945c7a9b130cdb6409	d/2093507/0001829126-26-008417.txt
2026-12-15T10:49:26Z	2026-12-15T05:49:26	200	15005	dcefb81130bcab3f2aecde510e216f410058a6064399fdad23f894bd4aaca255	d/1711799/000171179926000055/0001711799-26-000055-index.htm
2026-12-15T10:49:26Z	2026-12-15T05:49:26	200	11562	953dd7f003be6b7def9b52d6526dfbc0a098dd928c6c4e5b59afb8f44376a8de	d/1512762/000110465926091262/0001104659-26-091262-index.htm
2026-12-15T10:49:27Z	2026-12-15T05:49:27	200	493189	ed86f61db231cd2525782cabda7fe6d2a5ac631af89b908144e851666024d203	d/1512762/0001104659-26-091188.txt
2026-12-15T10:49:28Z	2026-12-15T05:49:28	200	2381976	6b1573f8332f2b21ecb3b5cbeb624fa0cdbed8c10d40f67c60a85809842812ea	d/1512762/000110465926091262/chrs-20260630x10q.htm
2026-12-15T10:49:30Z	2026-12-15T05:49:30	200	12173	d7fea11b658b147c849eec4ce8f1698028ceeb7d3523d1a8960660073253b520	d/72971/000007297126000302/0000072971-26-000302-index.htm
2026-12-15T10:49:30Z	2026-12-15T05:49:30	200	11596	5bc8787d32b606f1383d24da5fe04850d6dcb3fd2c517d99a3e3764839d4576f	d/894671/000089467126000052/0000894671-26-000052-index.htm
2026-12-15T10:49:31Z	2026-12-15T05:49:31	200	13133	1ed32d54cf5558b0ddc2a097f6a2064b3cf0f5ebdc73073448e125b8418f9b03	d/1842952/000162828026053347/0001628280-26-053347-index.htm
2026-12-15T10:49:31Z	2026-12-15T05:49:31	200	5250007	614fc5607410b46e7a559683f8ad2cd5c3bc8d9e53fae65bb3ef6b39b21bda06	d/1842952/0001628280-26-053378.txt
2026-12-15T10:49:32Z	2026-12-15T05:49:32	200	153800	aee86a6506a47fe4292c7422f0981e47c2957b6aa766d7c7a07e9d953cf4bd79	d/1842952/0001628280-26-051399.txt
2026-12-15T10:49:33Z	2026-12-15T05:49:33	200	26546	e852ab0a09aba53af2497c752b62397f792a86954ef8c1327fd6d924c288a5fa	d/1679268/000162828026068605/0001628280-26-068605-index.htm
2026-12-15T10:49:33Z	2026-12-15T05:49:33	200	792645	254bfe8ecf55fd14a82b26b3c3c6740337f5e08917e5596f19ca1213901f0b5a	d/1679268/0001628280-26-068445.txt
2026-12-15T10:49:34Z	2026-12-15T05:49:34	200	651710	c6a83c08b7879a8c20ef07b7c7314041e317a049cf28f50dc4d13bd8033b9491	d/1679268/0001628280-26-068441.txt
2026-12-15T10:49:35Z	2026-12-15T05:49:35	200	1671923	847ae076b422e25c48220b81731fdae35be1924bd16ffe7ee27092a173d3b8a5	d/1679268/000162828026068605/tusk-20260930.htm
2026-12-15T10:49:35Z	2026-12-15T05:49:35	200	12693	520fe0adee2e96313cdb00869d9ca554a6f9b66f480a32ba813dc74893f8576b	d/1043000/000104300026000032/0001043000-26-000032-index.htm
2026-12-15T10:49:36Z	2026-12-15T05:49:36	200	669129	b43e9268aa230f3b309ea4bdd64ca09cc887640bfe05dd4ab00e1150f9b6db9c	d/1043000/0001193125-26-342676.txt
2026-12-15T10:49:37Z	2026-12-15T05:49:37	200	8820372	d35bc00be2960132543dfe1543dd25d814cf28ca6cf32beff06d0cf82135d0a1	d/1043000/0001043000-26-000030.txt
2026-12-15T10:49:38Z	2026-12-15T05:49:38	200	1680570	a0d0321d5c186d6c0f2223b6ecae1b12049df2fe3d935b912c15eb1f12f56a1e	d/1043000/000104300026000032/snda-20260630.htm
2026-12-15T10:49:39Z	2026-12-15T05:49:39	200	11827	49899e76f0d79f570beccb838873909fedb436e61d9ca36e215efc03db72cde5	d/1060391/000106039126000327/0001060391-26-000327-index.htm
2026-12-15T10:49:39Z	2026-12-15T05:49:39	200	1204020	409ac31d03e92c3af3fe18cb8b14a2d3f5c49e722e69c5103206866801bb1b11	d/1060391/0001060391-26-000326.txt
2026-12-15T10:49:40Z	2026-12-15T05:49:40	200	2318601	f2263e18b005d2a8829b21292c7739ef6943840ca6e97dba3e674a10365ac02d	d/1060391/000106039126000327/rsg-20260930.htm
2026-12-15T10:49:41Z	2026-12-15T05:49:41	200	12417	369ba9b77dfe9ab18a976f2d4ed16746d62e1477d655fe30f56f44160db21b4f	d/1193311/000119331126000019/0001193311-26-000019-index.htm
2026-12-15T10:49:41Z	2026-12-15T05:49:41	200	2629990	59f25dc8318ddad28b4eb632c53f0f506ac095213af71b0264c190745fdc258a	d/1193311/0001193125-26-336875.txt
2026-12-15T10:49:42Z	2026-12-15T05:49:42	200	5542081	0dfcf5105c0d1029870c6c61d55ec00542f8714d47dfc052adbeab346f0cab07	d/1193311/000119331126000019/c311-20260630x10q.htm
2026-12-15T10:49:43Z	2026-12-15T05:49:43	200	10137	f03936ad0d2cec7007674fd234821035f38e77a01910662acef6e45918bd1835	d/1789972/000119312526336717/0001193125-26-336717-index.htm
2026-12-15T10:49:43Z	2026-12-15T05:49:43	200	334703	83e6c3fd271baec52057569940cb4ed85d3ef9c896599daf5fa491e578789bfa	d/1789972/0001193125-26-336700.txt
2026-12-15T10:49:44Z	2026-12-15T05:49:44	200	1954639	6dc32b24aa3c61831892d6500a2e7dc0530e42205401645dfe41e9cf1f74c0bf	d/1789972/000119312526336717/cgem-20260630.htm
2026-12-15T10:49:45Z	2026-12-15T05:49:45	200	11853	227e11448bfd0d07c8357381aa00cb742ecefc40eb47239552cc3fdd7cee085c	d/1021561/000114036126032055/0001140361-26-032055-index.htm
2026-12-15T10:49:45Z	2026-12-15T05:49:45	200	863062	dbc3ff681789028200bf3103e09538b689f3fff31b9005be5956674523f2a1c4	d/1021561/0001140361-26-032025.txt
2026-12-15T10:49:46Z	2026-12-15T05:49:46	200	1851499	4c74aef4b76e73339f4bb74029ac4a4b5433eaa72a05990d6f71251209e39ffd	d/1021561/000114036126032055/ef20075180_10q.htm
2026-12-15T10:49:47Z	2026-12-15T05:49:47	200	11724	d8e098863451c1af12b5027d46d6506f84313b1530ce875ee9435075ffb228c3	d/1631569/000163156926000038/0001631569-26-000038-index.htm
2026-12-15T10:49:47Z	2026-12-15T05:49:47	200	12275	cd1dae3cd6d9559928d8a18842d002120cc3929f39320b715fde278a72cef37b	d/1819810/000181981026000124/0001819810-26-000124-index.htm
2026-12-15T10:49:48Z	2026-12-15T05:49:48	200	1238488	b9319109fff7c3761c4e73d3bcc933cf4a16fb460fbf845c792fe41a7ee6c18c	d/1819810/0001819810-26-000121.txt
2026-12-15T10:49:48Z	2026-12-15T05:49:48	200	2325976	baff06a06eb10ae875e8d0f297a240828f3e38d1d8e0fe4a6c40dad71060cc13	d/1819810/000181981026000124/rdw-20260630.htm
2026-12-15T10:49:50Z	2026-12-15T05:49:50	200	11872	12cb627cc456da0e68879dcab5ef4b0e194d70fb460af17a08fa3ef2a6215aa0	d/2096997/000119312526346958/0001193125-26-346958-index.htm
2026-12-15T10:49:50Z	2026-12-15T05:49:50	200	411432	db6d5a15d89921012f991ea19e33f443c48c737ee7280bd7575c669232d9cf28	d/2096997/0001193125-26-346919.txt
2026-12-15T10:49:52Z	2026-12-15T05:49:52	200	3060429	2e00671432740ca1f1ce911a21dbe88e27415330ac373b7cf54e02033a67b7d3	d/2096997/000119312526346958/ck0002096997-20260630.htm
2026-12-15T10:49:53Z	2026-12-15T05:49:53	200	11608	241ab2dde951e62e81a44780138e043e601fb82dc8f4e977beb9dfe6e50ce822	d/849399/000084939926000083/0000849399-26-000083-index.htm
2026-12-15T10:49:54Z	2026-12-15T05:49:54	200	526146	b20d33f70a802815020bc2aa05a95ad854eb5e76752aa6c456eebbb3df755855	d/849399/0000849399-26-000081.txt
2026-12-15T10:49:54Z	2026-12-15T05:49:54	200	220538	a2f67541d83b182c0df497e9e63ff5d91cf9e6437f47c5cfbbe5b8e8ba40f169	d/849399/0000849399-26-000079.txt
2026-12-15T10:49:55Z	2026-12-15T05:49:55	200	1451886	8dd43607fb31def7f976ce55d5b64836c13a17f2d0bb02297b22ffbb6277d0ba	d/849399/000084939926000083/gen-20261002.htm
2026-12-15T10:49:55Z	2026-12-15T05:49:55	200	10323	903ae2ae87e20ac4d435c6ad1ec6576f43dfa3137221472f2895553fa26bdc18	d/760498/000119312526339980/0001193125-26-339980-index.htm
2026-12-15T10:49:55Z	2026-12-15T05:49:55	200	11877	272faee18a514d5bc22d650709fba0edd0135f5adf3b6595b175523f1b12337c	d/27996/000002799626000112/0000027996-26-000112-index.htm
2026-12-15T10:49:56Z	2026-12-15T05:49:56	200	521029	a2ccb01e176f3b00a3512d8e8f3f06408f163efaea35fe28e4e57f88b4fc1f75	d/27996/0000027996-26-000109.txt
2026-12-15T10:49:58Z	2026-12-15T05:49:58	200	1866518	892325b3f2f62ebaf317cf7e1525e98710ab93ddabbb648d72389559dbbbd518	d/27996/0001104659-26-089269.txt
2026-12-15T10:49:58Z	2026-12-15T05:49:58	200	1531616	6b046980f1bf25dd8159965553346b39a088b28c6f59b19b94130a14b3c87b75	d/27996/000002799626000112/dlx-20260630.htm
2026-12-15T10:49:59Z	2026-12-15T05:49:59	200	11370	a7a7c0b67d0ac30fd3bca89dff9aa8ef9eb6a416c6339ed6b874f226ff4a2133	d/1392380/000162828026054462/0001628280-26-054462-index.htm
2026-12-15T10:49:59Z	2026-12-15T05:49:59	200	654409	a46a533e271695262384872c2eca1757e8b02d3f16a0609a8a308f443d56c3b4	d/1392380/0001628280-26-054278.txt
2026-12-15T10:50:00Z	2026-12-15T05:50:00	200	228272	4e17d6a11da3a77c1c0cc9946eeffa7710425c38c675cb4ec5c759fce205e805	d/1392380/0001104659-26-084096.txt
2026-12-15T10:50:02Z	2026-12-15T05:50:02	200	244105	3256a4f761a9f27497ce5da372a797bf4a18b0e99c6c788661daf2d6b26acff6	d/1392380/0001104659-26-083740.txt
2026-12-15T10:50:03Z	2026-12-15T05:50:03	200	1931474	ef684372500c72b5c151cf1512deac2d56a70f9c1f234a7c636915ec47cf79fb	d/1392380/000162828026054462/gevo-20260630.htm
2026-12-15T10:50:03Z	2026-12-15T05:50:03	200	11657	5d67c0fd57576294801e663e77fa71b15e561fe90c7972e3076400083ed420c0	d/733590/000162828026054111/0001628280-26-054111-index.htm
2026-12-15T10:50:04Z	2026-12-15T05:50:04	200	10662	aacae5e2808d0a1d50d4a540c4771f6adae05f99d1b955f7b00823818e343184	d/1468748/000119312526349251/0001193125-26-349251-index.htm
2026-12-15T10:50:04Z	2026-12-15T05:50:04	200	309633	9b19132a6499c231fadeb49bef983519a91dc5ef7821a979638d9a254dd314ce	d/1468748/0001193125-26-349107.txt
2026-12-15T10:50:05Z	2026-12-15T05:50:05	200	2222044	a47f5bd4f9dfe313249c9badf848a5da24157153e91020c7f16bfd5fe3b5503f	d/1468748/000119312526349251/kod-20260630.htm
2026-12-15T10:50:05Z	2026-12-15T05:50:05	200	12046	d7699e052f018c7b6c3f8413df06cf36c8bafa9eb73ad194a5199c8f8bbc3cf3	d/1816708/000181670826000090/0001816708-26-000090-index.htm
2026-12-15T10:50:06Z	2026-12-15T05:50:06	200	268616	b189966c2b01a4d8c92ad680f8176545a2b1882f05002b83375aaa2324001c3b	d/1816708/0001816708-26-000092.txt
2026-12-15T10:50:07Z	2026-12-15T05:50:07	200	467336	47f5073db97fff44b217d5c3374699c3089e7898f713eaa53995dda68ab38c9d	d/1816708/0001816708-26-000082.txt
2026-12-15T10:50:07Z	2026-12-15T05:50:07	200	2064373	2db7af0927a90f82c907c84eced5b417810769d66524ae3f56b80b67ff9abf79	d/1816708/000181670826000090/owlt-20260630.htm
2026-12-15T10:50:08Z	2026-12-15T05:50:08	200	11395	31e775f6ebf2e833e15b0081c88b4eec5d1b1956d70c0074ed09e8d1d46673d2	d/1692345/000110465926094721/0001104659-26-094721-index.htm
2026-12-15T10:50:09Z	2026-12-15T05:50:09	200	11236	a3113b05319afc89bb7170d785e5869fc6bf780caffbb0d57c8da59fad6c9243	d/1541119/000154111926000024/0001541119-26-000024-index.htm
2026-12-15T10:50:09Z	2026-12-15T05:50:09	200	11823	49eca5f160d6f748b408f8b12c2815751064d3f867ab4eb652859b7946ed6215	d/1754170/000110465926092710/0001104659-26-092710-index.htm
2026-12-15T10:50:09Z	2026-12-15T05:50:09	200	943881	c1ca22d45f3cb111b7bf065c0638426d8cc55929ed9ea9da9b1413c2ede1de0f	d/1754170/0001104659-26-091978.txt
2026-12-15T10:50:10Z	2026-12-15T05:50:10	200	2168961	1ea715e8745ac521b3cfb3db093e8bbad393fc086c15bd7a5c9a381a6f0808ca	d/1754170/000110465926092710/asle-20260630x10q.htm
2026-12-15T10:50:10Z	2026-12-15T05:50:10	200	11627	17d01f20f71d64186b4031c4a0cdf0826302722d093eeb9c99374d250224e393	d/88205/000008820526000053/0000088205-26-000053-index.htm
2026-12-15T10:50:11Z	2026-12-15T05:50:11	200	893735	dc95f9eaf29c52e2b1616c1f32020b8c3d5bd955d717c1ff922c2e809cf151fc	d/88205/0000088205-26-000052.txt
2026-12-15T10:50:11Z	2026-12-15T05:50:11	200	160720	3e86ea22128ea7327de2f1c1dbf664fd1cd8765946beb71b502c2038dd10e824	d/88205/0000088205-26-000045.txt
2026-12-15T10:50:12Z	2026-12-15T05:50:12	200	1826261	82bcb0cf904b038a7b1c3d0d34a46b8038441ca38e11fc726c45eac7e3bdce77	d/88205/000008820526000053/spxc-20260627.htm
2026-12-15T10:50:12Z	2026-12-15T05:50:12	200	12352	594128fb4111bd52ef5260c0786062edc2e8c074f6eaca3f279bd065bfc12fed	d/768899/000076889926000026/0000768899-26-000026-index.htm
2026-12-15T10:50:12Z	2026-12-15T05:50:12	200	6441056	4080e44283de6e481029b1533be0e069e9a0a091a04d131bc2fa74aa7efccf62	d/768899/0000768899-26-000025.txt
2026-12-15T10:50:13Z	2026-12-15T05:50:13	200	1095587	05da21d44a0dd8125d855a84ea913d6b90821363789a6114b9d13ed17348d3ac	d/768899/000076889926000026/tbi-20260628.htm
2026-12-15T10:50:14Z	2026-12-15T05:50:14	200	15670	3ded553c18dd8ec035b4cf4f7989c367dde86ae77feb7c328023c3434ab338b8	d/1026214/000102621426000063/0001026214-26-000063-index.htm
2026-12-15T10:50:14Z	2026-12-15T05:50:14	200	10300	f8e766b1f746b8c5f09f828cf7237ed96c03d4cb2858fcca2cf6986fd0ece55d	d/716314/000119312526336752/0001193125-26-336752-index.htm
2026-12-15T10:50:14Z	2026-12-15T05:50:14	200	462392	dbdfb3cd62bb235f708462d5d0331a2c54f22c410087fabffe77ebdcd010ae99	d/716314/0001193125-26-336614.txt
2026-12-15T10:50:15Z	2026-12-15T05:50:15	200	2197964	22a453493109acf78f245e4f53a3107dedc35207b411de07351e0ec86fa0889c	d/716314/000119312526336752/ghm-20260630.htm
2026-12-15T10:50:16Z	2026-12-15T05:50:16	200	12281	6d453f91d210365896cfc97ce6c2f6e1aa5329cc97939f1b3d9ded88a89d6b72	d/1944366/000194436626000066/0001944366-26-000066-index.htm
2026-12-15T10:50:17Z	2026-12-15T05:50:17	200	14127	89a0dae9e512b27ac0d667cf4092142dafbea028a21962a35aca7842f125cd0d	d/899051/000089905126000118/0000899051-26-000118-index.htm
2026-12-15T10:50:17Z	2026-12-15T05:50:17	200	11991	c40e2ba4eb40c07d57458096b1ef251f04a2aad29e6672fe86fbf8745d535ea9	d/1781755/000178175526000049/0001781755-26-000049-index.htm
2026-12-15T10:50:17Z	2026-12-15T05:50:17	200	12291	7d319eab54f632ffba9c0f83806df65261f3c9f2ba5a2919edc3465501b686c1	d/1853138/000162828026054835/0001628280-26-054835-index.htm
2026-12-15T10:50:18Z	2026-12-15T05:50:18	200	483738	572481385e4f5f2380904858eb7d374a4fee9473017d2815d45d5b8025012ef9	d/1853138/0001628280-26-054331.txt
2026-12-15T10:50:18Z	2026-12-15T05:50:18	200	1718555	a45c1b116a1e3cfcfffd82cfbd3c4830a15797b243fb0209df0f2fd0869df46b	d/1853138/000162828026054835/kdk-20260630.htm
2026-12-15T10:50:19Z	2026-12-15T05:50:19	200	10009	41a47918b518e77f6396ecd1e493d4c618de39ebd6287b3fbb7a2472f8e47158	d/2017636/000119312526352198/0001193125-26-352198-index.htm
2026-12-15T10:50:19Z	2026-12-15T05:50:19	200	11903	ae5668c96ed0797b9c42bb95cfcbd7ca8f7c710faf8e757662e2db489b6f814d	d/310158/000031015826000212/0000310158-26-000212-index.htm
2026-12-15T10:50:20Z	2026-12-15T05:50:20	200	1353418	3cf071076e8a80dc13f4ac987e977963c1bd7b59fe488c04b6ac0cec0ac69e61	d/310158/0001104659-26-090045.txt
2026-12-15T10:50:20Z	2026-12-15T05:50:20	200	2980484	f892da8c1760972daef5763fb23f1e36269566ff192af018a473aaa39d85d032	d/310158/000031015826000212/mrk-20260630.htm
2026-12-15T10:50:21Z	2026-12-15T05:50:21	200	12214	477e623eb41f15afe8ef5064ea1435c35023afd33bcb06e3692a58390dbbb54b	d/1057352/000105735226000066/0001057352-26-000066-index.htm
2026-12-15T10:50:21Z	2026-12-15T05:50:21	200	3302753	74f4caf24c49b4dba081a1cc0eaec5e3134099740adac8f06778a3e2b770c2e5	d/1057352/0001057352-26-000061.txt
2026-12-15T10:50:22Z	2026-12-15T05:50:22	200	1458609	6387613d8579278ed414a4c0c891423f3aeefc3a8b91b8f23eaadefb1ed96fd5	d/1057352/0001057352-26-000054.txt
2026-12-15T10:50:23Z	2026-12-15T05:50:23	200	1832961	0acae82ac1272b0e1fe79c5d18dd0846bf2c9a3a2a87cd339fd886793b40f167	d/1057352/000105735226000066/csgp-20260630.htm
2026-12-15T10:50:23Z	2026-12-15T05:50:23	200	12915	592e8970f24d611f96b27db82be996b6b11d1d514b4d3e811046f042d9c02654	d/851968/000085196826000041/0000851968-26-000041-index.htm
2026-12-15T10:50:24Z	2026-12-15T05:50:24	200	2162313	64278e9339c699931521ab85d916d202c22c824df17cd4168720da5f40de34f6	d/851968/0000851968-26-000038.txt
2026-12-15T10:50:24Z	2026-12-15T05:50:24	200	1584104	f3a28825e2579ed9f39f34da1a414143dd888ce6405d7a4f17d398bca48365d4	d/851968/000085196826000041/mhk-20261003.htm
2026-12-15T10:50:25Z	2026-12-15T05:50:25	200	11766	0dd46166d088f6b1be935781743476171734bf811db702d32d2e37094da19b8b	d/1716166/000149315226038336/0001493152-26-038336-index.htm
2026-12-15T10:50:26Z	2026-12-15T05:50:26	200	230534	f8ca4c742aa2d99945ca0bdb76baa5b6571b734c284e814db363142f5a351484	d/1716166/0001493152-26-037173.txt
2026-12-15T10:50:26Z	2026-12-15T05:50:26	200	677213	7c26cd0ae7ddfcce2575679b5381b9787e2e5231fc4a66550162ef3a39cb2cf3	d/1716166/0001493152-26-035867.txt
2026-12-15T10:50:27Z	2026-12-15T05:50:27	200	12740	44b125c92e05bef973f8743b131685ab8a64b2495cc39c40f9a3247d9bd3d067	d/2032966/000162828026053831/0001628280-26-053831-index.htm
2026-12-15T10:50:27Z	2026-12-15T05:50:27	200	558897	adce3393b3d0bd1a93a1949d48c0d68153a535f46bcf92e789c230b6ebd9c01a	d/2032966/0001628280-26-053818.txt
2026-12-15T10:50:28Z	2026-12-15T05:50:28	200	1545366	133c22d53bf1065b27409e98f6a1fd2695d59eb290e8bcb094c231314ae42e16	d/2032966/000162828026053831/tic-20260630.htm
2026-12-15T10:50:28Z	2026-12-15T05:50:28	200	11583	4421eaecbfc5d26faf90a4ecf90dfe41494ee7cb025e128ff527d3600a2d1aca	d/1325618/000162828026051402/0001628280-26-051402-index.htm
2026-12-15T10:50:28Z	2026-12-15T05:50:28	200	335467	4216d63834da2680192376c3a897f5d1b24346d07d389f104a3625a919cc38d8	d/1325618/0001628280-26-051240.txt
2026-12-15T10:50:29Z	2026-12-15T05:50:29	200	9962	ebd67b84f8fe679b1e2ce9e7d41bab9dfbeaa15a7539f7d2d43bd47b0950cf14	d/813298/000119312526386417/0001193125-26-386417-index.htm
2026-12-15T10:50:29Z	2026-12-15T05:50:29	200	956264	3b1d1a9f3a14fc9251c95ad5ffd616e8d3e2c28cad83bd6590f2aa54a083eee3	d/813298/0001193125-26-385888.txt
2026-12-15T10:50:31Z	2026-12-15T05:50:31	200	464915	6e8d8f72f371ea03e059f50709dd6417dfa09cda90e162d5b17ba5407d378440	d/813298/0001193125-26-380226.txt
2026-12-15T10:50:31Z	2026-12-15T05:50:31	200	200347	441ce394af0164a2adbe3b9b1c209394f3e3aa9aafaff97868f0eeac8a57a115	d/813298/0001193125-26-357135.txt
2026-12-15T10:50:32Z	2026-12-15T05:50:32	200	2343867	d3e03a8bb8607e197327ce08dc04dad9b83c729e2cc38dae5ada543ed021d665	d/813298/000119312526386417/dxlg-20260801.htm
2026-12-15T10:50:33Z	2026-12-15T05:50:33	200	12133	189c82632d377fbd88ee2890a85936848f1705c1cb58310f40756da11e245b2f	d/1326190/000132619026000052/0001326190-26-000052-index.htm
2026-12-15T10:50:33Z	2026-12-15T05:50:33	200	356937	973c1b0204db5b6cb6ec6231bd0b78d06f5327356ade03b8908c0d18e5809c70	d/1326190/0001326190-26-000049.txt
2026-12-15T10:50:33Z	2026-12-15T05:50:33	200	215569	cbfb15a152e3e19b5508a22772eced4c3b3d81dc98d979358c92407b6f688fb0	d/1326190/0001326190-26-000044.txt
2026-12-15T10:50:34Z	2026-12-15T05:50:34	200	1441968	7721e07cf4a3cd47faa86323d162d3927035f9ae44c7807a1d90c351c912a722	d/1326190/000132619026000052/alt-20260630x10q.htm
2026-12-15T10:50:35Z	2026-12-15T05:50:35	200	12115	85358d20c1a15be0e210df2dd8e405c5bff7ac526aaca71abb54c2183d922f42	d/1601712/000160171226000033/0001601712-26-000033-index.htm
2026-12-15T10:50:35Z	2026-12-15T05:50:35	200	11384	c3f261243083f6628d184571f6323fee2cb06ad11185b096f65449b0f33e0361	d/714562/000071456226000053/0000714562-26-000053-index.htm
2026-12-15T10:50:35Z	2026-12-15T05:50:35	200	12345	5441b22c68c8fda46f364598ccaf8d579d6e475a2b575951763be183b863f739	d/1477720/000147772026000060/0001477720-26-000060-index.htm
2026-12-15T10:50:36Z	2026-12-15T05:50:36	200	558677	98c541bb9bb05107859838e9ce24462dc582e015c9cae6f8735b1dc003ae3a90	d/1477720/0001477720-26-000058.txt
2026-12-15T10:50:37Z	2026-12-15T05:50:37	200	145544	dcf0bc16eb3d37540bdaa30e07c8e411c42e1de9eff1fc45e70112ec68b63bce	d/1477720/0001628280-26-059413.txt
2026-12-15T10:50:38Z	2026-12-15T05:50:38	200	1765342	142836a135d2a99cbf63b4597ed0fb8ee5c89bbaada87e2b25ff6f7378d97f24	d/1477720/000147772026000060/asan-20260731.htm
2026-12-15T10:50:38Z	2026-12-15T05:50:38	200	11143	1cfe1019595124ca3a8fac03b147042875b56bdb30adeddd310173cdc48babb1	d/1501989/000119312526337950/0001193125-26-337950-index.htm
2026-12-15T10:50:39Z	2026-12-15T05:50:39	200	477088	641d4dbfe290138a5bac6a592ab574d97a88676c883facd333597c3393245d97	d/1501989/0001193125-26-338009.txt
2026-12-15T10:50:39Z	2026-12-15T05:50:39	200	139395	8596e4a50faea7b3eac28ffaa1255c863d622d4637211e835e3f33b4f58427a3	d/1501989/0001193125-26-316929.txt
2026-12-15T10:50:41Z	2026-12-15T05:50:41	200	9992	63d5b56995c4bd1a4b28641ec28a3a7ba9391fd1a5b868e3c431fc44fef04722	d/106535/000119312526441693/0001193125-26-441693-index.htm
2026-12-15T10:50:42Z	2026-12-15T05:50:42	200	12366	15431405f01aa7cefaae88c390d72505691a4dd4ccf5b727d74303feda8c13f1	d/1796209/000162828026068186/0001628280-26-068186-index.htm
2026-12-15T10:50:42Z	2026-12-15T05:50:42	200	879050	07c6aa0314dc6b098fca02002f2ddb12961da85f96ca860957ee7d8c20b1db15	d/1796209/0001628280-26-068030.txt
2026-12-15T10:50:43Z	2026-12-15T05:50:43	200	2051708	781b333b872f3dfa9b893aa934745981913c6f76322d33619f58aa7b5090ad1c	d/1796209/000162828026068186/apg-20260930.htm
2026-12-15T10:50:43Z	2026-12-15T05:50:43	200	13834	cf3ee51fe327310cdbf894384e35d770ede3bf10ece759ac75bd86da9adcbad8	d/1095565/000143774926026301/0001437749-26-026301-index.htm
2026-12-15T10:50:44Z	2026-12-15T05:50:44	200	466425	81ef445809900fbc18ffc438a824639f78f3953380e594d2928e91e4fa118253	d/1095565/0001437749-26-025455.txt
2026-12-15T10:50:44Z	2026-12-15T05:50:44	200	169637	9fae2f7b26583909d379a5e9cb41f4637ee4e38d7c21aba3aa8c091691554929	d/1095565/0001437749-26-024890.txt
2026-12-15T10:50:45Z	2026-12-15T05:50:45	200	1025300	9269752ee929c7845ebab8291dbf09f126498a06a3b777a7e7edea448f456b16	d/1095565/000143774926026301/hstm20260630_10q.htm
2026-12-15T10:50:46Z	2026-12-15T05:50:46	200	13515	39effd7b2d1a6ab8721b93fe69c0fe09f8d5ef9a2064268df25ff4902e5435d2	d/1768267/000162828026054339/0001628280-26-054339-index.htm
2026-12-15T10:50:46Z	2026-12-15T05:50:46	200	6842824	d34ce4623f327f2e915b6f303f92dd040c3ff1614728fa9cc958508e402e2cb9	d/1768267/0001628280-26-054286.txt
2026-12-15T10:50:48Z	2026-12-15T05:50:48	200	1567340	36cd4c4f792db050374d8ad2e7e850ea93f12169e369edfb1fea9affd294871b	d/1768267/000162828026054339/crnc-20260630.htm
2026-12-15T10:50:49Z	2026-12-15T05:50:49	200	11875	4804c26a861b6399ef5c3a753f7aa380a771f62ab07863ef4e76e85d802642e7	d/701347/000070134726000077/0000701347-26-000077-index.htm
2026-12-15T10:50:49Z	2026-12-15T05:50:49	200	10423	1c1b6fdaf7d557488db9664c82f13e1d69587fca9bb21a822dec5f2ea734552e	d/899629/000119312526323776/0001193125-26-323776-index.htm
2026-12-15T10:50:49Z	2026-12-15T05:50:49	200	17310	338e11e13897f25910f06f5ce4750a7a480af344366ed042c2bd2fb83ac193d2	d/55242/000162828026056143/0001628280-26-056143-index.htm
2026-12-15T10:50:50Z	2026-12-15T05:50:50	200	737486	e362452e567484ffd7ca873259e80d87c15bd4e580d69150c07b7354fb6a3cf0	d/55242/0001628280-26-052896.txt
2026-12-15T10:50:50Z	2026-12-15T05:50:50	200	202239	bde6796429d09f20c4f0f20b88edb32c1ddafe769feecb45755621a52fa24dcc	d/55242/0001628280-26-051328.txt
2026-12-15T10:50:51Z	2026-12-15T05:50:51	200	271674	7eac28f9d20c6ae379c82a7ab0cc7db69c7b4810f28386e84afebf7b0a636437	d/55242/0001628280-26-050182.txt
2026-12-15T10:50:51Z	2026-12-15T05:50:51	200	2538623	db12b19840f0d1ff0207bb52e267c0dca70b40c449950f42a9998a844893094b	d/55242/000162828026056143/kmt-20260630.htm
2026-12-15T10:50:52Z	2026-12-15T05:50:52	200	12291	c864881f2eb31a2c9a7abc01ccd173eb86af9691b443dedc730a74a8d877e031	d/930420/000093042026000074/0000930420-26-000074-index.htm
2026-12-15T10:50:53Z	2026-12-15T05:50:53	200	549121	41c5cbe60384dfc8db3fcf7dd2c41793800fe2ac5f5d37d61647e8e772310f4a	d/930420/0000930420-26-000070.txt
2026-12-15T10:50:55Z	2026-12-15T05:50:55	200	895027	5f43e07e98c4cbdb70df863b1650362f84b4c1235e731f80601be93ad1c7df8c	d/930420/000093042026000074/kfrc-20260930.htm
2026-12-15T10:50:56Z	2026-12-15T05:50:56	200	12174	9b8356a5b26bf1a865bd760bf4c3f7d359491274bc0771346cea1634788f9c7f	d/1326200/000110465926091231/0001104659-26-091231-index.htm
2026-12-15T10:50:56Z	2026-12-15T05:50:56	200	2092758	488ca7e40e501f827b7a4c79b66e2bc77289119677f7c30000b684cf8606b48c	d/1326200/0001140361-26-031442.txt
2026-12-15T10:50:58Z	2026-12-15T05:50:58	200	3747471	1f88f89dd816b21c6ad960a37f32130524469d598208f1a41102f7fc4e2b23d2	d/1326200/000110465926091231/gnk-20260630x10q.htm
2026-12-15T10:50:58Z	2026-12-15T05:50:58	200	44253	7ab7b6b38575f85c71695d23941c9016d4003f2b2ad820543d51914afa326c6f	d/1482541/000148254126000051/0001482541-26-000051-index.htm
2026-12-15T10:50:59Z	2026-12-15T05:50:59	200	234759	156c6799e4064a6efae40c99daaaeab23d66e936778ec4bd5b4c5fa87e674834	d/1482541/0001482541-26-000053.txt
2026-12-15T10:50:59Z	2026-12-15T05:50:59	200	2802990	f83930bfe4e0fc8dfd6de4fe563f92a20d29ccd931f1f96aa72259a48947d8e5	d/1482541/0001482541-26-000045.txt
2026-12-15T10:51:00Z	2026-12-15T05:51:00	200	11554	37e70ab4fca2799f6156afb7846de8b440ff937793c69e83f29f2f97a4bab1ff	d/354950/000162828026058715/0001628280-26-058715-index.htm
2026-12-15T10:51:00Z	2026-12-15T05:51:00	200	139873	f6f88ec23aebc1369f57f43d27f69d08e7c87266ce8f31c2d230eb42901a0fd8	d/354950/0000354950-26-000148.txt
2026-12-15T10:51:01Z	2026-12-15T05:51:01	200	1866314	2069b11be9e2560f6973f7859a8fef0f5586e192f79848c8f171a6ceb790afb3	d/354950/0000354950-26-000145.txt
2026-12-15T10:51:02Z	2026-12-15T05:51:02	200	1641400	ff1284d7869db91c4248357a166181929097bbc81f66cb0ec5b6a5cb60f2aadf	d/354950/0000354950-26-000141.txt
2026-12-15T10:51:03Z	2026-12-15T05:51:03	200	953102	f26e2c942887c2f3981209fee71e863a1fbc553ff905405dd15c9a62552ef1e7	d/354950/000162828026058715/hd-20260802.htm
2026-12-15T10:51:03Z	2026-12-15T05:51:03	200	12083	d234170c699109abbda75db65855ea18267b5cd4a9245a6632e251e469101713	d/719413/000119312526333090/0001193125-26-333090-index.htm
2026-12-15T10:51:03Z	2026-12-15T05:51:03	200	2717733	7590dc45c8bfb1d85e34311b71db3ee7a709ab505bfc92ba78b4e894584f1b44	d/719413/0001193125-26-333077.txt
2026-12-15T10:51:04Z	2026-12-15T05:51:04	200	5680849	2d8b03118222a70a6cd6b7a2e942f930c6b97408f6fdc42158a09ba660c90051	d/719413/000119312526333090/hl-20260630.htm
2026-12-15T10:51:05Z	2026-12-15T05:51:05	200	13271	4f31b78153f04227c586c063602d9946860a1d2867c5d0126abb7c380dea70fc	d/1840502/000184050226000012/0001840502-26-000012-index.htm
2026-12-15T10:51:06Z	2026-12-15T05:51:06	200	821362	a922405273d911421593621f4d73db74ea878ce639d710f6caea051b13902f04	d/1840502/0001140361-26-031336.txt
2026-12-15T10:51:08Z	2026-12-15T05:51:08	200	1353500	73a5ac1e042384770a856a55aeb70f6a23ed16b9ff9c53880887383cbe26cac0	d/1840502/000184050226000012/tbla-20260630.htm
2026-12-15T10:51:09Z	2026-12-15T05:51:09	200	12536	4ea27ac5a5f1847833c37daa953856ed38d248711317a50a555ab16bfce09ce2	d/31462/000162828026053886/0001628280-26-053886-index.htm
2026-12-15T10:51:09Z	2026-12-15T05:51:09	200	4685748	55a24cabf8a0439326b5901ac04deeb4c946180c30ce9ebc4f8653a1c5e3ff5a	d/31462/0001628280-26-049933.txt
2026-12-15T10:51:12Z	2026-12-15T05:51:12	200	2471304	590856cb0373eca604ef1cc0b279d5872f8375c4256bc52f17687fa06d86f612	d/31462/000162828026053886/ecl-20260630.htm
2026-12-15T10:51:12Z	2026-12-15T05:51:12	200	10358	5c38cb37413f9dc171416ebff310d5e24fe9adb84fbc10eee16f08dff85708a8	d/1600222/000119312526303175/0001193125-26-303175-index.htm
2026-12-15T10:51:13Z	2026-12-15T05:51:13	200	913888	4b5faf83b134d08029408ec97ea53cbcbf6cbea9dadb6d2c06847c7e2009638b	d/1600222/0001193125-26-303157.txt
2026-12-15T10:51:13Z	2026-12-15T05:51:13	200	191337	6d20eb1cb90f858041e51a8955a3e045c7c0c656672f914c33bed800d47868f0	d/1600222/0000950142-26-002031.txt
2026-12-15T10:51:14Z	2026-12-15T05:51:14	200	3108098	d52e179c941ed5bd573e1a8842273fee3f581627797ad44a67f32b58deeaddd0	d/1600222/000119312526303175/pxed-20260531.htm
2026-12-15T10:51:14Z	2026-12-15T05:51:14	200	12867	ed1c22976fc9caacd6bce2905db10c25b6813677cf19ccf952a7a9e9c26ecf4a	d/912766/000091276626000003/0000912766-26-000003-index.htm
2026-12-15T10:51:15Z	2026-12-15T05:51:15	200	6613849	9a25a6ecf305980e7aacc067b83350ad417afec3036edaa9c4f1b569afbd2db4	d/912766/0000912766-26-000004.txt
2026-12-15T10:51:17Z	2026-12-15T05:51:17	200	10443	304ec7dd6d0bae258506ad0525cbf02a67420e794c20fbb124fd9c873587db8d	d/720672/000119312526333953/0001193125-26-333953-index.htm
2026-12-15T10:51:17Z	2026-12-15T05:51:17	200	15211	4fd5e0afd239e444ba6cfa89895dfa779dc53476f5d8638a07f45a25b0911801	d/1705696/000170569626000120/0001705696-26-000120-index.htm
2026-12-15T10:51:18Z	2026-12-15T05:51:18	200	77497	7e0e05a4b459896d00ce121ca4d044f34833c8b66690d59f13860f0807596d04	d/1834488/000183448826000047/0001834488-26-000047-index.htm
2026-12-15T10:51:18Z	2026-12-15T05:51:18	200	735576	57ab9e636f18688ff7026035f9b3493b5e2d878b6a1b732b070474e06b7c2468	d/1834488/0001834488-26-000044.txt
2026-12-15T10:51:22Z	2026-12-15T05:51:22	200	1550272	a70b1212f0af136c553568764a3c73d4afcf51dd691c17343b9c94ab0c054fdb	d/1834488/000183448826000047/nabl-20260630.htm
2026-12-15T10:51:22Z	2026-12-15T05:51:22	200	12330	485e71982cc95365609402a83b2de4162b5e8752885de0558574f12c73c83802	d/1262823/000126282326000032/0001262823-26-000032-index.htm
2026-12-15T10:51:23Z	2026-12-15T05:51:23	200	3495468	7edcfc8cf7da5d907296446196bb7f10176fd29ce0ce3d0f4396e480cb54e39b	d/1262823/0001262823-26-000026.txt
2026-12-15T10:51:24Z	2026-12-15T05:51:24	200	177168	d7c460cf63d87b1b4a3e49452940fc1ae77ad593160bb85d3a07c21c2616fc2d	d/1262823/0001193125-26-324110.txt
2026-12-15T10:51:25Z	2026-12-15T05:51:25	200	1700521	9ac6a6617606e7cc21d13be1f0924346baf6b9c8fd3a96730580f4e9ad530e0e	d/1262823/000126282326000032/wlk-20260630.htm
2026-12-15T10:51:25Z	2026-12-15T05:51:25	200	11850	10541866b8297a7c865a5723d719aa4e2e2829cf6ab2b4d295fa5f9bc9e44a8d	d/1361113/000162828026050630/0001628280-26-050630-index.htm
2026-12-15T10:51:26Z	2026-12-15T05:51:26	200	459655	10000f80f06e5354617569434c5ca2d5d23abc592935194bbee47228985a6e36	d/1361113/0001171843-26-004948.txt
2026-12-15T10:51:26Z	2026-12-15T05:51:26	200	1616082	8a6da34e6efc4c08d1ffece4f099aa50ec63544371925430037052f5a6fea9fb	d/1361113/000162828026050630/vrns-20260630.htm
2026-12-15T10:51:27Z	2026-12-15T05:51:27	200	12209	5ea069c62c523c6dabd0160f80ed24d051420b2180f74cd64860c8b387aa5ccc	d/1563922/000156392226000020/0001563922-26-000020-index.htm
2026-12-15T10:51:28Z	2026-12-15T05:51:28	200	34769698	388100463b3c68a44b1c3a99d0a700ba1c859fef6de91b9a389f57393c1be6c2	d/1563922/0001753926-26-001215.txt
2026-12-15T10:51:30Z	2026-12-15T05:51:30	200	11612	9c050edecf16bc6cc081c224c11c33cc3c8c8e876724f429fe9179eec2b8a1e3	d/1409970/000140997026000201/0001409970-26-000201-index.htm
2026-12-15T10:51:31Z	2026-12-15T05:51:31	200	11904	09c83ed625003c5818f8f90d5e838ce07bc09c8d3fbacbfb0f7ff4fc76a805d3	d/1001385/000143774926033927/0001437749-26-033927-index.htm
2026-12-15T10:51:31Z	2026-12-15T05:51:31	200	447097	d0a50637b8c83af3e37e13f18f9aa64519aa1501d9bc985d9f70a219031ed1e3	d/1001385/0001437749-26-033798.txt
2026-12-15T10:51:41Z	2026-12-15T05:51:41	200	1365489	3abc33268e9d4a17521ca8a43a7bf9b4c9245b5dcfb7033368c3771c14dddba1	d/1001385/000143774926033927/nwpx20260930_10q.htm
2026-12-15T10:51:42Z	2026-12-15T05:51:42	200	13445	82cabed51433771992dbb38f6f5f8c46197d16b70be38a3a05ef4acd2fa237d2	d/1986395/000119312526348256/0001193125-26-348256-index.htm
2026-12-15T10:51:42Z	2026-12-15T05:51:42	200	11912	de55688e90576a72306cfbb3d7e0411583e86712b0e8f540b2b58b2f8b01e15d	d/810136/000114036126036138/0001140361-26-036138-index.htm
2026-12-15T10:51:43Z	2026-12-15T05:51:43	200	11874299	89661ef71a7cd5bca753da42f07a87f0961d85a044acf3eab77d263e8fb48159	d/810136/0000810136-26-000006.txt
2026-12-15T10:51:46Z	2026-12-15T05:51:46	200	1367184	fa8d5593cd63adcfbacd1da9c886bda9536a7f05985458744eb1f5d2e277c098	d/810136/000114036126036138/plab-20260802.htm
2026-12-15T10:51:46Z	2026-12-15T05:51:46	200	11388	a6b7051b55e42dc4c4a653734ee7d19af8abebc4e36f6b810667016394e005b1	d/1811063/000119312526336646/0001193125-26-336646-index.htm
2026-12-15T10:51:47Z	2026-12-15T05:51:47	200	295833	d7a7614f339d68df847711be974cbcd003084afc940e1a93dcfc83e2742c6a8f	d/1811063/0001193125-26-336751.txt
2026-12-15T10:51:48Z	2026-12-15T05:51:48	200	11835	3d066781b97d01b5f345f6df5b353e491532934c1fe1f8f3bc1ee73c407dd87a	d/1538379/000162828026052575/0001628280-26-052575-index.htm
2026-12-15T10:51:48Z	2026-12-15T05:51:48	200	509021	f1487e448438a9f401e215aed3b575cc864face45d5fc967f86ae04d7e0d86ff	d/1538379/0001628280-26-051867.txt
2026-12-15T10:51:49Z	2026-12-15T05:51:49	200	1607628	744306a62081a57c62ac43cbce299e05e4ded1560f7ac2fa9f149c438f2a5bda	d/1538379/000162828026052575/ibta-20260630.htm
2026-12-15T10:51:50Z	2026-12-15T05:51:50	200	11975	4bfb826715c58d8564466500951ed926d64f20498bf0ca2ddf80c45e99f63e93	d/1845437/000184543726000033/0001845437-26-000033-index.htm
2026-12-15T10:51:50Z	2026-12-15T05:51:50	200	204022	b28fedab5077b04867a17c37a2116455c131aacc5216706001ee4fd148649307	d/1845437/0001845437-26-000031.txt
2026-12-15T10:51:51Z	2026-12-15T05:51:51	200	1171887	b9eb74da1d68810f077c5943817cc7486e745e4ebed2abeea9b0bc6aeb808bb6	d/1845437/000184543726000033/npwr-20260630.htm
2026-12-15T10:51:52Z	2026-12-15T05:51:52	200	11449	4ecb3b7179b2624edc7639c2aa3f84f92da1c458ae1c0f09553093f593318ab8	d/1065280/000106528026000291/0001065280-26-000291-index.htm
2026-12-15T10:51:52Z	2026-12-15T05:51:52	200	893899	7b3d1bffa0f4fca925a35d5be876863523a656e1a0b41492e16aae358bbd1646	d/1065280/0001065280-26-000290.txt
2026-12-15T10:51:53Z	2026-12-15T05:51:53	200	1820100	1bccbbb0d3c6e62d29576b58a19b0cae94a8bdd252cee221725bf64be90bfc82	d/1065280/000106528026000291/nflx-20260930.htm
2026-12-15T10:51:53Z	2026-12-15T05:51:53	200	11390	3cd8f3ea789099265828684639daca8299a388d0a5670d073b413cde5f0b641b	d/1825024/000119312526330713/0001193125-26-330713-index.htm
2026-12-15T10:51:53Z	2026-12-15T05:51:53	200	13705	3477511c014f3c056756f0316899d3f212bfb7f3f5dca952d1d648c4be5b23cb	d/1464790/000146479026000046/0001464790-26-000046-index.htm
2026-12-15T10:51:54Z	2026-12-15T05:51:54	200	12627	6af07a2aa58231acfa763790d52bc086b68de78d6fcd0d35d65f4ecce358d1da	d/1810019/000181001926000093/0001810019-26-000093-index.htm
2026-12-15T10:51:54Z	2026-12-15T05:51:54	200	620383	1fa9439173e8b70e13280881cc2f1fd50c087031275aaebed1eaa2e981adcb52	d/1810019/0001810019-26-000092.txt
2026-12-15T10:51:55Z	2026-12-15T05:51:55	200	1554401	c721bb47e0cb0fb60c47af6e9cbced793e48115c9295ad5fb3d0da63894fca7b	d/1810019/000181001926000093/rxt-20260630.htm
2026-12-15T10:51:55Z	2026-12-15T05:51:55	200	10069	95a528ce0c068ac03654cf0f073b65122b3b86a7bf125a153fa059abaa1a4669	d/1836833/000119312526382016/0001193125-26-382016-index.htm
2026-12-15T10:51:56Z	2026-12-15T05:51:56	200	1344820	b99b7e493670f944a7f6d879aa6f7eef703d89c0976301ed5376d2ddade05bad	d/1836833/0001193125-26-381874.txt
2026-12-15T10:51:56Z	2026-12-15T05:51:56	200	4069769	9f36540ce63ea903da024da85def08bca0487b9c8cf2cfb1a89e0f01da9a8c1b	d/1836833/000119312526382016/pl-20260731.htm
2026-12-15T10:51:57Z	2026-12-15T05:51:57	200	11724	71d21d7bd5d6fbe7899417aaf523788d85555d6fed05736cb754ff26362cb27d	d/1158324/000110465926091790/0001104659-26-091790-index.htm
2026-12-15T10:51:58Z	2026-12-15T05:51:58	200	957786	7dd5e6b55d7d4f40504281f0325b546dea4118744583a0e8b943e428988831f5	d/1158324/0001104659-26-091634.txt
2026-12-15T10:52:00Z	2026-12-15T05:52:00	200	2112250	00f8ead3d73d574b0afd4b227e286e3b3fa2099a9006d51e4aba3a302bea4421	d/1158324/000110465926091790/ccoi-20260630x10q.htm
2026-12-15T10:52:01Z	2026-12-15T05:52:01	200	12545	d6a88243bd72ac9166a5c39e11089a82eabe3b9ae560f62cd71f7140e8e2b7bd	d/1141197/000165495426007591/0001654954-26-007591-index.htm
2026-12-15T10:52:01Z	2026-12-15T05:52:01	200	609028	489c526ea5ff22e49ae8d799238edbe4d033a010e1d2440622065cca347038a6	d/1141197/0001654954-26-007586.txt
2026-12-15T10:52:02Z	2026-12-15T05:52:02	200	295334	7603079c0d87bfbe78a06612456c2d1835ddadd2879cd9c95d3e4a1efd759f76	d/1141197/0001654954-26-006883.txt
2026-12-15T10:52:02Z	2026-12-15T05:52:02	200	1336775	e2a11e8e2b8196ecf30d3f168f8ba50737ee56d7b433c246a214fd6a0f69df5a	d/1141197/000165495426007591/ped_10q.htm
2026-12-15T10:52:03Z	2026-12-15T05:52:03	200	9588	6522a52f162de0adda1f3aa3c597c93e79b3400757308cb69a90ae1d6254838f	d/926282/000119312526331632/0001193125-26-331632-index.htm
2026-12-15T10:52:03Z	2026-12-15T05:52:03	200	15006120	813fcc5105a36dad9535ce7c91c2f650e6261c78a8a7022f621abf60e81e26b4	d/926282/0001193125-26-331458.txt
2026-12-15T10:52:05Z	2026-12-15T05:52:05	200	10151658	cbef4dc517421e3645cc58850f4cd936705979203f4442db2716a5d6cbf3b0bc	d/926282/0001193125-26-314198.txt
2026-12-15T10:52:06Z	2026-12-15T05:52:06	200	357940	d2475f7094a19a49bf1b937ce5cb242989c29cc1732dfd304af0bec267c075af	d/926282/0001193125-26-311290.txt
2026-12-15T10:52:06Z	2026-12-15T05:52:06	200	3581692	2d24373ce01898681bf6fd84539478998424381e2fd384b28146367ccf1f566c	d/926282/000119312526331632/adtn-20260630.htm
2026-12-15T10:52:07Z	2026-12-15T05:52:07	200	11883	0a25f2992edd6f610236ba00f3c1d87fe758759fce0441739fc13fffaefe03f9	d/1104657/000110465726000044/0001104657-26-000044-index.htm
2026-12-15T10:52:07Z	2026-12-15T05:52:07	200	925423	0ccac46cd02820523922c145e4cc27fba08ba2608726c478938d951f758e854d	d/1104657/0001104657-26-000042.txt
2026-12-15T10:52:08Z	2026-12-15T05:52:08	200	1946784	954fd4710286bcd328987cf5848fe264781cec33b83fb77eab90c5de4f48ac7f	d/1104657/000110465726000044/mtrn-20260703.htm
2026-12-15T10:52:08Z	2026-12-15T05:52:08	200	11836	0bea32ac74e3088d8033dae7e0291b26cec71d1b9748517743d57dd41aa98e9c	d/40570/000147793226004917/0001477932-26-004917-index.htm
2026-12-15T10:52:09Z	2026-12-15T05:52:09	200	3045763	c7264d3bf615513d1236ba0417ca0742a6fedfc84457b291d375d19993506e54	d/40570/0001477932-26-004918.txt
2026-12-15T10:52:10Z	2026-12-15T05:52:10	200	10669	fab85a75fe4a71955fc08af856649ddcffe4bf9f49f8a7565c0f6fc02fb2aa72	d/1109354/000119312526335226/0001193125-26-335226-index.htm
2026-12-15T10:52:10Z	2026-12-15T05:52:10	200	1502746	5935349a1ff1aabbb983876ec4a3a415bb9242aa2fc8ac3970465bf4eaeb9bdf	d/1109354/0001193125-26-331511.txt
2026-12-15T10:52:12Z	2026-12-15T05:52:12	200	189414	2eca2ea73dc20e78a34ad0ba4265fb96d6ea72bbe5673f5fbb0965f532d12f99	d/1109354/0001193125-26-326150.txt
2026-12-15T10:52:13Z	2026-12-15T05:52:13	200	5313106	1a0e5a3d8033c15de63c3efea41213f1947b25a9e341c02702ec08c23392e822	d/1109354/000119312526335226/brkr-20260630.htm
2026-12-15T10:52:13Z	2026-12-15T05:52:13	200	12227	6f649d20433fe73791de5b11d3da4b0946e49889f1ec2d9a2476832ab4bf027b	d/868780/000086878026000039/0000868780-26-000039-index.htm
2026-12-15T10:52:13Z	2026-12-15T05:52:13	200	540716	413eb9510fb4c6052b8ccb0c5f92532071fcde436a29e913ced28639795418b0	d/868780/0000868780-26-000037.txt
2026-12-15T10:52:15Z	2026-12-15T05:52:15	200	889383	62c22fa22cde203b7b7ab025ca63f0dca1e7b1764268c5e295fc456c0a7a5d16	d/868780/000086878026000039/dorm-20260627.htm
2026-12-15T10:52:15Z	2026-12-15T05:52:15	200	10471	1244a35b89304f18a8a20b11ccfba739767f4cd24953b7ad3acd87bc33114c3c	d/1422142/000119312526337933/0001193125-26-337933-index.htm
2026-12-15T10:52:16Z	2026-12-15T05:52:16	200	629078	a6f142a73c8fbf55fe52c2de17cf179d5fb8aacc62126c5fb300541a34e584d9	d/1422142/0001193125-26-337069.txt
2026-12-15T10:52:16Z	2026-12-15T05:52:16	200	3170136	2ea5538a06c9ab9d8cef9e5afdc7e8fcf6e55118eb025859e1522b603d86c9e6	d/1422142/000119312526337933/whwk-20260630.htm
2026-12-15T10:52:17Z	2026-12-15T05:52:17	200	11664	7e0ee0c4639fe2acacc0d2e8aa32db81fdc217c4d1280e5529239edd24f743ec	d/1966983/000119312526347826/0001193125-26-347826-index.htm
2026-12-15T10:52:18Z	2026-12-15T05:52:18	200	424768	a1cc712359c60290e8dfa2499536d7691d250ccfb168710de10e397437a12f82	d/1966983/0001193125-26-349161.txt
2026-12-15T10:52:18Z	2026-12-15T05:52:18	200	1197732	a8bb726f96f29e5f9dba4733c23128f8eff3faa829616bacca5c87f4dd8798db	d/1966983/0001193125-26-347834.txt
2026-12-15T10:52:19Z	2026-12-15T05:52:19	200	737230	febe25732bcc1794949c41afc0c0a3490a663d0aee845f229eee7546899e570e	d/1966983/0001193125-26-336637.txt
2026-12-15T10:52:19Z	2026-12-15T05:52:19	200	17311	841adce529041a68f9b26310d2b7afc071b01b5cae256ecac651e0ecb9d4f79f	d/906345/000162828026051327/0001628280-26-051327-index.htm
2026-12-15T10:52:20Z	2026-12-15T05:52:20	200	11481	ca9b5615b0fa207ec05d6d06aef038fd2177b4c6c3d977bf4c12611e223d532f	d/814676/000143774926027028/0001437749-26-027028-index.htm
2026-12-15T10:52:20Z	2026-12-15T05:52:20	200	371540	4b7340db223bc1928e0ec09fc19b33278fb3695eaabb69e12826f74362ae4280	d/814676/0001437749-26-025985.txt
2026-12-15T10:52:21Z	2026-12-15T05:52:21	200	769466	ecf085cc65c115958568baf6f7e3d7e16f9bf0d465c421bd8da9081becc5d1be	d/814676/000143774926027028/cpsh20260628_10q.htm
2026-12-15T10:52:21Z	2026-12-15T05:52:21	200	13047	4171a3081e2f02180f209a3ca260cea2b96ab7d66151eb57e116aed710d74add	d/1809104/000162828026052636/0001628280-26-052636-index.htm
2026-12-15T10:52:21Z	2026-12-15T05:52:21	200	596791	dce438cd472d05980f80c8c78661a6855a01d0a4abd2b9e8e0fe2ac1628c0215	d/1809104/0001628280-26-052572.txt
2026-12-15T10:52:22Z	2026-12-15T05:52:22	200	1841232	798ab1df617a89bcc1d394f9022de51cc82f184261fb3ae134319092ef0354ce	d/1809104/000162828026052636/alit-20260630.htm
2026-12-15T10:52:22Z	2026-12-15T05:52:22	200	11885	e8ff9112a2cfd380769bf7106f7791dc41d1683a851b6e9f5b6860281b85a4a8	d/1289419/000128941926000054/0001289419-26-000054-index.htm
2026-12-15T10:52:23Z	2026-12-15T05:52:23	200	11535	df2e2e93f27a168529328232d6566fbd42f3624d49dcc5dc4f079d853c02c082	d/1727255/000168316826006448/0001683168-26-006448-index.htm
2026-12-15T10:52:23Z	2026-12-15T05:52:23	200	183890	09e0ca99fc6cfa7f72e5641cbd53f2597ce6c2cef4ffd86001409953f2cba882	d/1727255/0001683168-26-006334.txt
2026-12-15T10:52:24Z	2026-12-15T05:52:24	200	188036	84c72eca21a973d9ff34dfdec576dc78a7c2a57ebf7f3221d2b2e43a53ee90d6	d/1727255/0001683168-26-005812.txt
2026-12-15T10:52:25Z	2026-12-15T05:52:25	200	11144	4de420370324701701c6dec4b96748a7a0b01bce30dee77ca520664f9dbdca48	d/20286/000002028626000060/0000020286-26-000060-index.htm
2026-12-15T10:52:25Z	2026-12-15T05:52:25	200	12529	7f3b54d64ec190d8a440e377e2656687f9461f05f2d43a6b347cc6c33b8ae1af	d/910521/000162828026068116/0001628280-26-068116-index.htm
2026-12-15T10:52:26Z	2026-12-15T05:52:26	200	289246	953abbbdaef3a60d98c6bba1a6a1b4625d7289565c59da8e3118e019c1681f7f	d/910521/0000910521-26-000028.txt
2026-12-15T10:52:26Z	2026-12-15T05:52:26	200	2889845	7787cc77bd486143c99d5772839688e5767e87887e99305c9b1925ea586dd3b1	d/910521/000162828026068116/deck-20260930.htm
2026-12-15T10:52:27Z	2026-12-15T05:52:27	200	12080	47e51871a0662c4462053ab8d9457e356a38d826f9f44866efeb8fd4ce5bde6e	d/1594805/000159480526000047/0001594805-26-000047-index.htm
2026-12-15T10:52:28Z	2026-12-15T05:52:28	200	691277	3a7c89d761225eeb3e2c3a08696906007660db6202b6a816680f41122650c7e5	d/1594805/0001594805-26-000046.txt
2026-12-15T10:52:29Z	2026-12-15T05:52:29	200	1743387	8e9f59339edce89fc1ead501148068b7b5a4eaf7ae8e79226694b02bffb11e96	d/1594805/000159480526000047/shop-20260630.htm
2026-12-15T10:52:29Z	2026-12-15T05:52:29	200	11437	9d44da6287b5bf175ff0d993f845c0c8ff364f889f6d931ed666dd7c9dd46281	d/33213/000003321326000043/0000033213-26-000043-index.htm
2026-12-15T10:52:30Z	2026-12-15T05:52:30	200	946662	857b4567c4823891fcfc56d9a47984e4e8c1b20ac529ff3c6a834de88431594d	d/33213/0000033213-26-000041.txt
2026-12-15T10:52:31Z	2026-12-15T05:52:31	200	141109	b6595f94dd8c8569d2e115cb49203aeaabe3532e6c1c0a66011b1d0b8ef15433	d/33213/0000033213-26-000035.txt
2026-12-15T10:52:31Z	2026-12-15T05:52:31	200	2053827	81fd635b19317127e759dd9301e2acf1854a404c88a03535d6eab477680844ba	d/33213/000003321326000043/eqt-20260630.htm
2026-12-15T10:52:32Z	2026-12-15T05:52:32	200	11916	a4923f9dd5420f37008b808a3166ef9814f46cc92f772728a00a6355455fb6fa	d/1801661/000180166126000097/0001801661-26-000097-index.htm
2026-12-15T10:52:32Z	2026-12-15T05:52:32	200	142151	af4e09d9052e02b3efbbdabe408ded5fd8ca8dafb17d94706bd898903761c4a4	d/1801661/0001801661-26-000095.txt
2026-12-15T10:52:33Z	2026-12-15T05:52:33	200	406638	801c8a2003f911b8fc1d1c8223f2ff71a3b9303792ec51ca22f1a64a37ad57e3	d/1801661/0001801661-26-000090.txt
2026-12-15T10:52:33Z	2026-12-15T05:52:33	200	142493	54598465f3c6b79f56b10f559996589e31345db9cba861e9041258f0cb2c7234	d/1801661/0001801661-26-000084.txt
2026-12-15T10:52:34Z	2026-12-15T05:52:34	200	996351	c1579795f962a80505874f90992005427a93f67a399a812e224042dd533b85d9	d/1801661/0001801661-26-000080.txt
2026-12-15T10:52:35Z	2026-12-15T05:52:35	200	1327052	711b2d986a29ca7d8901f01ba568805526e5781fd7b6b28a579e7c4e85f8d454	d/1801661/000180166126000097/sklz-20260630.htm
2026-12-15T10:52:35Z	2026-12-15T05:52:35	200	12880	d149808dda29e11a453621c9e245ff4ac1c7d107207f6e10501c9e82f1e1b7a7	d/1793659/000179365926000053/0001793659-26-000053-index.htm
2026-12-15T10:52:36Z	2026-12-15T05:52:36	200	555712	9024293bcd4c9b8a0d2f79a7c0b60b53c5ba5f20199de48d977895a472aeeda4	d/1793659/0001793659-26-000050.txt
2026-12-15T10:52:37Z	2026-12-15T05:52:37	200	1441668	be1c275284b501c032b5cecf8a604810cb907481907aa4d957c392f1a10b9c2b	d/1793659/000179365926000053/rsi-20260930.htm
2026-12-15T10:52:37Z	2026-12-15T05:52:37	200	12050	f53df29c56091f22db02ca4ad20cacfcda335a12fdb26933ca485a77b3aee245	d/2007596/000200759626000012/0002007596-26-000012-index.htm
2026-12-15T10:52:38Z	2026-12-15T05:52:38	200	12299	be07dbc7425895cfdd55ff37cf01608c1bbe465d990e9e97528f582d8c14a160	d/1805284/000162828026054577/0001628280-26-054577-index.htm
2026-12-15T10:52:38Z	2026-12-15T05:52:38	200	10778	5ec906a3531c9bf1778db1e105fc1a6e65de336f4fb123819324eb9b3b4c94de	d/1810560/000119312526337967/0001193125-26-337967-index.htm
2026-12-15T10:52:38Z	2026-12-15T05:52:38	200	505387	d6be647b4eeb4a8151c6e7efe538ccb5724cc9dd64638589e371bf0348a84acf	d/1810560/0001193125-26-338097.txt
2026-12-15T10:52:39Z	2026-12-15T05:52:39	200	13149	ac71fd4da69fcaee8684b07d750d93627e3d8b115bafdbfadd6467b831822364	d/2096300/000209630026000022/0002096300-26-000022-index.htm
2026-12-15T10:52:40Z	2026-12-15T05:52:40	200	872067	c0e4853be3f16900791ecee870b35e609d00122e280f40a775557cfe97fabaac	d/2096300/0002096300-26-000023.txt
2026-12-15T10:52:40Z	2026-12-15T05:52:40	200	994084	a9374ab6ffc6b52edae80aedc4d310ad7a89ec8ba442d51e67f506f55cd04b98	d/2096300/0001193125-26-346904.txt
2026-12-15T10:52:41Z	2026-12-15T05:52:41	200	13385	4807a3aa7ddfa02fba52638300e50a107803da876b23c8b8e5c7dfd97d08907a	d/1786248/000119312526347504/0001193125-26-347504-index.htm
2026-12-15T10:52:41Z	2026-12-15T05:52:41	200	11731	888389ac567d81c63938e98fac1834e5f8923ea70fb7e1ef28c33a11c5d3f5c5	d/1513761/000110465926089657/0001104659-26-089657-index.htm
2026-12-15T10:52:42Z	2026-12-15T05:52:42	200	563832	0508217a40902f0dabb266ed6f6e1798ad9ffd5d4717318a293b528f32f4c3fd	d/1513761/0001171843-26-005050.txt
2026-12-15T10:52:42Z	2026-12-15T05:52:42	200	2370358	5c8964e26c9fbf4169ed28cd7e6c6ae985b2c6fb142a69370b889c8b546de651	d/1513761/000110465926089657/nclh-20260630x10q.htm
2026-12-15T10:52:43Z	2026-12-15T05:52:43	200	9863	3a7a670824701682f1d44294b21c658ee424ffbb2d0fb54c8f6f9c41ae559cce	d/1715933/000119312526346651/0001193125-26-346651-index.htm
2026-12-15T10:52:43Z	2026-12-15T05:52:43	200	11529	2fddc2edeb847bc69e8cc0dc28d7f71dcf974eb08e896399f526d317e301a365	d/1869198/000186919826000042/0001869198-26-000042-index.htm
2026-12-15T10:52:43Z	2026-12-15T05:52:43	200	641838	6b1f34e15e29d7ca5e8d4a15797710ced05b562069e4435bb7de6a0ff5080751	d/1869198/0001869198-26-000041.txt
2026-12-15T10:52:46Z	2026-12-15T05:52:46	200	1500260	0c56a4afd421cec9005edd44c75caec3190777ca25d5ba84f408576a4de6653e	d/1869198/000186919826000042/lth-20260630.htm
2026-12-15T10:52:47Z	2026-12-15T05:52:47	200	24103	f07f41cbfe066c2aa6fd789fb1f2515fa39a5f002c283fd8a1be51ff026f0dec	d/55135/000005513526000161/0000055135-26-000161-index.htm
2026-12-15T10:52:47Z	2026-12-15T05:52:47	200	2966279	a1d0c0f1f31c9f632e49edd467165de6e9a7aae36e5915bc03453391589eafff	d/55135/0000055135-26-000160.txt
2026-12-15T10:52:48Z	2026-12-15T05:52:48	200	1216213	a9c6e8e21bf557bd6b0be4040f73bd579a5d2bad63ed732e043c373ecf94dcbb	d/55135/000005513526000161/kelya-20260628.htm
2026-12-15T10:52:49Z	2026-12-15T05:52:49	200	12555	7f9416ccfdade94e8e72c34ef13480dd4a35df5ed3e09b59fe36421acadd753c	d/1842279/000162828026054995/0001628280-26-054995-index.htm
2026-12-15T10:52:49Z	2026-12-15T05:52:49	200	609057	0de735405f321e03e0ca9e683da3e1696d8be54fd2b6ff9e29cc45d65cc3b161	d/1842279/0001628280-26-054993.txt
2026-12-15T10:52:50Z	2026-12-15T05:52:50	200	221554	a041b6a3beda21500ebecf25c473e81534bd029a6e926a736f1b8629ee17b6bd	d/1842279/0001628280-26-049952.txt
2026-12-15T10:52:50Z	2026-12-15T05:52:50	200	2121076	7a0abecf8d756509f0be9d81174b1f1796dfcda821c9524073fc2d27ee53adfb	d/1842279/000162828026054995/wdq-20260630.htm
2026-12-15T10:52:51Z	2026-12-15T05:52:51	200	11921	e4dbb0da43fccdfc1dc561844c35b8c443b31181ad452a5faff6e68b68a345db	d/1766502/000162828026061018/0001628280-26-061018-index.htm
2026-12-15T10:52:51Z	2026-12-15T05:52:51	200	490021	f5bcff5d001f7f7e1c1aef8ddfeeb167870849bc2cf7f358ea83623cf6b007c3	d/1766502/0001628280-26-061011.txt
2026-12-15T10:52:52Z	2026-12-15T05:52:52	200	1232191	ecd62a2c635bdde115b753dd444d4953c2f01c216a74c6a8b42edcfef2a8babd	d/1766502/000162828026061018/chwy-20260802.htm
2026-12-15T10:52:53Z	2026-12-15T05:52:53	200	9947	989d4800a3d5ef55122baccbf810cd5265394ad51e6415460dbe534a5932f7ca	d/862831/000119312526330542/0001193125-26-330542-index.htm
2026-12-15T10:52:53Z	2026-12-15T05:52:53	200	11609	1c319a49cfa41df57aeaf50923b7ab87853d05877fb67bf91db476197c924603	d/833079/000083307926000128/0000833079-26-000128-index.htm
2026-12-15T10:52:53Z	2026-12-15T05:52:53	200	1981755	29bea5c2b16d11b803247f66b58ae1f3653bd813fd44dd50142bec84443eea5b	d/833079/0000833079-26-000125.txt
2026-12-15T10:52:54Z	2026-12-15T05:52:54	200	1751268	7b935af01cd4ebf400c226d5f35377a966bb72695a1181f2131fd155e527dcde	d/833079/000083307926000128/mth-20260630.htm
2026-12-15T10:52:55Z	2026-12-15T05:52:55	200	11795	380d22d5c8fd32cf3fa3c6e1e56e035c518d678bf703a16ae6e92aa835495332	d/1179929/000117992926000045/0001179929-26-000045-index.htm
2026-12-15T10:52:55Z	2026-12-15T05:52:55	200	10324	3ed81141b9a2817406a9298d20e3a52ab39d8529179f9d6327fed6bae2ffe115	d/1687932/000119312526386569/0001193125-26-386569-index.htm
2026-12-15T10:52:56Z	2026-12-15T05:52:56	200	1140808	6fcfa960bd01d61455529938cb05864d48d5e617ea5a86878fadb8c7da29de38	d/1687932/0001193125-26-385874.txt
2026-12-15T10:52:56Z	2026-12-15T05:52:56	200	230934	70a11e6ffe9a450c0f96e03d55fbaf8c06a7dd90bf834252fba0f527701c8531	d/1687932/0001193125-26-380360.txt
2026-12-15T10:52:59Z	2026-12-15T05:52:59	200	2241673	9864bd92d9e47111d27b7bf7db9eaf56ca6ca341c712c0aaefd19d5eca669ad2	d/1687932/000119312526386569/jill-20260801.htm
2026-12-15T10:52:59Z	2026-12-15T05:52:59	200	11819	b3024ebd28fcb7f43017807c241fa6e1e0897d06eee5fadbd59dca515fdfb9aa	d/917251/000091725126000076/0000917251-26-000076-index.htm
2026-12-15T10:53:00Z	2026-12-15T05:53:00	200	15417	a015440616a07ed8a6faa2674c4b72f7a6830ea5861c47b5c8af2f64abaaa4b6	d/1999001/000199900126000096/0001999001-26-000096-index.htm
2026-12-15T10:53:00Z	2026-12-15T05:53:00	200	562860	4ea204bd8898ba22a3b2c1ceeda7fbba5e05fef4ba5ad2a5548678380948d59a	d/1999001/0001999001-26-000094.txt
2026-12-15T10:53:01Z	2026-12-15T05:53:01	200	1555797	87e7fa0343fef1f7ccd429c631362f13460dedcaac5fa4cd3c08d7e2d2fb3ad1	d/1999001/000199900126000096/fun-20260628.htm
2026-12-15T10:53:01Z	2026-12-15T05:53:01	200	11736	2d7e61bcdb5cd881e80615fc7cfefd82e50d786daa3540333169f50df0a81c0a	d/1130166/000149315226038393/0001493152-26-038393-index.htm
2026-12-15T10:53:01Z	2026-12-15T05:53:01	200	325366	3461cd1452fe798d42c4bd071fd4b1add583005a02f303d40f34aaad23b300fb	d/1130166/0001493152-26-037902.txt
2026-12-15T10:53:02Z	2026-12-15T05:53:02	200	828755	bcfe345a4d6e17b67c701deacd3a2cde72309e796e6163bfa8fab1685eaebac0	d/1130166/000149315226038393/form10-q.htm
2026-12-15T10:53:02Z	2026-12-15T05:53:02	200	11675	3debf7e90471c1fb818bd54660fe3d8765483818b782be0b21a59edee3280ea9	d/23795/000110465926119165/0001104659-26-119165-index.htm
2026-12-15T10:53:03Z	2026-12-15T05:53:03	200	11589	be9bc60543e837a6a17847039878fea33374d69e254c4b61a5625ae2a99056af	d/920760/000162828026064557/0001628280-26-064557-index.htm
2026-12-15T10:53:03Z	2026-12-15T05:53:03	200	603660	370526eb24100ef4f81d6c326f055e7b9dca88681edeb3de55064ce0c0c85c62	d/920760/0001628280-26-062287.txt
2026-12-15T10:53:04Z	2026-12-15T05:53:04	200	2711088	af239f6faf45836631fccd6e82e311a2e1b4d60c23caa5b81825248ccb3cc827	d/920760/000162828026064557/len-20260831.htm
2026-12-15T10:53:04Z	2026-12-15T05:53:04	200	10347	890ed7b697c174f7e7c8fba1d9575001f9beb1ac2b69a03a75cbcfa4886c492f	d/1866692/000119312526335706/0001193125-26-335706-index.htm
2026-12-15T10:53:05Z	2026-12-15T05:53:05	200	1245319	8ac2ea0dc4bbf871e9f363cce882808e51e30f3f2a080350ec0e475d652d52a4	d/1866692/0001193125-26-335305.txt
2026-12-15T10:53:05Z	2026-12-15T05:53:05	200	3597705	98b96b4a5772b3e9eff332fa6b3486789bb4f03498caed3d062b4fb354d488b2	d/1866692/000119312526335706/ampl-20260630.htm
2026-12-15T10:53:06Z	2026-12-15T05:53:06	200	11509	9879ba184a48722ec95c2a997ebac280a17f1ade77a0853814375a95cb964bea	d/24741/000002474126000255/0000024741-26-000255-index.htm
2026-12-15T10:53:06Z	2026-12-15T05:53:06	200	910886	f23676bb0c516253adeb9389a8d87075ce21e7ead2b892a051f235f049c45749	d/24741/0000024741-26-000253.txt
2026-12-15T10:53:06Z	2026-12-15T05:53:06	200	1754471	9170c827490738b0e62a897b31e58fe4563070c188f17fa3adac8b5e2399effd	d/24741/000002474126000255/glw-20260630.htm
2026-12-15T10:53:07Z	2026-12-15T05:53:07	200	12382	8c78ab373b4c951b829fbc71b257a530b907896e2b0a035d2e7b3c9c0bd37521	d/1736730/000162828026056760/0001628280-26-056760-index.htm
2026-12-15T10:53:07Z	2026-12-15T05:53:07	200	262620	d227932dbe1b2b6023a15dd4273178b8fd070c9a8330696ab5ea492bfc7f1c45	d/1736730/0001628280-26-056758.txt
2026-12-15T10:53:08Z	2026-12-15T05:53:08	200	531467	3df666e0e82087e37cfaaa73b667655c38bf53dbfb56c249d8431969800ef64c	d/1736730/0001628280-26-052150.txt
2026-12-15T10:53:08Z	2026-12-15T05:53:08	200	209585	f0b6c657b2a9f69a7d9f748e8181f35d382c6ce42ec43b556d174259547b2e38	d/1736730/0001628280-26-049661.txt
2026-12-15T10:53:09Z	2026-12-15T05:53:09	200	924524	c08b9b1a5e1f7bfc1fccc82fa59e9681ef69f73ed04c34fb04d3a64925a0cafd	d/1736730/000162828026056760/camp-20260630.htm
2026-12-15T10:53:09Z	2026-12-15T05:53:09	200	11620	d6239eeec5a5d9efa9b82453067ffede04a051e8ce52286602016c6652b6847b	d/1436425/000162828026051688/0001628280-26-051688-index.htm
2026-12-15T10:53:10Z	2026-12-15T05:53:10	200	11837	19d28e6db9609e2c7c7662df0bfe87147df8bc74a8385dc9590626b8943336e8	d/759944/000075994426000213/0000759944-26-000213-index.htm
2026-12-15T10:53:10Z	2026-12-15T05:53:10	200	13285	94374dad00bac22dbc7234ca1fdf5b7f9f9e3545fef729c7e390fbd562f5f4b6	d/917520/000091752026000058/0000917520-26-000058-index.htm
2026-12-15T10:53:10Z	2026-12-15T05:53:10	200	427457	117013b7a3a15632c282e7894c9f1dc39f44b3ed707578d02b84bb430d37eb46	d/917520/0000917520-26-000055.txt
2026-12-15T10:53:13Z	2026-12-15T05:53:13	200	1872027	a430c12a8161800b35339931ce27b9e2e0678b4d4d11a4686ef1a13f155c7263	d/917520/000091752026000058/iart-20260630.htm
2026-12-15T10:53:13Z	2026-12-15T05:53:13	200	10025	2dd16305cf415506023646587e2c4371144cdf2e4af3ae929c8b1d7c7626d0e2	d/1674416/000119312526330672/0001193125-26-330672-index.htm
2026-12-15T10:53:14Z	2026-12-15T05:53:14	200	417344	2c11bac06ce0bd2ea8c01788f4375d1a8cbe09a1288d6f5ec4837fda0c02c806	d/1674416/0001193125-26-330644.txt
2026-12-15T10:53:14Z	2026-12-15T05:53:14	200	2613370	5fc5f2b03514cbc8f6ed17130bd421f833e3e8d4ce8cd370812c915f6f8d2b17	d/1674416/000119312526330672/crsp-20260630.htm
2026-12-15T10:53:14Z	2026-12-15T05:53:14	200	16615	c7ae37848112073bfac06768e4643a2ad8b5692630c8a541523ddc8999d9ea31	d/91576/000162828026052671/0001628280-26-052671-index.htm
2026-12-15T10:53:15Z	2026-12-15T05:53:15	200	11832	547cf3d138e304165cde8ffc3f63dbdf55d1f85fea7a80fd25eb427ee570c491	d/1111928/000111192826000153/0001111928-26-000153-index.htm
2026-12-15T10:53:15Z	2026-12-15T05:53:15	200	575698	72390b700911e64f1ab06322ed1004de634a8e84ebf1e27ae1c8a5dfec36fdaf	d/1111928/0001111928-26-000150.txt
2026-12-15T10:53:16Z	2026-12-15T05:53:16	200	5002436	4a8e100f1c8e948dad950e509fb9c054ec8434b0a52481d56d7688ba498bb0e0	d/1111928/0001111928-26-000142.txt
2026-12-15T10:53:16Z	2026-12-15T05:53:16	200	1354894	703027a6fa08080483d7b32f37e471f0002b027cfe5e4ef693fb1fb38bb9bfd8	d/1111928/000111192826000153/ipgp-20260630.htm
2026-12-15T10:53:17Z	2026-12-15T05:53:17	200	12475	7e7d0dc011e692b6080b947ec4d664330da0cfad5414f8ee525966a9ee01f2d0	d/906553/000143774926033786/0001437749-26-033786-index.htm
2026-12-15T10:53:17Z	2026-12-15T05:53:17	200	769726	3c066817161566442ce1a783eb5567b1ad9e6461dc3c7379ee907fd2246d8c88	d/906553/0001437749-26-033268.txt
2026-12-15T10:53:18Z	2026-12-15T05:53:18	200	4175366	d39e018ef86830e41b925734831d771d14b1d4a21921ebe06ce08d9895750a73	d/906553/000143774926033786/bgc20260930_10q.htm
2026-12-15T10:53:19Z	2026-12-15T05:53:19	200	10447	46a476bcc7657c23ad05adee54c64c1083efb34f1c196d267cdbe04b4c161c02	d/1426800/000119312526349236/0001193125-26-349236-index.htm
2026-12-15T10:53:19Z	2026-12-15T05:53:19	200	460347	b5c37afbdd99026d365da25f99e6c65466ffe6e15e25f80af468e6efddb6e4a4	d/1426800/0001193125-26-349198.txt
2026-12-15T10:53:19Z	2026-12-15T05:53:19	200	11842	c536d0c4a950e688da11158609d809fde543e68b48ca4383bec3265b471895e0	d/887343/000088734326000170/0000887343-26-000170-index.htm
2026-12-15T10:53:20Z	2026-12-15T05:53:20	200	11715	63d9e071a4582843f9cb0eff48758cada18fb7356861c9ea3f338a95b1af1b0d	d/2057463/000110465926091896/0001104659-26-091896-index.htm
2026-12-15T10:53:20Z	2026-12-15T05:53:20	200	930224	ad14a79e776e58012535f66a007825eedb0f6c9110cacc617ef5c2127c97dacc	d/2057463/0002057463-26-000019.txt
2026-12-15T10:53:21Z	2026-12-15T05:53:21	200	196369	4fd03cb3fe82f58f8c7e02493579ed09fb42d65817276addbe46c653884bd4e0	d/2057463/0002057463-26-000017.txt
2026-12-15T10:53:21Z	2026-12-15T05:53:21	200	24581	dbd870c093b30e49d136af9b18003ef7b4280b3501af2602e65c17d37529bf94	d/51143/000005114326000078/0000051143-26-000078-index.htm
2026-12-15T10:53:22Z	2026-12-15T05:53:22	200	1083029	ba307926e8d6309fec20d95ec40aab6f191616d9a40d6171a2cad49455956ebe	d/51143/0000051143-26-000077.txt
2026-12-15T10:53:22Z	2026-12-15T05:53:22	200	537325	3a65f356064b5b62add500e4d99b8c0bac1cad40bf0d0a879cf39389dd571aca	d/51143/0000051143-26-000070.txt
2026-12-15T10:53:23Z	2026-12-15T05:53:23	200	3669337	027e669d74f42b4ccb1a3e58fe1183c11f4d3f715bd135d704ad2cb808d9b3fb	d/51143/000005114326000078/ibm-20260630.htm
2026-12-15T10:53:24Z	2026-12-15T05:53:24	200	11240	e37907345cf88f980a90c167488e88e97de5cbf77b35cb8d63b4bfc7e39e7598	d/1590717/000162828026054284/0001628280-26-054284-index.htm
2026-12-15T10:53:24Z	2026-12-15T05:53:24	200	11519	c4c7fd82808dc8212b820bb71682955b8f916a6810c1d68ac2cb6e81fd1710b1	d/50725/000162828026053536/0001628280-26-053536-index.htm
2026-12-15T10:53:25Z	2026-12-15T05:53:25	200	598984	dbb614f308dab80082a2f717b7801edda214b7b3c9ee673ead7d04a0a41aa800	d/50725/0001628280-26-052927.txt
2026-12-15T10:53:25Z	2026-12-15T05:53:25	200	990241	118824da80a2a34c70f36ec7a2c3b144e5e71326e671196c680c87cfc86005a6	d/50725/0001628280-26-052181.txt
2026-12-15T10:53:26Z	2026-12-15T05:53:26	200	2024466	1f2406ed38dfec2ce60299ff5e85a3fea0ae9995c468d1c37bfd4c83bdc55985	d/50725/000162828026053536/gff-20260630.htm
2026-12-15T10:53:26Z	2026-12-15T05:53:26	200	11826	f2e24536e5c2d53f78336a790bdbf88060b4a829508e7d0449f6619bcb0b4540	d/1649096/000143774926026249/0001437749-26-026249-index.htm
2026-12-15T10:53:27Z	2026-12-15T05:53:27	200	12520	322a64b33dffe26a2732dafe176444cc32cb708742e67b5631a75dbbc73ec8c9	d/882184/000088218426000096/0000882184-26-000096-index.htm
2026-12-15T10:53:27Z	2026-12-15T05:53:27	200	868024	0336af360876112acb1c5dca46d95183a411955f60413369973b9745f428e081	d/882184/0000882184-26-000092.txt
2026-12-15T10:53:27Z	2026-12-15T05:53:27	200	2518079	1b882ac75b89e6e53e80b34ee9d21705dad4fd0137de7f2095c845235014dba8	d/882184/000088218426000096/dhi-20260630.htm
2026-12-15T10:53:28Z	2026-12-15T05:53:28	200	11628	1d6e4bc0693081705b92f27a2eef9944c067d1266801fc934bc9720ea0b4fd21	d/1018164/000101816426000068/0001018164-26-000068-index.htm
2026-12-15T10:53:28Z	2026-12-15T05:53:28	200	3015725	32bbbccbe82fb0a9878e476071c9b76a7811226c29f0338dde5622a5ac50599d	d/1018164/0001018164-26-000065.txt
2026-12-15T10:53:29Z	2026-12-15T05:53:29	200	173708	10f93abe468aa55c398828c66d2c23bbf7a10268a5b566e760b2c00d8e987953	d/1018164/0001018164-26-000063.txt
2026-12-15T10:53:29Z	2026-12-15T05:53:29	200	177775	5f3ec4aa10e83e6c3d3518af345f25825676b7986ef912ec4d2e00847a54ce89	d/1018164/0001018164-26-000061.txt
2026-12-15T10:53:30Z	2026-12-15T05:53:30	200	192967	871e1b431350dea44936dd07b600c1c812e4e8e4251feb1386868e8455eb110b	d/1018164/0001193125-26-307870.txt
2026-12-15T10:53:30Z	2026-12-15T05:53:30	200	201188	03df0d0fbedbca71b447c218d1cccd5b80494c386ec4d2bc8b9a30dd1f5989c2	d/1018164/0001018164-26-000058.txt
2026-12-15T10:53:31Z	2026-12-15T05:53:31	200	1640273	256d442c59f65fa45545fff10c4565c2c9e8aa394e5e1bc031ae387b0f221d99	d/1018164/000101816426000068/wlfc-20260630.htm
2026-12-15T10:53:31Z	2026-12-15T05:53:31	200	16773	ccfd52751a4f63a3d3b3377fa53afc74da14a05c52f317b0ec669ee78b3b9da7	d/320187/000032018726000088/0000320187-26-000088-index.htm
2026-12-15T10:53:32Z	2026-12-15T05:53:32	200	485037	3604ed6ee5e1c2d876653ad75a70babc66cfd780c2524cb2aa39c1c22c115231	d/320187/0000320187-26-000076.txt
2026-12-15T10:53:32Z	2026-12-15T05:53:32	200	368711	7280463e111876f17a73fac0afddb18cba5dbfe39a650b58863146737d995cb0	d/320187/0000320187-26-000070.txt
2026-12-15T10:53:33Z	2026-12-15T05:53:33	200	2824470	c67ae1c9023a398efb46970101b2dac0a151b04ced04f505c8aac5f3859dc357	d/320187/000032018726000088/nke-20260531.htm
2026-12-15T10:53:33Z	2026-12-15T05:53:33	200	15418	a8d2f1af4a16752fd6d0852740bc3302b9524e50baa9711000b937005ae9bede	d/8670/000000867026000030/0000008670-26-000030-index.htm
2026-12-15T10:53:34Z	2026-12-15T05:53:34	200	845669	05a5bf79a6bc4a52a127270134779630b57d0bf5e6f200d87de62aef5f559a39	d/8670/0000008670-26-000025.txt
2026-12-15T10:53:34Z	2026-12-15T05:53:34	200	2560662	3139cb28c670c9866779eddf8df048812bbd9b351aa085963afdf1e21d4ef801	d/8670/000000867026000030/adp-20260630.htm
2026-12-15T10:53:34Z	2026-12-15T05:53:34	200	13344	db13779447e273440753c6e6bc8585ba909f054aa5ad53a7d0f8be17e9a53f44	d/1463000/000182912626008344/0001829126-26-008344-index.htm
2026-12-15T10:53:35Z	2026-12-15T05:53:35	200	545952	3e60932c58abb450b64d0d38fd9c29f47f9120259f1ac2532f498c4ffa6a7912	d/1463000/0001279569-26-000738.txt
2026-12-15T10:53:36Z	2026-12-15T05:53:36	200	217682	a46ddb04800e04f4d360710894ddd0ae40b18ca3ea1ef62882d99d7be0d37070	d/1463000/0001279569-26-000705.txt
2026-12-15T10:53:37Z	2026-12-15T05:53:37	200	1348314	9e3f0286dd87cb222ccdf11b2f3e4588c259006543f4039dde708f61d4627d22	d/1463000/000182912626008344/grownrogue_10q.htm
2026-12-15T10:53:38Z	2026-12-15T05:53:38	200	11373	f8007800e338213daeb728df4627b29f361f9320620412e2ae33a075bc64f90f	d/1166708/000149315226036017/0001493152-26-036017-index.htm
2026-12-15T10:53:38Z	2026-12-15T05:53:38	200	192032	d7fbcb24f580d6e1922b91c38327cba324300b3408230df4803c49fee3ac826d	d/1166708/0001493152-26-034608.txt
2026-12-15T10:53:39Z	2026-12-15T05:53:39	200	11831	da44424334240ac5526e990716630747877bffb188f30634e0bfc6fccc859551	d/66570/000006657026000027/0000066570-26-000027-index.htm
2026-12-15T10:53:39Z	2026-12-15T05:53:39	200	594831	4dae512255807d6dabccfbf0875a1eeb3bc4c1606cb2b7b7beaf6fd9d341d78e	d/66570/0000066570-26-000025.txt
2026-12-15T10:53:42Z	2026-12-15T05:53:42	200	188489	f35c089b3526c6500cd866f2bf14665a7b105229d5687b9fd23f33bea4b0f6a9	d/66570/0000066570-26-000022.txt
2026-12-15T10:53:42Z	2026-12-15T05:53:42	200	205457	7351c9b641d6ff1ffface7199eabafb7736e4adde9b8396cbbb013de8453280d	d/66570/0000066570-26-000019.txt
2026-12-15T10:53:43Z	2026-12-15T05:53:43	200	1384776	518927849130f3213d30360402e29ea815f2ad7869af97ebbd9682b58ea3aba9	d/66570/000006657026000027/msa-20260630.htm
2026-12-15T10:53:43Z	2026-12-15T05:53:43	200	11708	84efddd268185d7d500d800041e217d5e40c88a85e5e39c04917eef330d689ea	d/701985/000070198526000029/0000701985-26-000029-index.htm
2026-12-15T10:53:44Z	2026-12-15T05:53:44	200	451952	6cfe9651add70fbc2bebc08476b7e078fdcec1063d4a40eb19c0979921ba79d1	d/701985/0000701985-26-000025.txt
2026-12-15T10:53:45Z	2026-12-15T05:53:45	200	1048365	8cbb187c1dec0597db0f4eb4f7df5e17159f707b6cb238a2849832efa6a9d3cd	d/701985/000070198526000029/bbwi-20260801.htm
2026-12-15T10:53:45Z	2026-12-15T05:53:45	200	12989	82c943da8d05642f515165b7164de512090cf12172a7c5a057a918e81b8ce36d	d/1212545/000162828026068599/0001628280-26-068599-index.htm
2026-12-15T10:53:45Z	2026-12-15T05:53:45	200	12398	2219956652ea4c5d3429e7296614985b4b60a95a90107f742258e81c623dc68a	d/1736035/000173603526000016/0001736035-26-000016-index.htm
2026-12-15T10:53:46Z	2026-12-15T05:53:46	200	10409	54b625e3d4a964c4c601c61b6e28d7f9b6b1470c6d2e7385469e29a4510afab0	d/1015383/000119312526341113/0001193125-26-341113-index.htm
2026-12-15T10:53:46Z	2026-12-15T05:53:46	200	83155052	d6ba80e2310008d21308997fcaec0c9e5595007eb92dad95347f1017f193af5a	d/1015383/0001493152-26-036743.txt
2026-12-15T10:53:50Z	2026-12-15T05:53:50	200	12537	7c46e29d94959d0505ba6e899844d4129dd1b30fe01f480e00d462e2fe171bed	d/1065696/000106569626000056/0001065696-26-000056-index.htm
2026-12-15T10:53:50Z	2026-12-15T05:53:50	200	860315	ab3c4265a0fe6d80f7acf96c2892bb1831a0dfab38b9e541bcd545978d860ba8	d/1065696/0001065696-26-000050.txt
2026-12-15T10:53:50Z	2026-12-15T05:53:50	200	312236	a56544f5c6bae1e3a0bfbe4f0f4283009c53fc7d9dcd3e224cd855f4bae1a7bd	d/1065696/0001065696-26-000047.txt
2026-12-15T10:53:51Z	2026-12-15T05:53:51	200	1918371	3abb5e6f2ef0ab1944848fc826b9823539eb9a727d4622bb4ca74f25469825b0	d/1065696/000106569626000056/lkq-20260930.htm
2026-12-15T10:53:52Z	2026-12-15T05:53:52	200	12670	e1ac3ea43473fe26dbc5312a6eef410e44042294fd26022ff7d4f9df5d3837e3	d/866787/000110465926118791/0001104659-26-118791-index.htm
2026-12-15T10:53:52Z	2026-12-15T05:53:52	200	223668	edbbbfe0f33b554e6202f1f903c0c03a247a2ffe27d41579641c4447ad8b9ac8	d/866787/0001171843-26-006805.txt
2026-12-15T10:53:52Z	2026-12-15T05:53:52	200	180338	965df022c33caa6f5ef9e9e87d193a7f9f2039d5c1dd98b9e4949415dd879859	d/866787/0001171843-26-006565.txt
2026-12-15T10:53:53Z	2026-12-15T05:53:53	200	10291	0e325ac7dce523a4519ccd94c3d0da688eca2590c0b41d3eedf8723194e17f45	d/1860160/000186016026000023/0001860160-26-000023-index.htm
2026-12-15T10:53:53Z	2026-12-15T05:53:53	200	9430761	11f77084071dbd0e5a5dc0a582fa50d7bd422ebebe4d444421d70446998868ab	d/1860160/0001860160-26-000022.txt
2026-12-15T10:53:54Z	2026-12-15T05:53:54	200	3572624	4ae387c3339b380c6c12ed88cf8a241f77630d51519b8372023b9d95565af699	d/1860160/000186016026000023/fly-20260630.htm
2026-12-15T10:53:55Z	2026-12-15T05:53:55	200	11652	ab54c2be4c4eddf4546ee6e4d18b22337f6ba9a35535743d8dfb0944f1faf03c	d/923601/000149315226038024/0001493152-26-038024-index.htm
2026-12-15T10:53:55Z	2026-12-15T05:53:55	200	962802	4d5100ca30b093cea1de7b8bc4239d1d0358909e4587f0d4ddc09d35159b5f57	d/923601/0001493152-26-034615.txt
2026-12-15T10:53:56Z	2026-12-15T05:53:56	200	11580	7a31fba87d9bca70f3c961ae016056e72b621eaebb3cc0bbdc9afed5282a574e	d/1569345/000156934526000038/0001569345-26-000038-index.htm
2026-12-15T10:53:56Z	2026-12-15T05:53:56	200	487907	ffa8f5a674ccf4eff03c7c0d768155491367511926a1078629f9d1266b4f6539	d/1569345/0001569345-26-000035.txt
2026-12-15T10:53:57Z	2026-12-15T05:53:57	200	201476	77cdf8809b8c617d2bfc47feb11c25c7af590b17654faca3ea05699a1dba6618	d/1569345/0001193125-26-347899.txt
2026-12-15T10:53:59Z	2026-12-15T05:53:59	200	1760631	d4f73be1ab9375abc4a6ca0290ae714d6e4d81d2dc9daa49e779063e8752515a	d/1569345/000156934526000038/cxm-20260731.htm
2026-12-15T10:53:59Z	2026-12-15T05:53:59	200	13345	8842c51efa0ec372ef0d7ac9486b30685f4933a6c0fba9673b2be6a3c7c78b41	d/1434728/000162828026056446/0001628280-26-056446-index.htm
2026-12-15T10:53:59Z	2026-12-15T05:53:59	200	618449	3b22ecfbdc863543162d4e0b6b078ce8e45e21a06ddea19ead3b61b34aba5f75	d/1434728/0001628280-26-056434.txt
2026-12-15T10:54:00Z	2026-12-15T05:54:00	200	1143853	c6507efb665d194dfe7fc6a3fb02c9f98e6ed1b0fb0205ee81621936285b47d5	d/1434728/000162828026056446/gwrs-20260630.htm
2026-12-15T10:54:01Z	2026-12-15T05:54:01	200	11457	bd5e1332cab3fb6cdb26daf81aa22708d2c2341fece2ab9e88605d1511c8d007	d/1123360/000112336026000084/0001123360-26-000084-index.htm
2026-12-15T10:54:01Z	2026-12-15T05:54:01	200	1453495	66b0f8bc47f444e17ad89a4701923fbe26f3fcf7e68841e4fc71377ce47a09ca	d/1123360/0001123360-26-000082.txt
2026-12-15T10:54:02Z	2026-12-15T05:54:02	200	1751638	49c99a4fea597cdedd5f2c3210c52820d0c513d30ebc50d60b4376dece3bd1ab	d/1123360/000112336026000084/gpn-20260630.htm
2026-12-15T10:54:02Z	2026-12-15T05:54:02	200	13630	65e3bf05c19dfb63c5793aebc4b7938f4b38311ca6ca26810ad6e3f6c3ccd90d	d/862861/000149315226038732/0001493152-26-038732-index.htm
2026-12-15T10:54:03Z	2026-12-15T05:54:03	200	13473	9562cf9ae7fa81fa594d95c0b80862328571734c0f5d9290f1fb461a0d28200a	d/915389/000091538926000141/0000915389-26-000141-index.htm
2026-12-15T10:54:03Z	2026-12-15T05:54:03	200	929283	f08d90fbb369405d9ca40cb1104fde8c116819a3eecb2c4607877850d8eafdee	d/915389/0000915389-26-000138.txt
2026-12-15T10:54:04Z	2026-12-15T05:54:04	200	2176991	a2772f9451bac97b3d08656fffcac67184e669fec5db3cf900c2c8f851a9cba8	d/915389/000091538926000141/emn-20260630.htm
2026-12-15T10:54:04Z	2026-12-15T05:54:04	200	11574	e14373eb91828fe1092da85f2a8cb7db13abe82a07df5851baa8ceda501063f3	d/1783398/000178339826000117/0001783398-26-000117-index.htm
2026-12-15T10:54:05Z	2026-12-15T05:54:05	200	12177	9669912102a22315836f793c1d36f74473e19030b40d1aa612dc7e93d79e13f1	d/1437578/000143757826000020/0001437578-26-000020-index.htm
2026-12-15T10:54:05Z	2026-12-15T05:54:05	200	523163	ed3292e361c2b4c5d490603b7ba4181fdfbaddf60edb197848ac73591b4c84a5	d/1437578/0001437578-26-000018.txt
2026-12-15T10:54:07Z	2026-12-15T05:54:07	200	1392152	6daabb311efedfdc13e89471febf058f69d2ddb2035517bd1a3da86535c36b80	d/1437578/000143757826000020/bfam-20260630.htm
2026-12-15T10:54:08Z	2026-12-15T05:54:08	200	11986	3fc2fe8da267948a5cf2db773d864b639d3b228098a2065ce4a1b7e5978fee25	d/1788060/000162828026052292/0001628280-26-052292-index.htm
2026-12-15T10:54:08Z	2026-12-15T05:54:08	200	544423	518aae15deb82e6bfef65f37191c01e3537396c1e007d07da60055a6b0ae0795	d/1788060/0001628280-26-051870.txt
2026-12-15T10:54:09Z	2026-12-15T05:54:09	200	2186649	82726954c0ec35d51dc03b43f133b265c59bdba13844a2771d4c2666e73c2e92	d/1788060/000162828026052292/voyg-20260630.htm
2026-12-15T10:54:09Z	2026-12-15T05:54:09	200	11910	daeb419a06302a476af9b9691226ae5b82e279b1d413db1456d3e9976391ee9c	d/1803599/000180359926000136/0001803599-26-000136-index.htm
2026-12-15T10:54:09Z	2026-12-15T05:54:09	200	631572	51796ca8e7a590a461709051181009ae8e889c01b61386f067858cdc4e2f923f	d/1803599/0001803599-26-000133.txt
2026-12-15T10:54:10Z	2026-12-15T05:54:10	200	1866283	4d1f39e5f63cdacd1bc4db7d4aa49c33ffd97acdda013e93c876add9dbedd007	d/1803599/000180359926000136/cnxc-20260531.htm
2026-12-15T10:54:10Z	2026-12-15T05:54:10	200	11791	801ab47521fb6b508dffa70e43d22cc5a65b66d582167acab085b12ec4340d12	d/1285819/000143774926027318/0001437749-26-027318-index.htm
2026-12-15T10:54:11Z	2026-12-15T05:54:11	200	481597	fe4257bfd67d9e1b997ec7613195743a8f64a2a196dfc6f537fc94816d2e7be8	d/1285819/0001437749-26-027313.txt
2026-12-15T10:54:11Z	2026-12-15T05:54:11	200	1621168	2e804b465626f386df32eca432d3b7f2c08895c8ba321baa500c86aa1a8b455e	d/1285819/000143774926027318/omer20260630_10q.htm
2026-12-15T10:54:12Z	2026-12-15T05:54:12	200	11592	99c231abdaf2b2ca6114bb7ccf7dfe3e132744d46bb473281190e549c52afb97	d/1430306/000199937126017452/0001999371-26-017452-index.htm
2026-12-15T10:54:12Z	2026-12-15T05:54:12	200	347189	86fa788c71c3ee0c03e5274b71f799dd8bf6f27c41b34ea1a032fb5bdfd73ee8	d/1430306/0001493152-26-036740.txt
2026-12-15T10:54:13Z	2026-12-15T05:54:13	200	267098	e505b10fed1b3a6ae0cae9cb75b1e28b88bc152336db5f2698e10e26d27ad1cb	d/1430306/0001493152-26-035741.txt
2026-12-15T10:54:14Z	2026-12-15T05:54:14	200	195734	ba30b36d98c813b113249dabf978d28d5202576db882bdda91c85bb02a992994	d/1430306/0001493152-26-034079.txt
2026-12-15T10:54:14Z	2026-12-15T05:54:14	200	1265606	50f9f377ebdbd54d8f2c39521c4fb49874931397e3cbe0dc80b55239bda9a619	d/1430306/000199937126017452/tnxp-10q_063026.htm
2026-12-15T10:54:15Z	2026-12-15T05:54:15	200	11021	ad4c079d8b053a299d87b4d42938534d5e0e5c47cd61929e263be49a4fa26dee	d/1297107/000129710726000014/0001297107-26-000014-index.htm
2026-12-15T10:54:15Z	2026-12-15T05:54:15	200	12181	50c43f4c12542f30817c13036ba4dd9d01e45a1c2982013dedc487eb8290a624	d/21665/000002166526000048/0000021665-26-000048-index.htm
2026-12-15T10:54:15Z	2026-12-15T05:54:15	200	1106312	1de631d4e07e549e385bb5b4aaf037a9559ff8489a193fc453a3ee1ae7c8e12b	d/21665/0000021665-26-000047.txt
2026-12-15T10:54:16Z	2026-12-15T05:54:16	200	1775618	554f060b61a7e61b6446c7f9bb891f2ee6c1bc9561e42d1641a91af63a06946f	d/21665/000002166526000048/cl-20260930.htm
2026-12-15T10:54:16Z	2026-12-15T05:54:16	200	11945	fde4b692645f497d85c5c89132e7a163fb9e663b8d678718bdf400622fb97e76	d/2065601/000162828026057081/0001628280-26-057081-index.htm
2026-12-15T10:54:17Z	2026-12-15T05:54:17	200	12256	5436e83826e56bd6aae10dc2c4ac958dcf134cc609e6f9db770242a36a0b7a73	d/915840/000091584026000052/0000915840-26-000052-index.htm
2026-12-15T10:54:17Z	2026-12-15T05:54:17	200	1240794	f57006aedd0909c8cf6158930bed92fa9fadfbe94b3530b77e5466b4b29dee2d	d/915840/0001104659-26-092299.txt
2026-12-15T10:54:19Z	2026-12-15T05:54:19	200	644994	0b8ac4168ba65258762bf1c6312699b4f970860fea23b9376fcc06926e9ac11f	d/915840/0000915840-26-000049.txt
2026-12-15T10:54:20Z	2026-12-15T05:54:20	200	1707138	452f98a1ef77a9a23a23b02e5e460fbb511499be8edd2a55ff03c63eece1f0ec	d/915840/000091584026000052/bzh-20260630.htm
2026-12-15T10:54:20Z	2026-12-15T05:54:20	200	11126	45d9e6c27cbe9da16daf1164de442903db249fdb67593cc783ea95a6b3a24744	d/1095981/000119312526352444/0001193125-26-352444-index.htm
2026-12-15T10:54:21Z	2026-12-15T05:54:21	200	668986	e585bbd4b63ec047265a1835ebfc2ce0490aa36eb1c23c3e79d1374d430b3d7c	d/1095981/0001193125-26-352346.txt
2026-12-15T10:54:21Z	2026-12-15T05:54:21	200	654874	334dc011389478c25d041ecccd6ea8987a71ae7641a031887b2cc25314320313	d/1095981/0001193125-26-332939.txt
2026-12-15T10:54:22Z	2026-12-15T05:54:22	200	2650368	2975f87cdcb03b4683adb9de3265aba5ea33e9e48570fbf4158dff0a0af292a5	d/1095981/000119312526352444/pstv-20260630.htm
2026-12-15T10:54:22Z	2026-12-15T05:54:22	200	12153	7efcc56302cf420c249ef13f4f0979aab9ea6a4ec527095833c5dafd3c9ec1aa	d/1319161/000131916126000032/0001319161-26-000032-index.htm
2026-12-15T10:54:23Z	2026-12-15T05:54:23	200	1740251	4c9c46b03f712b1bb8c235383bb0684f856cf7b5f658f72911929f6cc0e145c5	d/1319161/0001319161-26-000031.txt
2026-12-15T10:54:24Z	2026-12-15T05:54:24	200	246234	bb69195a4f891f01c24be5e1f8089711835d01b42b9c98a9abb0be952c8e5721	d/1319161/0001193125-26-329621.txt
2026-12-15T10:54:24Z	2026-12-15T05:54:24	200	149937	ff3525759f7cd955141245b46fdf0e4a84944fdf2dbf26b76848b0baa4931dcb	d/1319161/0001193125-26-328811.txt
2026-12-15T10:54:25Z	2026-12-15T05:54:25	200	2128728	39f675ad8471f2fd09bb046b2c0bab7bf05a22e794ed97f522fcd1d7f0fefc38	d/1319161/000131916126000032/wmg-20260630.htm
2026-12-15T10:54:25Z	2026-12-15T05:54:25	200	11676	286bd674160924ce60214be810361593e8c7d8137a056d93b6dc1e69eb9ef9ba	d/1230245/000123024526000032/0001230245-26-000032-index.htm
2026-12-15T10:54:26Z	2026-12-15T05:54:26	200	11531	7028d6721fec79dfc61d9e2f4ee45884955e3c28da68f45a347b10e83a48a4f1	d/1289490/000128949026000053/0001289490-26-000053-index.htm
2026-12-15T10:54:26Z	2026-12-15T05:54:26	200	10366	b86af4b91ce14af0d366005a2e971beb225f232b48a38904bf73351302bdec61	d/105016/000119312526340204/0001193125-26-340204-index.htm
2026-12-15T10:54:26Z	2026-12-15T05:54:26	200	575571	508852306bfd1067f75eeb2c4982dd41d8fce99a7bd7c6c805a6fcbd76a7e59a	d/105016/0001193125-26-322168.txt
2026-12-15T10:54:27Z	2026-12-15T05:54:27	200	2277671	4f478f2e6e2c8ac9c829fbcb229e532df8d329b9a8722f1814fdbc026bf78061	d/105016/000119312526340204/wso-20260630.htm
2026-12-15T10:54:28Z	2026-12-15T05:54:28	200	12041	d9670fea21b4fac8d98b448fd76f49ce6ffeb7f663818835363eb36300b56625	d/1057706/000105770626000023/0001057706-26-000023-index.htm
2026-12-15T10:54:28Z	2026-12-15T05:54:28	200	11807	324294a01443abbb83f2f7b5ad7cb70a251c88181523eec311e87329b439052b	d/819926/000147793226005074/0001477932-26-005074-index.htm
2026-12-15T10:54:28Z	2026-12-15T05:54:28	200	2397281	efc67dfc27a8baea325fef01cfd2ed37e1a765c3ad5f46f04202cfe32f663ee2	d/819926/0001477932-26-004679.txt
2026-12-15T10:54:29Z	2026-12-15T05:54:29	200	11494	70198676e7ed69ac15313e4cda8d5a77455d957333c60e0d66f01613d7360100	d/1524025/000162828026060403/0001628280-26-060403-index.htm
2026-12-15T10:54:30Z	2026-12-15T05:54:30	200	377464	be9bc0ddf9f906320e038284a8b964412127c09c360def2b9d45d4acf33fcd71	d/1524025/0001628280-26-060088.txt
2026-12-15T10:54:30Z	2026-12-15T05:54:30	200	1177668	f8a2423bcb296ef7ed36406760388154d64843292eacba86f4309b237765c0fc	d/1524025/000162828026060403/tlys-20260801.htm
2026-12-15T10:54:31Z	2026-12-15T05:54:31	200	10402	aa3862b5a51409d014583441ccd892723bde25e2da26aa0b5f0c2db198fa6165	d/29002/000119312526335450/0001193125-26-335450-index.htm
2026-12-15T10:54:31Z	2026-12-15T05:54:31	200	26939988	6db5c6b9411236c3e599b282cad9cae533b4e9699eaf48828f8873792bb2baeb	d/29002/0001193125-26-335408.txt
2026-12-15T10:54:34Z	2026-12-15T05:54:34	200	208368	a8e75056f7c863d93217db2f9ade43db2bc32cb0f8ed4ae15ab4325d12eeeb24	d/29002/0001193125-26-321208.txt
2026-12-15T10:54:35Z	2026-12-15T05:54:35	200	201712	7dd57d92d71814d3cab0c01e27739cf72b0a697f05076f707b0b1fe76d32bfa6	d/29002/0001193125-26-304836.txt
2026-12-15T10:54:36Z	2026-12-15T05:54:36	200	1749070	85024fff4abca46384f6fd4ca934b9648c285cd9d95ba9f5f57f6e2c3c905fa1	d/29002/0001193125-26-302584.txt
2026-12-15T10:54:37Z	2026-12-15T05:54:37	200	3256116	c1ae9e57b250b3246137e4008413eaa69c4c61dc29506e0276b1d1acf0eeaee1	d/29002/000119312526335450/diod-20260630.htm
2026-12-15T10:54:37Z	2026-12-15T05:54:37	200	21321	c79eec97cad6403abd98b5ae2d586db8e2948d73ee3d816e7d704be30c0fe6c8	d/1101239/000110123926000147/0001101239-26-000147-index.htm
2026-12-15T10:54:38Z	2026-12-15T05:54:38	200	11975	f3b0a673f0c83f0c960caf25cd11bf552d6e83adc0d7eb7b174c3fb3abf18efb	d/1437958/000143795826000061/0001437958-26-000061-index.htm
2026-12-15T10:54:38Z	2026-12-15T05:54:38	200	11580	12f6ba3734a11b93a4800b75c255061706c62eccc7c1b03b47fe98b45f144a8b	d/1331754/000133175426000161/0001331754-26-000161-index.htm
2026-12-15T10:54:38Z	2026-12-15T05:54:38	200	11913	511b07c43dfdf4f00932ebfec7f81b206fd50ba5883c781ef37c2374bd2472db	d/1453593/000149315226036981/0001493152-26-036981-index.htm
2026-12-15T10:54:39Z	2026-12-15T05:54:39	200	381052	3bcfc1c3b3846405fe0d6d646de521ef5bb8f082fd67b2cbe6bceaaccb1c4dda	d/1453593/0001493152-26-036979.txt
2026-12-15T10:54:39Z	2026-12-15T05:54:39	200	285617	3a4cd122aa62f28c9bebdbd7735851fe3721b3d972ba6b2d1062edc081979c84	d/1453593/0001493152-26-036586.txt
2026-12-15T10:54:40Z	2026-12-15T05:54:40	200	953233	17b2048e10af05335fbb8f2fbcd11576013160719da2c009647e031feef025ac	d/1453593/000149315226036981/form10-q.htm
2026-12-15T10:54:40Z	2026-12-15T05:54:40	200	11440	473ec568f10ab1c946654832fb3bccc80b2c93cedc484ae85b07ea77a6825ec3	d/1800/000162828026050134/0001628280-26-050134-index.htm
2026-12-15T10:54:40Z	2026-12-15T05:54:40	200	1045039	4d93b07bd92af007aa84f5a99f0db183ae79db8400d3fceb4d5867c89312fb68	d/1800/0001628280-26-048377.txt
2026-12-15T10:54:41Z	2026-12-15T05:54:41	200	1580387	061563d988bbfbeeee7a4ac69a0f7c86ef0d802227bde4a48a73a4c6c3a29118	d/1800/000162828026050134/abt-20260630.htm
2026-12-15T10:54:41Z	2026-12-15T05:54:41	200	12235	bf7cdf021ae23c07c7717e9112b81c20c2bc0c45fd6f082b0bd2a13c47c01881	d/1318605/000162828026066775/0001628280-26-066775-index.htm
2026-12-15T10:54:42Z	2026-12-15T05:54:42	200	5568283	ddec505db52e182b2b1dbc1d993b865aeb094ac09c4d4ca2443550b12d60dabd	d/1318605/0001628280-26-066738.txt
2026-12-15T10:54:43Z	2026-12-15T05:54:43	200	156965	60c9d607b871dd2d5d6e5e53f79fe14f284580265c1b060852a8fb8b0b4f45c7	d/1318605/0001628280-26-064366.txt
2026-12-15T10:54:43Z	2026-12-15T05:54:43	200	1605249	39bfde67dab1a5eb0b82765812a7ba0a867d10c146276f50aa511c1ccb11a82b	d/1318605/000162828026066775/tsla-20260930.htm
2026-12-15T10:54:43Z	2026-12-15T05:54:43	200	13155	bc79e7ed53b10b9c07ec9b53c265792e29f725123143e5ac4162eed5a0a9d125	d/1137789/000113778926000159/0001137789-26-000159-index.htm
2026-12-15T10:54:44Z	2026-12-15T05:54:44	200	653643	17707cd083bfb45086dd7c1ee701cc384a887b4ce5b5192544a44019de2f8a91	d/1137789/0001137789-26-000153.txt
2026-12-15T10:54:44Z	2026-12-15T05:54:44	200	2342743	879ee59ecc3eb763a53885138520e39eaebb379793af49ed265c075cc4aa5912	d/1137789/000113778926000159/stx-20260703.htm
2026-12-15T10:54:45Z	2026-12-15T05:54:45	200	12414	4a26e500bca8ece24b27e44359874981a5627003d4c1272dc2fcdfd00141ee4e	d/1528849/000110465926106764/0001104659-26-106764-index.htm
2026-12-15T10:54:45Z	2026-12-15T05:54:45	200	1341345	6e67460329971efde0510484fa98949e511f3243b1ab209563eba33e532f5cbd	d/1528849/0001104659-26-106743.txt
2026-12-15T10:54:46Z	2026-12-15T05:54:46	200	2926266	dac10e9a1afabcec792e9d6e8f953ad4db4c8e189b0bfb8e01c1a5c16a733a04	d/1528849/000110465926106764/rh-20260801x10q.htm
2026-12-15T10:54:46Z	2026-12-15T05:54:46	200	11929	067f526cd21073fc60cdb42ff979c927756ec49e190638d3210ec8ae18cc4b02	d/1263364/000149315226040822/0001493152-26-040822-index.htm
2026-12-15T10:54:47Z	2026-12-15T05:54:47	200	1024090	1940c610e4e16094f0a3b02c4ea0fdbfba00db1d4b793c7aa420b5d1628d4399	d/1263364/0001493152-26-036992.txt
2026-12-15T10:54:49Z	2026-12-15T05:54:49	200	12037	e5d45895aa055adde6fa31d1114c71a70f7de64f972c37a7305dd39475ee47a3	d/1133416/000114036126032945/0001140361-26-032945-index.htm
2026-12-15T10:54:49Z	2026-12-15T05:54:49	200	887411	3b919fcc9660e3980b36962475dd933a6d74ce0f26486eee565438404e0040e4	d/1133416/0001140361-26-032946.txt
2026-12-15T10:54:50Z	2026-12-15T05:54:50	200	166381	c1522085f6f90b79de5bc39322efedcdb058abcd13496d1f5ded236649c38b35	d/1133416/0001140361-26-031058.txt
2026-12-15T10:54:51Z	2026-12-15T05:54:51	200	11630	c4d063d86709e754857841cd37d3cd955541b4868c5ff423ba969b115eed0a78	d/1376231/000121390026090304/0001213900-26-090304-index.htm
2026-12-15T10:54:51Z	2026-12-15T05:54:51	200	183892	4c3543b8d26839ceebc9fd43cbd3adb5bdd0dab8d0fb8d44a4e8cb17860e02d2	d/1376231/0001213900-26-080635.txt
2026-12-15T10:54:52Z	2026-12-15T05:54:52	200	11872	13d20a73c85997f568a237d503e43333f2a2fe02c4c0e489fa63fe9913f270bb	d/1035002/000162828026050937/0001628280-26-050937-index.htm
2026-12-15T10:54:52Z	2026-12-15T05:54:52	200	1176959	0256aed79192128244d8e8754db5b45bc19e1e40402c031d93f6efdfe7490336	d/1035002/0001628280-26-050822.txt
2026-12-15T10:54:53Z	2026-12-15T05:54:53	200	139728	4d0fd9d9b08f8438e057d7a62ea19d643cfe876e2c7a4704dcc027bc0099c6b4	d/1035002/0001628280-26-048495.txt
2026-12-15T10:54:53Z	2026-12-15T05:54:53	200	2408069	30bf99302b21eec9d4e31d928ba25dfed7ce2a8d0cee564ba9225bc02d526e68	d/1035002/000162828026050937/vlo-20260630.htm
2026-12-15T10:54:54Z	2026-12-15T05:54:54	200	11480	83305c22d856b626d858dddcf783bd0edaaa706878bcac2ff837cd81e678a393	d/884887/000088488726000044/0000884887-26-000044-index.htm
2026-12-15T10:54:54Z	2026-12-15T05:54:54	200	643063	be208a3998908605d0010cd6ab34895d0b283e71d6a62f6976ff84957fc20d69	d/884887/0000884887-26-000042.txt
2026-12-15T10:54:54Z	2026-12-15T05:54:54	200	1793054	55c8ea32f113c70ff5bee5eb9c604a59ec3df9aeb34b0230c38afc17d60e2d2e	d/884887/000088488726000044/rcl-20260930.htm
2026-12-15T10:54:55Z	2026-12-15T05:54:55	200	11732	2e31fd25e7f8769d09c4b67ca9fb0aa4c776d49aa02c925d6e2cabd87a45c428	d/1124524/000110465926092107/0001104659-26-092107-index.htm
2026-12-15T10:54:55Z	2026-12-15T05:54:55	200	415693	610bbaa2ff6dd4bc7e4c272eafe6c9c87f345cb62828885af2e7282b502278d3	d/1124524/0001104659-26-092064.txt
2026-12-15T10:54:56Z	2026-12-15T05:54:56	200	3185020	9c92cfa311737e79bca22f126d99a2d6e57343904ef177f4ecdd7f2361e3cb54	d/1124524/000110465926092107/cyrx-20260630x10q.htm
2026-12-15T10:54:56Z	2026-12-15T05:54:56	200	12299	5336356e9f4010f9b12e6693b4ba7975c313dec91f8db26ffad30fb2a9f6c43d	d/1979414/000182912626008512/0001829126-26-008512-index.htm
2026-12-15T10:54:57Z	2026-12-15T05:54:57	200	250899	daedd3fa2b4fb855dc0008eef38abab816ac754a44642c33a9254119a19e9cb4	d/1979414/0001829126-26-008543.txt
2026-12-15T10:54:57Z	2026-12-15T05:54:57	200	12208	e0ab9251c00bb4d6cd72a0573106a0eea3f70a00c26ce2386293ea6172a1c18e	d/1065088/000106508826000177/0001065088-26-000177-index.htm
2026-12-15T10:54:57Z	2026-12-15T05:54:57	200	699192	ea742e765b001b129d90b182dc5897a1f4e67e721943409114d25c1ca29b4bf3	d/1065088/0001065088-26-000174.txt
2026-12-15T10:54:58Z	2026-12-15T05:54:58	200	1833686	64a199547d1f40cb902730b333974bc02099a1141c77a1790cbd6e4aa2f9ea4b	d/1065088/000106508826000177/ebay-20260630.htm
2026-12-15T10:54:58Z	2026-12-15T05:54:58	200	11830	b2ad228ea129d5456ea7da279d0ce7c651108d6db999678926a2b7762e2af38e	d/2031750/000203175026000064/0002031750-26-000064-index.htm
2026-12-15T10:54:59Z	2026-12-15T05:54:59	200	11559	12dd4da4e60a1332d682e4f4999e537e0195d42c3c61bfd701388fc158190562	d/1377936/000121390026075931/0001213900-26-075931-index.htm
2026-12-15T10:54:59Z	2026-12-15T05:54:59	200	11959	87422f8f0a627080724a7cf16750212f8281048080c032c058d97f394701988f	d/930245/000149315226038396/0001493152-26-038396-index.htm
2026-12-15T10:54:59Z	2026-12-15T05:54:59	200	501260	2f62ea2b077b3f3758d2631941f9f84049faa6bf831c3742edc1dbe47aa109a8	d/930245/0001493152-26-036868.txt
2026-12-15T10:55:00Z	2026-12-15T05:55:00	200	214324	f8a7c33b14356bb6e50c22016a68e4970a68abd043fa0eb42979c13e994a4f8a	d/930245/0001493152-26-036605.txt
2026-12-15T10:55:00Z	2026-12-15T05:55:00	200	10914525	8693840af712467f1522d4cb448c1eb4091d2a2af5622aa8ded603af137a6429	d/930245/0001493152-26-036274.txt
2026-12-15T10:55:02Z	2026-12-15T05:55:02	200	310172	909e1b06def431cc195d43ea2df9bc8962317fc8b5b9160dc6e5f80e4f5f746b	d/930245/0001493152-26-035935.txt
2026-12-15T10:55:02Z	2026-12-15T05:55:02	200	304088	99554d1b73515141210e93c3f5c78b08fd038237224f9c3c1b8e82274d72761a	d/930245/0001493152-26-035332.txt
2026-12-15T10:55:02Z	2026-12-15T05:55:02	200	8233830	902561c1d34411d68de221889bf7d8c338f175ed58385029892da1216d30d9f4	d/930245/0001493152-26-034714.txt
2026-12-15T10:55:03Z	2026-12-15T05:55:03	200	11908	902443e1c7de3b9ec7fff9e4b25be6b5e666a9b6c23f0e5b32989a98dad396c0	d/728535/000143774926024397/0001437749-26-024397-index.htm
2026-12-15T10:55:04Z	2026-12-15T05:55:04	200	896953	4d80c73c5a0fbb6c2549d38f1b602a46f99f5c92bafb64a816d9c26e3d5ec810	d/728535/0001437749-26-023629.txt
2026-12-15T10:55:04Z	2026-12-15T05:55:04	200	1181005	53f045294dc6f646f06b91d50b0ab83318b09c2384ff3ebc76322fd7976cd724	d/728535/000143774926024397/jbht20260630_10q.htm
2026-12-15T10:55:04Z	2026-12-15T05:55:04	200	14107	55429354159c5b792bb2df3f339818efb2753a7082dc27f8951197284fcdb5e1	d/16918/000001691826000040/0000016918-26-000040-index.htm
2026-12-15T10:55:05Z	2026-12-15T05:55:05	200	17246298	b7384217ac9528cbe2b86e8d7327fbf70fae8ed5948e6ef1de654ea817304e58	d/16918/0000016918-26-000039.txt
2026-12-15T10:55:11Z	2026-12-15T05:55:11	200	764654	b1cafbbf69ef3b4981c5b7abf75b06c974a1fd7bc19b4f6fda2b54a2ee5a9dec	d/16918/0001193125-26-395558.txt
2026-12-15T10:55:12Z	2026-12-15T05:55:12	200	2244722	6bd06f4b26444d74a79ef6e277dff66fe172fee14c8b84183e84d895aba1c7f0	d/16918/000001691826000040/stz-20260831.htm
2026-12-15T10:55:13Z	2026-12-15T05:55:13	200	13970	09cf849537cb92743f5c707e46e5044a4243b0b28a4e24f7f1b25c5232779a6b	d/1601485/000160148526000056/0001601485-26-000056-index.htm
2026-12-15T10:55:13Z	2026-12-15T05:55:13	200	2138449	8a479ffd81ab67261f770db4d3b7988e41ef1510966775a6fa01b364d8de2ab6	d/1601485/0001601485-26-000055.txt
2026-12-15T10:55:14Z	2026-12-15T05:55:14	200	1059350	05b99f149d9964924697ec7bac28e8ea04831c68775ffa7ae06899cde8b2a350	d/1601485/000160148526000056/eltx-20260630.htm
2026-12-15T10:55:15Z	2026-12-15T05:55:15	200	11355	29e018bcad62eafb72146ccd2ee0c8e32245c5916ee59fa905e7675f92b28b51	d/1254699/000125469926000018/0001254699-26-000018-index.htm
2026-12-15T10:55:15Z	2026-12-15T05:55:15	200	7944877	5ac6392f18892e30148898288c809acc6c3f8004fb4812df5e723fa2f3d09cc2	d/1254699/0001104659-26-089810.txt
2026-12-15T10:55:16Z	2026-12-15T05:55:16	200	1607844	5e68d10b5c33df8f54fcaadadf4cfeec2e3deb465155fea2af3894426db33886	d/1254699/0001104659-26-086692.txt
2026-12-15T10:55:17Z	2026-12-15T05:55:17	200	9428961	4147b15e6c1d189ae0c629246601decba782242633eb7362382ab7d9d6d4047d	d/1254699/0001254699-26-000015.txt
2026-12-15T10:55:19Z	2026-12-15T05:55:19	200	16312	e037ffd6af3e52b2572cd79414fccd37be1ab17580e9f7bcfd1a9497cb042d6c	d/1580808/000158080826000045/0001580808-26-000045-index.htm
2026-12-15T10:55:19Z	2026-12-15T05:55:19	200	2877696	2f710f1371497b56305ed299a0c21d0703c43428e5ea512b54bd33aadf77dcee	d/1580808/0001580808-26-000042.txt
2026-12-15T10:55:30Z	2026-12-15T05:55:30	200	6477542	8333b91db2953baf5f633d6377165ddf904703ab10aeb56992fa7129ad426171	d/1580808/0001580808-26-000041.txt
2026-12-15T10:55:31Z	2026-12-15T05:55:31	200	1593327	b53541d6be05e4f32146e8677d25e94abdec94e1cc492b203473804cde13f8bb	d/1580808/000158080826000045/aten-20260630.htm
2026-12-15T10:55:31Z	2026-12-15T05:55:31	200	12228	3e4823ce3b9b36b24955c60f17a924264d99f2d1049011bc42ae3e8dec6c845a	d/1840877/000121390026086974/0001213900-26-086974-index.htm
2026-12-15T10:55:32Z	2026-12-15T05:55:32	200	363187	897f69adf247bb25326b5f07be809b93cedb844c7559e57ce98de5d56f9b2fb6	d/1840877/0001213900-26-087221.txt
2026-12-15T10:55:32Z	2026-12-15T05:55:32	200	13598	1302f70ff42d85fb7d87a235325f4bcabaf4b7e36792fbc4a95d9be5a937e2ee	d/1069899/000110465926101493/0001104659-26-101493-index.htm
2026-12-15T10:55:33Z	2026-12-15T05:55:33	200	916864	e04cc9ba6f1d3205e894b438b08aaef90a523bde291422a098fc753662d78011	d/1069899/0001104659-26-101531.txt
2026-12-15T10:55:33Z	2026-12-15T05:55:33	200	11465	09842d4beada4343c180357bac1d11390b5a1173b8641434d33809db213d6f5c	d/1487197/000149315226038426/0001493152-26-038426-index.htm
2026-12-15T10:55:34Z	2026-12-15T05:55:34	200	293841	1c08cd288757fcea7d33b68e2546c286ea5d328900c19dc7c504698aa60b1939	d/1487197/0001493152-26-038380.txt
2026-12-15T10:55:34Z	2026-12-15T05:55:34	200	203980	66cabea1ef2efa9e386c2f5d0204dcbad24f2b31964d13dbd806513cbcca7fc6	d/1487197/0001493152-26-036569.txt
2026-12-15T10:55:34Z	2026-12-15T05:55:34	200	652929	1e654139f531c0d43f03a3a370c34c94dc8afd9fd192d117516bb4ac0a93e44f	d/1487197/000149315226038426/form10-q.htm
2026-12-15T10:55:35Z	2026-12-15T05:55:35	200	12314	c510c7286d903204026b0f67ab937c15ad56678ee1df23b7052bddc57ea3338f	d/1644378/000164437826000020/0001644378-26-000020-index.htm
2026-12-15T10:55:35Z	2026-12-15T05:55:35	200	6344468	19d813072ca17a2e8ac3385f844212b49111e59c2db0c720b49f0ee86aa168bd	d/1644378/0001644378-26-000019.txt
2026-12-15T10:55:36Z	2026-12-15T05:55:36	200	2034700	eb09c32aa134aa5485621db95c0c6cbde8d53b5ec409e668397bd9609fb22264	d/1644378/000164437826000020/rmr-20260630.htm
2026-12-15T10:55:37Z	2026-12-15T05:55:37	200	14312	55738b833088317f338ffcb2f2cd4f84951bc6ee834e705aa677ac797b839508	d/1599298/000159929826000068/0001599298-26-000068-index.htm
2026-12-15T10:55:38Z	2026-12-15T05:55:38	200	6514382	1d5cff7fd63f6ce821172b54b843a3b7e64d5a0a58f8851952e3c2a8fca77256	d/1599298/0001599298-26-000067.txt
2026-12-15T10:55:39Z	2026-12-15T05:55:39	200	513091	8030ff7527501fa8f4dadd6e6079e42caf35e4cf1afe556431c67a587288668e	d/1599298/0001193125-26-314214.txt
2026-12-15T10:55:40Z	2026-12-15T05:55:40	200	2337439	843a4ba131af3dd0aeeb8de4b4013eddbab00f5bbd1cdb42ce0557c18e75cdeb	d/1599298/0001599298-26-000058.txt
2026-12-15T10:55:41Z	2026-12-15T05:55:41	200	909830	7fa6ad3fc555b3d3669ca777d52021f8f96f07e4f8974b402daa10870caf2d0b	d/1599298/000159929826000068/smmt-20260630.htm
2026-12-15T10:55:41Z	2026-12-15T05:55:41	200	13266	abf10ac597db6e0ec35ca2a7e401e7a25366166c896a9c8ce830d76e4fcb7608	d/16058/000162828026054195/0001628280-26-054195-index.htm
2026-12-15T10:55:42Z	2026-12-15T05:55:42	200	621197	72bc346630b8f13c8a514394176de507a00b583689cf3207a5ce5293ddbd204f	d/16058/0001628280-26-053448.txt
2026-12-15T10:55:42Z	2026-12-15T05:55:42	200	1832430	70ac41007fabd4d1d6dcb361ef63b90a14ef4e60e3adf9085b04b51175cbb747	d/16058/000162828026054195/caci-20260630.htm
2026-12-15T10:55:43Z	2026-12-15T05:55:43	200	10426	d787fee87468539c64c742500fb8de30fdf157337f570f30c3d47b7d79d6c9dd	d/1891856/000119312526342538/0001193125-26-342538-index.htm
2026-12-15T10:55:43Z	2026-12-15T05:55:43	200	422509	7150daa04615553eb465c18c9feac69e494ab2e9f006d3fdad0004d39891e7b5	d/1891856/0001193125-26-342660.txt
2026-12-15T10:55:46Z	2026-12-15T05:55:46	200	890040	f1d624cdf61fd166601a3391e501caa767259caaf455526ad2f972f962471d77	d/1891856/0001193125-26-342377.txt
2026-12-15T10:55:46Z	2026-12-15T05:55:46	200	3576385	090b58f572a58c45400a2ea6096e3e208227fdb2d1f36e14c51bb287c7b5c959	d/1891856/000119312526342538/genk-20260630.htm
2026-12-15T10:55:47Z	2026-12-15T05:55:47	200	12948	1cb92f1a8616a8c63217f6d553edacc89bd53a79fcbc35bb05e78d300ce5817f	d/66740/000006674026000246/0000066740-26-000246-index.htm
2026-12-15T10:55:47Z	2026-12-15T05:55:47	200	1166941	f3ccd45db6aa2bf23ebbd2311586933568cfe3332d5d262af5640e4415bacb39	d/66740/0000066740-26-000242.txt
2026-12-15T10:55:48Z	2026-12-15T05:55:48	200	2252399	282d9ad5b4fb7c5ea48e2f63b1e33c53c3a4d387d4708ca1ead2d211580042b0	d/66740/000006674026000246/mmm-20260630.htm
2026-12-15T10:55:49Z	2026-12-15T05:55:49	200	10449	7156474bdbaff5468023af5e93ed250e0bbc0aef89db4d973d62b5e54937a68c	d/1493761/000119312526338384/0001193125-26-338384-index.htm
2026-12-15T10:55:49Z	2026-12-15T05:55:49	200	722955	d1ab74811cf051a62c89acc48394e69b42a00adade6acb83288140244e164451	d/1493761/0001193125-26-338051.txt
2026-12-15T10:55:50Z	2026-12-15T05:55:50	200	312621	050f81d632185a3ef8f81cdb89357dbb790ddd2bc7df6a7ab87a30fa216870e3	d/1493761/0001193125-26-329128.txt
2026-12-15T10:55:52Z	2026-12-15T05:55:52	200	2521543	3dc2c946512f65688a0dae223183c37108b3f0a88b086be3933de275029a7ed6	d/1493761/000119312526338384/tbch-20260630.htm
2026-12-15T10:55:53Z	2026-12-15T05:55:53	200	13045	d0e9e720efec54c4dd2e243e46b183bf8c30146dcf42abb41cd13c4fdf145b08	d/1873875/000162828026063506/0001628280-26-063506-index.htm
2026-12-15T10:55:54Z	2026-12-15T05:55:54	200	247853	b038348f4518b34e71a7f89ae261adc6b2675fdbfc4d2491d52ac6a03961be32	d/1873875/0001213900-26-098213.txt
2026-12-15T10:55:54Z	2026-12-15T05:55:54	200	11546	be4325d2faa3cc36de111c8be8f1a68731b531393f8b682b3de2ed1d0982cf50	d/1320461/000132046126000114/0001320461-26-000114-index.htm
2026-12-15T10:55:54Z	2026-12-15T05:55:54	200	649726	164f8f3e9ee58e9ba1fd1ec12cc4ad583f3928c1697dfc823566b20f5f2df580	d/1320461/0001320461-26-000110.txt
2026-12-15T10:55:55Z	2026-12-15T05:55:55	200	1553436	29132a27c703f220794a56599f4b666ccc8c4bdcf01f59c3c0fa0cd5fec681b9	d/1320461/000132046126000114/cps-20260630.htm
2026-12-15T10:55:56Z	2026-12-15T05:55:56	200	11882	da43566dfbd749290a3b0ffa35dd7117ca60f76d00d6a2ae562b649917d64746	d/46250/000004625026000044/0000046250-26-000044-index.htm
2026-12-15T10:55:56Z	2026-12-15T05:55:56	200	434162	629a023510389b606722be872b702a6a414c3d095323b09cf3764cfde59ecb41	d/46250/0000046250-26-000043.txt
2026-12-15T10:55:57Z	2026-12-15T05:55:57	200	1047642	b2a506bd87e5cddcbffd7127e60736486c761ffb5610d0b7afbb5f7bf37d2949	d/46250/000004625026000044/hwkn-20260927.htm
2026-12-15T10:55:58Z	2026-12-15T05:55:58	200	12436	1e81ae235ddb520654258a428993af1926309bbbff6fd1a791ae5c6b21f99e99	d/1590496/000121390026101291/0001213900-26-101291-index.htm
2026-12-15T10:55:58Z	2026-12-15T05:55:58	200	186081	7846f2accd4fea6d04d00d08fc4e559a23240b7799a364c148714c6c897f9b0e	d/1590496/0001213900-26-100070.txt
2026-12-15T10:55:58Z	2026-12-15T05:55:58	200	13807	76ad1af3ab1d0c3be84a00c382b9c0ef681a136117a65d35a48c27489f9ff347	d/763532/000143774926029621/0001437749-26-029621-index.htm
2026-12-15T10:55:59Z	2026-12-15T05:55:59	200	219381	515c0a69f265a72f4ad8353aaef61190e286aecf87222cc0cbbeaeb1c445603d	d/763532/0001437749-26-028937.txt
2026-12-15T10:55:59Z	2026-12-15T05:55:59	200	2346854	96ea74409b8aefe1a0836f59513c9fd89fb2a132ad3e986e82c60efb68a9dc8f	d/763532/0001437749-26-028592.txt
2026-12-15T10:55:59Z	2026-12-15T05:55:59	200	208185	e09ea50ff0fa0b7e39941cf1f88d4ad689fa678fc64624afd1947b1886592e32	d/763532/0001437749-26-028591.txt
2026-12-15T10:56:00Z	2026-12-15T05:56:00	200	3869210	3f5395e9104f2363dc635dbd42caaf329d6d2a7c944d0b703d44edbb3102cb05	d/763532/000143774926029621/lyts20260630d_10k.htm
2026-12-15T10:56:01Z	2026-12-15T05:56:01	200	14497	8dc456cd0bebe82d3f11fc2b4c89a629893ccc2ef3f48fb7852d1db375256f8f	d/1804745/000180474526000075/0001804745-26-000075-index.htm
2026-12-15T10:56:01Z	2026-12-15T05:56:01	200	710833	df302b551054e3064517d5c2a2a017f06d7358dc43e403c4c5154a011076461c	d/1804745/0001804745-26-000072.txt
2026-12-15T10:56:02Z	2026-12-15T05:56:02	200	154356	9ac0dc45348aec90a61c053be88804b5d5d39cb6bb67126e1922b00b9329cddb	d/1804745/0001804745-26-000068.txt
2026-12-15T10:56:02Z	2026-12-15T05:56:02	200	2538620	a5559270bd28fd7ec31ea8f5be090e0b89024f98d1ae2eaea1fae0c53a133272	d/1804745/000180474526000075/drvn-20260627.htm
2026-12-15T10:56:03Z	2026-12-15T05:56:03	200	12020	5b6d8c05e858a9152876bcd1beff9f9c629f93cd2712ed8905e819316b1bed20	d/1567264/000156726426000059/0001567264-26-000059-index.htm
2026-12-15T10:56:03Z	2026-12-15T05:56:03	200	252309	0208b489409f803a361921cd5acee62a585f0764ff6e143116d07319391bf395	d/1567264/0001567264-26-000061.txt
2026-12-15T10:56:04Z	2026-12-15T05:56:04	200	17600	a78b919c9aca717844b92504497bd761083510311a0670eaf1b4e091fc145364	d/1262976/000126297626000027/0001262976-26-000027-index.htm
2026-12-15T10:56:04Z	2026-12-15T05:56:04	200	10111245	3c56c15ea0953371bd2dde28e27f4930add48dd8a0a6675c5e7ee6e0f99074a9	d/1262976/0001262976-26-000025.txt
2026-12-15T10:56:05Z	2026-12-15T05:56:05	200	2933922	2f69044702040a938e06aee1875b8e820f3241c91f1494d63ccc523ba8f292c0	d/1262976/000126297626000027/cmpr-20260630.htm
2026-12-15T10:56:05Z	2026-12-15T05:56:05	200	12983	35bad29cbe098dc37adf972fb47741ec50ec47e8186210cdd7b79657e6396296	d/216085/000162828026052652/0001628280-26-052652-index.htm
2026-12-15T10:56:06Z	2026-12-15T05:56:06	200	540112	2e8a029c560671e905f9957fe54a65ad4c2208316ffb439edca4be6cc8e69f6e	d/216085/0001628280-26-052124.txt
2026-12-15T10:56:11Z	2026-12-15T05:56:11	200	773635	11aa1de4c01653ab85040271f8e3dc1bca42f9e868dd668ca7437b9d888c9f90	d/216085/000162828026052652/hvt-20260630.htm
2026-12-15T10:56:12Z	2026-12-15T05:56:12	200	11521	7d65aef94af266822b29ceab81335de600e19e3ec557be92ad656afda05070eb	d/89800/000008980026000049/0000089800-26-000049-index.htm
2026-12-15T10:56:12Z	2026-12-15T05:56:12	200	582052	6d42715edf182b4dc491857b37aa3245eb0e552763baa1917a94671b6e32250f	d/89800/0000089800-26-000046.txt
2026-12-15T10:56:12Z	2026-12-15T05:56:12	200	1612286	49d96c1a3da53025b00307e4429e5c36e8db1ea8812524777bff63db6503d692	d/89800/000008980026000049/shw-20260630.htm
2026-12-15T10:56:13Z	2026-12-15T05:56:13	200	11354	b7f72c9b3ed9cfb7c2060034e28a64ca062ceeafa66eb28e43a75d12cbfd611f	d/886136/000110465926097036/0001104659-26-097036-index.htm
2026-12-15T10:56:13Z	2026-12-15T05:56:13	200	566054	c689f5062e405b3097a75859e86c46f5844f75da6f3c1e403432288f6f173f79	d/886136/0001104659-26-095527.txt
2026-12-15T10:56:14Z	2026-12-15T05:56:14	200	1464938	5fbde612ed946c5f3efbb23052abc0f2adc365ff0c837b25ff0b975b891b7e7b	d/886136/000110465926097036/sga-20260630x10q.htm
2026-12-15T10:56:14Z	2026-12-15T05:56:14	200	10460	640d96871a56464fb9b4e35b3325d72abec4c58f0123779b68ad389e620100a3	d/1719714/000119312526343533/0001193125-26-343533-index.htm
2026-12-15T10:56:14Z	2026-12-15T05:56:14	200	513267	7f4ed7021fd9b548a7395e14b55af7ddda87839d52fd903e38c25da43e0bd2ef	d/1719714/0001193125-26-343519.txt
2026-12-15T10:56:15Z	2026-12-15T05:56:15	200	271184	a78935e73a2935b288ccacb0026cf8431895847b4a89d8759940cc7ef3197093	d/1719714/0001193125-26-343482.txt
2026-12-15T10:56:15Z	2026-12-15T05:56:15	200	2219895	166d6b370b63c6c794a840f24d77add32db6e606dcbb2f19b03ff3121bd68533	d/1719714/000119312526343533/mreo-20260630.htm
2026-12-15T10:56:16Z	2026-12-15T05:56:16	200	11613	5e851d9191a026fdbbad826f6a80f7987f59761e06e4c79cc852f660f2f90fe1	d/2086716/000162828026059189/0001628280-26-059189-index.htm
2026-12-15T10:56:16Z	2026-12-15T05:56:16	200	191920	6f5bb5cd7629a9fcacd3d5c3cd92d0d2be2eb37815a4028d5cb606f8cd6a10ca	d/2086716/0001628280-26-059165.txt
2026-12-15T10:56:18Z	2026-12-15T05:56:18	200	444742	4af1a55facfd843f533fdacc092487551f80ead3037a75a7dd71c380962a3636	d/2086716/0001628280-26-059143.txt
2026-12-15T10:56:19Z	2026-12-15T05:56:19	200	188738	16f0a640803c0135143d164427b28b8d91dcb69ea1e08daa72f8eb5ed5c3b85e	d/2086716/0001628280-26-058139.txt
2026-12-15T10:56:20Z	2026-12-15T05:56:20	200	190686	45656996f009394bbe2494b0d4e6f8869e2b869714d4bdd9d0c296998eddd1ee	d/2086716/0001628280-26-056936.txt
2026-12-15T10:56:20Z	2026-12-15T05:56:20	200	1126141	fd0469ef0f39c4408023cb3638ff1c5ea85bb5879abb055f60731a73fcb9ebda	d/2086716/000162828026059189/nucl-20260630.htm
2026-12-15T10:56:21Z	2026-12-15T05:56:21	200	13565	96f325d471bdb077bdfc083a8423af5ac8b5823d5362053ae676f346bfbf5376	d/2064953/000206495326000087/0002064953-26-000087-index.htm
2026-12-15T10:56:21Z	2026-12-15T05:56:21	200	480808	ec1307752000c6c8970b80f1e02e8ab249f4b066eff69651266ec9f8b44fbf6a	d/2064953/0002064953-26-000085.txt
2026-12-15T10:56:21Z	2026-12-15T05:56:21	200	1779657	377d2b966f5b89efa0b6cac424543c4d93eacb21d9f3f5d538f0227429cad0e6	d/2064953/0001104659-26-086878.txt
2026-12-15T10:56:22Z	2026-12-15T05:56:22	200	13905139	60914a42b2e5b86b7bbdc536a26a591d293f9d336d2001f0146a198ebb192146	d/2064953/0001213900-26-079407.txt
2026-12-15T10:56:24Z	2026-12-15T05:56:24	200	159089	42a6a3c6c74f911675d1bffa7fae21affd78cd757b87d796c3a1c285cd9460a2	d/2064953/0002064953-26-000081.txt
2026-12-15T10:56:24Z	2026-12-15T05:56:24	200	1408723	0b9ed4d568710aad0577ef530dcfd81c21e8d5ab42f63ecc9739709da6d8fe8f	d/2064953/000206495326000087/sols-20260630.htm
2026-12-15T10:56:25Z	2026-12-15T05:56:25	200	10367	9279db6e8516bb1cf67d0454339948ee827280d04c9cfdf31f061cff8910389a	d/1921865/000119312526352603/0001193125-26-352603-index.htm
2026-12-15T10:56:26Z	2026-12-15T05:56:26	200	238586	f8575aaa8bf3647cc90851ce3521fec9a2a67696f2e70748e4ab3e19e14b1425	d/1921865/0001193125-26-336859.txt
2026-12-15T10:56:26Z	2026-12-15T05:56:26	200	215483	85bb6aad4188e9edfb559a24c8680a358f270e30489bb7d78d4c3860535dd541	d/1921865/0001193125-26-333911.txt
2026-12-15T10:56:27Z	2026-12-15T05:56:27	200	1041944	bae3e3f1f11e64e3eb20824e19a5093e321dfefdb54a76660d3f9801db801f43	d/1921865/0001193125-26-331596.txt
2026-12-15T10:56:27Z	2026-12-15T05:56:27	200	215820	61cc8f62d394a642c890fae0eb06dcb0d2d2ed2cc7ae99b9db80b806dded72c5	d/1921865/0001193125-26-324987.txt
2026-12-15T10:56:28Z	2026-12-15T05:56:28	200	221273	508e7444dbdac177d6d91050f7c09c6ec2c2b4a675f0e124201330cfbd3ed7eb	d/1921865/0001193125-26-318936.txt
2026-12-15T10:56:29Z	2026-12-15T05:56:29	200	4601387	44a4d9b085f5db0e8be71495e617c540b7daec87100e3ca6404d35eaee821c21	d/1921865/000119312526352603/aspi-20260630.htm
2026-12-15T10:56:29Z	2026-12-15T05:56:29	200	12404	fe93b2c9fc785560e3a90b9b660a8dbfa9e00b1c544eeaf03ed68c10f7257255	d/1393434/000110465926089450/0001104659-26-089450-index.htm
2026-12-15T10:56:29Z	2026-12-15T05:56:29	200	350121	98db94572ec5526a4282a362a617260736340c155c55e0c234268d5f0e0b0352	d/1393434/0001104659-26-089443.txt
2026-12-15T10:56:30Z	2026-12-15T05:56:30	200	1756526	7eb0c0788ad3bb3f3b8351af65d9bb7def17ff4e14f7cadc689996017719b4f9	d/1393434/000110465926089450/ocul-20260630x10q.htm
2026-12-15T10:56:30Z	2026-12-15T05:56:30	200	12215	def15a5c9e621b8e7e801405e381759d394554da546b9f7250766ec2bbb38537	d/1275187/000162828026065423/0001628280-26-065423-index.htm
2026-12-15T10:56:31Z	2026-12-15T05:56:31	200	2437811	5e83cb3b45efed56612a76799a778fb77eb575921f828367f4dc9c55dfb7656c	d/1275187/0001140361-26-039020.txt
2026-12-15T10:56:32Z	2026-12-15T05:56:32	200	381339	2c80111e4cd14a5543e160c52eeeecf27919a05992e59d0770e44c443ae27653	d/1275187/0001140361-26-039019.txt
2026-12-15T10:56:32Z	2026-12-15T05:56:32	200	909595	f4f32c51e5a7e0ed9cd8f0e3c0260738ed14950306e8ccc2523de877f00d98d3	d/1275187/000162828026065423/ango-20260831.htm
2026-12-15T10:56:33Z	2026-12-15T05:56:33	200	12047	746d7e62983ec596e029b43f61c7cee6190e0ccf09532be70565f47f38e811e0	d/1596993/000159699326000035/0001596993-26-000035-index.htm
2026-12-15T10:56:33Z	2026-12-15T05:56:33	200	641830	b44a64e1ca573be949928d082dcd46fb36fef58820c7c0ecc166b40e2bf6320f	d/1596993/0001596993-26-000038.txt
2026-12-15T10:56:35Z	2026-12-15T05:56:35	200	293810	f4ea7a4a19a28ad43af421b39ca5e5b82a4df175072a05ba880a9744b0f52d6c	d/1596993/0001104659-26-088672.txt
2026-12-15T10:56:35Z	2026-12-15T05:56:35	200	168616	294344ac227bf87c468034a36e48feeb84e343f91d1af3833f9742c6b2bf2e10	d/1596993/0001596993-26-000031.txt
2026-12-15T10:56:35Z	2026-12-15T05:56:35	200	11479	6a898d3785ebb564794c736d9d1b805ce58e9a6cbbbd90cb9b685a8c3fa46168	d/1809750/000147793226005081/0001477932-26-005081-index.htm
2026-12-15T10:56:36Z	2026-12-15T05:56:36	200	344990	e5a7ee2fc68d5d161b74438fdeda61564b81b9a641a8aab2bb618930ab8bfd92	d/1809750/0001477932-26-005007.txt
2026-12-15T10:56:39Z	2026-12-15T05:56:39	200	432800	1350b5a127dcf2d5ab6522301afd72a48ecda9f2156f0803c0076dcccd26a6f1	d/1809750/0001477932-26-004877.txt
2026-12-15T10:56:39Z	2026-12-15T05:56:39	200	156535	b2e370bac1d82cd6e9f03143cce9ccad45a5dfa4af698e3ec15134a1409ca54f	d/1809750/0001477932-26-004776.txt
2026-12-15T10:56:40Z	2026-12-15T05:56:40	200	243495	b1578c322d6a1da8d5fb8930f6fd1f57294f0968781dc91f001d20e21321fc2a	d/1809750/0001477932-26-004660.txt
2026-12-15T10:56:41Z	2026-12-15T05:56:41	200	158649	10078f4b95c1242f0b61867339eb185dca9eec4b93181f962d3a4f5e70985d4e	d/1809750/0001477932-26-004649.txt
2026-12-15T10:56:41Z	2026-12-15T05:56:41	200	190050	8b74dfe552d9bd43e462c89cc2d3aad9083ce0775981e3d59bae545510845f07	d/1809750/0001477932-26-004536.txt
2026-12-15T10:56:42Z	2026-12-15T05:56:42	200	989868	1ac852f1d790b43a8a8607adc42a458fc5eba3e20fe4f813ad9ff71b89bcd830	d/1809750/000147793226005081/edbl_10q.htm
2026-12-15T10:56:42Z	2026-12-15T05:56:42	200	11685	d6980336b46b04c7a41915750720cac8cfcd442469d4ff7ecfe6f9ac9bc36228	d/726601/000072660126000024/0000726601-26-000024-index.htm
2026-12-15T10:56:42Z	2026-12-15T05:56:42	200	9900	183d6a91e74d1af6d363e0bf7ae3466522c7ed9b54c68c8fd91d7ea474661649	d/1513363/000119312526337982/0001193125-26-337982-index.htm
2026-12-15T10:56:43Z	2026-12-15T05:56:43	200	10217	82d0ff28ed663cdd656f59151eb264b31b0c22335e7db9b3345856ca86be93be	d/1920453/000119312526346851/0001193125-26-346851-index.htm
2026-12-15T10:56:44Z	2026-12-15T05:56:44	200	12784	7b01da291bce80bfe9625256e8b666c253832444c610dd29f9a328c27ca69959	d/1362988/000162828026047751/0001628280-26-047751-index.htm
2026-12-15T10:56:44Z	2026-12-15T05:56:44	200	338541	83a4c2dc60dd641ed69dbb3c2c2dec2089b41b181fc079f51be935b55c57f15b	d/1362988/0001628280-26-047770.txt
2026-12-15T10:56:45Z	2026-12-15T05:56:45	200	12344	5f860b1c33d5f0af2317244a94423d0a6dea28e248848809734da4a0bf37fef8	d/1398659/000139865926000014/0001398659-26-000014-index.htm
2026-12-15T10:56:46Z	2026-12-15T05:56:46	200	492058	859f554bef84cfacd398d43e9ee7d6d260011068b5538427bf2c59d9cd57ecf6	d/1398659/0001398659-26-000012.txt
2026-12-15T10:56:46Z	2026-12-15T05:56:46	200	1971454	ceec37ada8ce8d59ef561643e85e4210c3b41a8e2790ea82802670748f36df40	d/1398659/000139865926000014/g-20260630.htm
2026-12-15T10:56:47Z	2026-12-15T05:56:47	200	10126	fa52574f88b4660170c974a3ab87396d5d6b89fa6dd3d199f4d22691613e8ffa	d/1579733/000119312526336753/0001193125-26-336753-index.htm
2026-12-15T10:56:47Z	2026-12-15T05:56:47	200	877636	15752926cb4301695d26fd0879d65df95c032c3a71fd846af62b5e81a8be3437	d/1579733/0001193125-26-336692.txt
2026-12-15T10:56:48Z	2026-12-15T05:56:48	200	3573914	f1585671a3de5af921844c708aaeeb15e68c36213db0d86b385967f89adbf165	d/1579733/000119312526336753/vitl-20260628.htm
2026-12-15T10:56:49Z	2026-12-15T05:56:49	200	10053	f96fda63252f0201a1974c731cfa619e19b0dee7c5cec7406d29c70719254032	d/2056611/000119312526381969/0001193125-26-381969-index.htm
2026-12-15T10:56:50Z	2026-12-15T05:56:50	200	409927	4062f832240bbc10118fcbf6f9d3d5f8e5c3ac1580513ea2d120e12b8a5ce3c1	d/2056611/0001193125-26-381912.txt
2026-12-15T10:56:53Z	2026-12-15T05:56:53	200	3123981	af3940da88a91718595d7cbca10ac86d3975d67cf498f1eda137e5346619b1a6	d/2056611/000119312526381969/ltgo-20260630.htm
2026-12-15T10:56:53Z	2026-12-15T05:56:53	200	14798	e6960af5e63feb8de7d2b9245d1d5182bbcc79d9e99a578f4b37eb6a479e082a	d/1828588/000110465926092675/0001104659-26-092675-index.htm
2026-12-15T10:56:54Z	2026-12-15T05:56:54	200	11509	f2fddf12e823144ab10bccc682373223b70b4111809442d545eddddab94d84eb	d/59558/000005955826000060/0000059558-26-000060-index.htm
2026-12-15T10:56:54Z	2026-12-15T05:56:54	200	12787	9b6e7663c688cbd7aafc3c868fd5397245f64376c3ef517bd44e77ec403384d7	d/1888886/000110465926092057/0001104659-26-092057-index.htm
2026-12-15T10:56:54Z	2026-12-15T05:56:54	200	357443	d0dc45f1e2a8f116f947a4a8c03652a5624a94aa187e9ea487491491d702c092	d/1888886/0001104659-26-092017.txt
2026-12-15T10:56:55Z	2026-12-15T05:56:55	200	2145380	7faef4319a8cfe5459b971b350872992a8ba5f1103a29f501d124e4539cefdfc	d/1888886/000110465926092057/gpcr-20260630x10q.htm
2026-12-15T10:56:55Z	2026-12-15T05:56:55	200	10794	24ef1c65f6bb7e47e352185bc736c66deec578336c523c42c4a9b66025dc7652	d/1646188/000119312526349288/0001193125-26-349288-index.htm
2026-12-15T10:56:56Z	2026-12-15T05:56:56	200	16640717	37eac3e83fa618f6292612acc6096eac9586b5753f8e0f9972204f314eef2c29	d/1646188/0001193125-26-347973.txt
2026-12-15T10:56:58Z	2026-12-15T05:56:58	200	222791	8d399cb8d6acd5aa300304a3ee146ae3c1d01347ee126c5891b9f205ec8b685e	d/1646188/0001193125-26-341399.txt
2026-12-15T10:56:58Z	2026-12-15T05:56:58	200	474686	9b093f13a2011ea40ec34e30c6aa4ea87ab36fd342956264b8c5f362608001d8	d/1646188/0001193125-26-340352.txt
2026-12-15T10:56:59Z	2026-12-15T05:56:59	200	210946	82f5281de5e2b8a3f4dceb04f476bc0eb662246ca5d85a476e8a88910647fb6d	d/1646188/0001213900-26-081490.txt
2026-12-15T10:57:00Z	2026-12-15T05:57:00	200	5204854	ebedce64213ee03b9b3b55d501a7cf89a69fc20ed782bf526b9a1031e0208db6	d/1646188/000119312526349288/onds-20260630.htm
2026-12-15T10:57:00Z	2026-12-15T05:57:00	200	12020	330fcc3b7af901ac0d06c1ddd864b8002f067df9ec7b82902da3928cf83dc39c	d/1792789/000179278926000050/0001792789-26-000050-index.htm
2026-12-15T10:57:01Z	2026-12-15T05:57:01	200	2193883	d1ab7879c0091ebfa5e3fd3607c6bf3a14b4e4d59ccbc4cbe845578475036479	d/1792789/0001792789-26-000048.txt
2026-12-15T10:57:02Z	2026-12-15T05:57:02	200	2206977	8487c3713b692097979f7b83444fbed522b65d00160370902cc458288d36920f	d/1792789/000179278926000050/dash-20260630.htm
2026-12-15T10:57:02Z	2026-12-15T05:57:02	200	13850	eea9b3db0fb4cfbeec53bcdc2f5b62793f9206cecb381d3a28cb14f8d10eb9b4	d/100493/000010049326000058/0000100493-26-000058-index.htm
2026-12-15T10:57:03Z	2026-12-15T05:57:03	200	999392	f33b0bff99ae54f15a3a9cb9eedd18466b74c690ee4c4e2781c32f9a7c0d4d51	d/100493/0000100493-26-000057.txt
2026-12-15T10:57:03Z	2026-12-15T05:57:03	200	2355102	344934146b91b87a7a6661c3174c266b8d7b224a6c69641231bd62cad3ed9935	d/100493/000010049326000058/tsn-20260627.htm
2026-12-15T10:57:04Z	2026-12-15T05:57:04	200	31553	d4c98a37eb9641a28f83b4311afc2d1cc703b66b76de78aacbad1a428f3c325d	d/1416876/000149315226037843/0001493152-26-037843-index.htm
2026-12-15T10:57:04Z	2026-12-15T05:57:04	200	1589477	696aae989cfbfb20bcb8701854cdba8b0a4766ddff8595963dda2d570a0eb616	d/1416876/0001493152-26-035045.txt
2026-12-15T10:57:04Z	2026-12-15T05:57:04	200	11801	2c8c9f729f5eb1b7990f846e932b68c009691cf4a38bc90d2d5543df8472400d	d/1560327/000156032726000044/0001560327-26-000044-index.htm
2026-12-15T10:57:05Z	2026-12-15T05:57:05	200	653324	e8f080fbee61fa4edc6d42030e3728fe0b9ecea3b985878e0a0d6f4788260644	d/1560327/0001560327-26-000043.txt
2026-12-15T10:57:06Z	2026-12-15T05:57:06	200	1836476	69116a03090ec2d07e943fc72d53038891eed09d8e8baa692903de5acfd6ab58	d/1560327/000156032726000044/rp-20260630.htm
2026-12-15T10:57:07Z	2026-12-15T05:57:07	200	11930	729a7f6db86e86011b7b20e6454cd0f402e6c930adfc223f32fc692338262ff1	d/1587732/000158773226000035/0001587732-26-000035-index.htm
2026-12-15T10:57:07Z	2026-12-15T05:57:07	200	591231	16ea7258c3bc1cae9fe51a51e3b1d3e95850bacaa2c085d2f30b44c909f4bd7d	d/1587732/0001587732-26-000033.txt
2026-12-15T10:57:07Z	2026-12-15T05:57:07	200	289496	ddee4a59ddf2139b10541d8f103753ddb5f410c39ee921a031190f0203dec5ad	d/1587732/0001193125-26-332771.txt
2026-12-15T10:57:08Z	2026-12-15T05:57:08	200	1386501	38d4b21ddc959deeeb352788a99a8ef51b585d3a8481f0ac2f07c91ee61ef597	d/1587732/000158773226000035/ogs-20260630.htm
2026-12-15T10:57:08Z	2026-12-15T05:57:08	200	12298	15be0fabe48ecb0dc610643a5291b2378b8cdbebac9a4d977f5205f596c6c0d6	d/77476/000007747626000048/0000077476-26-000048-index.htm
2026-12-15T10:57:09Z	2026-12-15T05:57:09	200	1533256	24ff26c6d4698e7ff0daf67a4890454dc9bcc5c5497b00da0f3a4ea457bed46f	d/77476/0000077476-26-000050.txt
2026-12-15T10:57:09Z	2026-12-15T05:57:09	200	305872	5395f9521e268a8047deb5a331f6db912783265cb0b95424931545780d3f972e	d/77476/0000077476-26-000042.txt
2026-12-15T10:57:10Z	2026-12-15T05:57:10	200	18725	a541f4bd97a9a3add47265f4a1b319ab0a4aef4a7f83724c5841c79dc7900ac2	d/1280776/000128077626000018/0001280776-26-000018-index.htm
2026-12-15T10:57:10Z	2026-12-15T05:57:10	200	381263	6b9c4e7441963cda6814f7a06f9170921a15b339d13794bae4f5960498e4ed84	d/1280776/0001193805-26-001071.txt
2026-12-15T10:57:13Z	2026-12-15T05:57:13	200	11950	d285b57f95b4afbf7879113014fc2a96cfd52cfc13960b80e73514c23a49d871	d/1877939/000187793926000070/0001877939-26-000070-index.htm
2026-12-15T10:57:13Z	2026-12-15T05:57:13	200	186654	cfa4e7a6855cf97a042ee8271b9a4733b942903d6f4c1ec84eb315f0909356b9	d/1877939/0001877939-26-000065.txt
2026-12-15T10:57:14Z	2026-12-15T05:57:14	200	11511	c3c01475a4453b61de754403563e687805d493f66e826ecdb43213eeb325ce02	d/1562151/000162828026054306/0001628280-26-054306-index.htm
2026-12-15T10:57:14Z	2026-12-15T05:57:14	200	134895	0d106220d8133a62103a85358d4750d1b1d008e7bd36df77ec47f6f2b704dc88	d/1562151/0001628280-26-050043.txt
2026-12-15T10:57:14Z	2026-12-15T05:57:14	200	11425	925de2b519fb23a9fae5f271ecf3895e85078b57d934422e6fd1e24199891ac3	d/102109/000110465926097233/0001104659-26-097233-index.htm
2026-12-15T10:57:15Z	2026-12-15T05:57:15	200	207732	b7e54fba18567caad0915dc70c9ef44cf0b557bdbca6d937d7181619c18d421c	d/102109/0001104659-26-092769.txt
2026-12-15T10:57:15Z	2026-12-15T05:57:15	200	207158	1170b317fce2f306c5944f5c4dc0aa14c531119589018c79b9cf0a3858f2b953	d/102109/0001104659-26-089251.txt
2026-12-15T10:57:18Z	2026-12-15T05:57:18	200	12588	a4117c80d9d205d9231dd07dae01a16f4b3eeac901458af3930b9592a5d6ad49	d/1022408/000114036126031274/0001140361-26-031274-index.htm
2026-12-15T10:57:18Z	2026-12-15T05:57:18	200	348559	096a3df0272da7f3ee4f38644d724d3dde817e476e4684155f9436d7a26e41bf	d/1022408/0001140361-26-031282.txt
2026-12-15T10:57:19Z	2026-12-15T05:57:19	200	12692	9d35573ea8069e7f6078eb7ff0fb7a02cbd452ae7a0b57ecd50cbc5bbac7dbbb	d/891166/000089116626000088/0000891166-26-000088-index.htm
2026-12-15T10:57:19Z	2026-12-15T05:57:19	200	10360	df0307c26f885cee566e5014d53cc3b93d0146372a881833921c21f8d81ce4e3	d/1042893/000119312526332959/0001193125-26-332959-index.htm
2026-12-15T10:57:20Z	2026-12-15T05:57:20	200	1114149	ebdecaf688bb6f5a0e59144e6fb7c47e8c5fccdbdd96024a04b32427215aaa1f	d/1042893/0001193125-26-330695.txt
2026-12-15T10:57:20Z	2026-12-15T05:57:20	200	2670142	900320302c2a941e002ef60d88bcf56ed7998be70b81901767283f8de7c647b8	d/1042893/000119312526332959/invx-20260630.htm
2026-12-15T10:57:21Z	2026-12-15T05:57:21	200	13553	e03670011ff13ab29567a193e99f39072f100eea7d75655c6c48e6360183b120	d/1688568/000168856826000090/0001688568-26-000090-index.htm
2026-12-15T10:57:21Z	2026-12-15T05:57:21	200	746185	73986493b78ea36bdff2149c0a3166b15d2ec95ac8df30a5961d946a4c8d2e1c	d/1688568/0001688568-26-000089.txt
2026-12-15T10:57:22Z	2026-12-15T05:57:22	200	1935454	11d69c244084fd960ec7d49bede80bc0e6794ab65c7fc4eca93e5b15e10fa06a	d/1688568/000168856826000090/dxc-20260930.htm
2026-12-15T10:57:22Z	2026-12-15T05:57:22	200	15788	e913866227a25f9e4bbe7fb4c5450def2a0595039c1bf9eda4451d7bc20b1c74	d/1000753/000100075326000104/0001000753-26-000104-index.htm
2026-12-15T10:57:23Z	2026-12-15T05:57:23	200	808843	2a6b775d5cb545eff90f289e5c43002bd8bf313344c4b3b6ea11223408075ec1	d/1000753/0001000753-26-000101.txt
2026-12-15T10:57:23Z	2026-12-15T05:57:23	200	1043743	10d36bd3469cb543025a07d078afc157e16f1249874e464450985268321fdd06	d/1000753/000100075326000104/nsp-20260930.htm
2026-12-15T10:57:24Z	2026-12-15T05:57:24	200	18133	46899711ae21b5e340ca1b97cb9deb49eff4b6738763e0cbbc6d135959fcef01	d/723125/000072312526000023/0000723125-26-000023-index.htm
2026-12-15T10:57:24Z	2026-12-15T05:57:24	200	557418	9d6621c132cf07d265415c028314533392aee92b9d7528ec9a24475ff17bbf30	d/723125/0000723125-26-000018.txt
2026-12-15T10:57:25Z	2026-12-15T05:57:25	200	2062348	468851aad665e76ecd62374977caf8c6ea2781e07e4fc2d78cb9988f7f97c420	d/723125/000072312526000023/mu-20260903.htm
2026-12-15T10:57:25Z	2026-12-15T05:57:25	200	12346	70962bdc65e88218de44f4f83db637c83f414cbdbdfefce1f5f1da6891ccefe4	d/886163/000088616326000044/0000886163-26-000044-index.htm
2026-12-15T10:57:25Z	2026-12-15T05:57:25	200	427617	23098a1114b736651232d194414c580a2315c370737c9e391ceb4781108f7ecc	d/886163/0000886163-26-000041.txt
2026-12-15T10:57:27Z	2026-12-15T05:57:27	200	1663212	0759e3312716c88c0f44a7f4d9e2e7d6870dacd03d4d771a7cb4f3292a906233	d/886163/000088616326000044/lgnd-20260630.htm
2026-12-15T10:57:28Z	2026-12-15T05:57:28	200	11807	d416a34e7160b41d5e53e2b1d55f5f601c03ffd05b35fc3cbc64f5ec74955cb3	d/1925531/000192553126000014/0001925531-26-000014-index.htm
2026-12-15T10:57:28Z	2026-12-15T05:57:28	200	12031	af5646908607da1b71dadf4ca64f51257dae632d0f6aacd25a202e59e72e70d3	d/17843/000001784326000045/0000017843-26-000045-index.htm
2026-12-15T10:57:29Z	2026-12-15T05:57:29	200	444206	16b6999a421e797a83961fd9eec40395175102bb63cb7440d2a5c66921080d55	d/17843/0000017843-26-000049.txt
2026-12-15T10:57:30Z	2026-12-15T05:57:30	200	2563241	27245163adb336526df6d690d9ec049fc184a77da1a9583d052bee9818840330	d/17843/0000017843-26-000047.txt
2026-12-15T10:57:31Z	2026-12-15T05:57:31	200	290593	7e41094a8f55c8f54a9a2c9825747226fedf0d5f712f914e4cfb77d80503640a	d/17843/0000017843-26-000040.txt
2026-12-15T10:57:34Z	2026-12-15T05:57:34	200	142474	85e9a5f735c3e36162f422860c6fbe9e930d6fb085395cd812e9e5d043042088	d/17843/0001193125-26-417980.txt
2026-12-15T10:57:37Z	2026-12-15T05:57:37	200	12686	ab00c082b293ae74aee0d7b83b632f5e3ad107be73738492b830b1935f4e2c12	d/1651308/000162828026052878/0001628280-26-052878-index.htm
2026-12-15T10:57:37Z	2026-12-15T05:57:37	200	2505415	1edcb6ed482b12947e1ef4d48bf6bf03a867a36bdbb075545c08d6ec0c150477	d/1651308/0001628280-26-052877.txt
2026-12-15T10:57:38Z	2026-12-15T05:57:38	200	2463160	07fd7fb25e0859d1101b4cd5eba4fd3d95d911e6fafda7683e1a37263dde2f05	d/1651308/000162828026052878/bgne-20260630.htm
2026-12-15T10:57:39Z	2026-12-15T05:57:39	200	11841	62a821a2797167812df7e4edeca87abe625512a7854bc048c198393042d8f41f	d/1311370/000131137026000022/0001311370-26-000022-index.htm
2026-12-15T10:57:39Z	2026-12-15T05:57:39	200	12385	18669bbcf9d1ffd3a577690b864632fca513091c2a1c2c5bca51fcca9582bbd7	d/1819438/000181943826000074/0001819438-26-000074-index.htm
2026-12-15T10:57:40Z	2026-12-15T05:57:40	200	391988	e5d6df65a692580d3d00830cbe88271b13b48d86daca9e3aa929223e24a6fc2a	d/1819438/0001819438-26-000072.txt
2026-12-15T10:57:40Z	2026-12-15T05:57:40	200	173669	70a034ff97c1cc987925a7f1a475725290afc93ac4b24e157574194aff550978	d/1819438/0001819438-26-000067.txt
2026-12-15T10:57:41Z	2026-12-15T05:57:41	200	1400084	bc59d0773a81adf9ae834a6c9280e376b49902e7246f61d411f7a04e9ddd652b	d/1819438/000181943826000074/ghw-20260630.htm
2026-12-15T10:57:41Z	2026-12-15T05:57:41	200	13806	8d57eb53a24b5cd5a958ea03d02adf25a990d562bfbc72cb6e686d33f9a78d75	d/1527469/000152746926000056/0001527469-26-000056-index.htm
2026-12-15T10:57:42Z	2026-12-15T05:57:42	200	12495	989fd5db01d15f31f16125989ad9eb82f9c1f8a82e857edf34b9394bf03d8b83	d/54187/000120677426000572/0001206774-26-000572-index.htm
2026-12-15T10:57:42Z	2026-12-15T05:57:42	200	44666	99a27741f52be3ba5a200c0228ecc0af8539f2aa44a06485c06276857690d911	d/802481/000080248126000081/0000802481-26-000081-index.htm
2026-12-15T10:57:42Z	2026-12-15T05:57:42	200	6124529	1f35615944eb668c17d7154b7c5a532c11016adc96993be75a0bb4afc0cb830f	d/802481/0000802481-26-000078.txt
2026-12-15T10:57:44Z	2026-12-15T05:57:44	200	4202183	bf7150c35c21b38370f7e17a93d96415ba14809f19365dcef02d0b6a02c50e28	d/802481/0000802481-26-000077.txt
2026-12-15T10:57:45Z	2026-12-15T05:57:45	200	496136	2894ab3cb649a69e6ef94b18cf07060aba5edc10fae6a811f4163be6a1c0ad0d	d/802481/0000802481-26-000070.txt
2026-12-15T10:57:45Z	2026-12-15T05:57:45	200	2206608	213443462f1484e469038cbb54d1ffcc4abafde131b434caa26e8dafbab86299	d/802481/000080248126000081/ppc-20260927.htm
2026-12-15T10:57:46Z	2026-12-15T05:57:46	200	10681	86b55474690dc5c3779d3cb810b040b18e078dffd7f0dbe0d890f4bd0f00d3e0	d/1024795/000119312526344521/0001193125-26-344521-index.htm
2026-12-15T10:57:46Z	2026-12-15T05:57:46	200	2299282	414398191c8b92c69283ab89bea1cc995464a1a8e4ceba1a3272527bafbf66fe	d/1024795/0001193125-26-342609.txt
2026-12-15T10:57:56Z	2026-12-15T05:57:56	200	3587449	ad6aeaaf6bbedeee9af148d7d489c85c40ccfb598fb0120fed86057de1f3df23	d/1024795/000119312526344521/hlio-20260704.htm
2026-12-15T10:57:57Z	2026-12-15T05:57:57	200	11527	a73c20fb136a57fe04f11f538d4f56d22319cedbd8f5764b3f960123eaf9fc38	d/909724/000114036126032236/0001140361-26-032236-index.htm
2026-12-15T10:57:57Z	2026-12-15T05:57:57	200	375273	4575e04678ffd70c31b3bf654aed888533d073c2763bef985d4fde867466e811	d/909724/0001140361-26-032240.txt
2026-12-15T10:57:58Z	2026-12-15T05:57:58	200	9966	0075de2a3c50e0b8589a364670586ca56dcd82377f2e444ab580c42d08c953d2	d/2027317/000119312526322100/0001193125-26-322100-index.htm
2026-12-15T10:57:59Z	2026-12-15T05:57:59	200	10907	8089344047d9833032dfbfbff18fb97f1d9c9a991c9d8a9781ea080bd693bbdb	d/1991792/000119312526336918/0001193125-26-336918-index.htm
2026-12-15T10:58:00Z	2026-12-15T05:58:00	200	564245	e28cddce93419cba4097f22fd81ec9b9e01b9c64a9b9f327bf20607149885dcd	d/1991792/0001193125-26-336886.txt
2026-12-15T10:58:00Z	2026-12-15T05:58:00	200	1958409	b26eb2126ba934a0c8fb7aca5087a51af6ff5aabf2e74c806b2c5c75047bcff4	d/1991792/000119312526336918/ck0001991792-20260630.htm
2026-12-15T10:58:01Z	2026-12-15T05:58:01	200	10013	b5e7b9cec7fdac17b9aaacfd48530b1d46bc33dec4b8fb8eb3a6483830d38ccb	d/1108109/000119312526437869/0001193125-26-437869-index.htm
2026-12-15T10:58:02Z	2026-12-15T05:58:02	200	2023991	11424a57e109c63eac6b7d6b36821aeb5c3e35e0778a5da000983e2ec84f72b4	d/1108109/0001193125-26-436229.txt
2026-12-15T10:58:02Z	2026-12-15T05:58:02	200	3567302	2a98a1790270b1d1c416641a24f5559cd8ce7817da5c9c349c7b8778c4b16cac	d/1108109/000119312526437869/cyh-20260930.htm
2026-12-15T10:58:03Z	2026-12-15T05:58:03	200	11479	bc8a314f457a8f5ca2c541b5ada3d7fd6b1c7e70099a0cd8b9f0824cff8d5465	d/880266/000088026626000077/0000880266-26-000077-index.htm
2026-12-15T10:58:03Z	2026-12-15T05:58:03	200	676420	3cc4c29942932dfd813dd0360472f56df458dfb0cdb6741592b223a85804c227	d/880266/0000880266-26-000075.txt
2026-12-15T10:58:05Z	2026-12-15T05:58:05	200	2157846	73e7b1bbb4abb01187b49996c230859cdd9e1186e0dde4b69e2e6db1f04e9406	d/880266/000088026626000077/agco-20260930.htm
2026-12-15T10:58:06Z	2026-12-15T05:58:06	200	12012	49f70016c9287cdfbb3fccec5e51ae2bea7155db684552b2b8a15408ce221f86	d/908311/000090831126000098/0000908311-26-000098-index.htm
2026-12-15T10:58:06Z	2026-12-15T05:58:06	200	11867	6e65f3eb942778f23a99fe482d4aa94e582d5117ab58fff6b2417951a5ad0c1b	d/76267/000143774926023883/0001437749-26-023883-index.htm
2026-12-15T10:58:06Z	2026-12-15T05:58:06	200	429887	fced89140cc22ad2930007bd8386d19015847fefcc571763a08e43d0ce43e165	d/76267/0001437749-26-023877.txt
2026-12-15T10:58:07Z	2026-12-15T05:58:07	200	158786	d038efb9f0ddebed49b3bf8953b4afe80d034b4bbd7b1ba3ea77454f283f31e7	d/76267/0001437749-26-023215.txt
2026-12-15T10:58:08Z	2026-12-15T05:58:08	200	783505	0a013e532b1ded31cc8c1a606db4dc58e515a8f693cfe0ca7744dec142b965a5	d/76267/000143774926023883/pke20260708_10q.htm
2026-12-15T10:58:09Z	2026-12-15T05:58:09	200	11688	5b42849d0fdd13af05a5a2ce503c45da8062db7c8b55a1194b3016f13209658b	d/1590560/000110465926087815/0001104659-26-087815-index.htm
2026-12-15T10:58:09Z	2026-12-15T05:58:09	200	311035	78bf40f81cdcf040f0cb4776461b8fc1479257e205e53e86aecfbd838c2782ad	d/1590560/0001104659-26-087808.txt
2026-12-15T10:58:11Z	2026-12-15T05:58:11	200	1976832	6d9a487748214c18a8c4534caaeffa0f1fcd50a963e4f0b2d7b5ba35689ae232	d/1590560/000110465926087815/qure-20260630x10q.htm
2026-12-15T10:58:12Z	2026-12-15T05:58:12	200	10955	7bf97460019ee84690037bf1f3b39b34785f31a84a939d0d135f4669aad5e163	d/1171326/000121390026089166/0001213900-26-089166-index.htm
2026-12-15T10:58:12Z	2026-12-15T05:58:12	200	215487	f9428ac2bd6760a50caf80bfcb10cebba05c4d1e8457a1f07ddc7a207054ff64	d/1171326/0001213900-26-089175.txt
2026-12-15T10:58:13Z	2026-12-15T05:58:13	200	11175	776933e1eab7de633d9b2a04fe1cb42f1b93739c4eda579b63c9049233903ade	d/1846235/000121390026086723/0001213900-26-086723-index.htm
2026-12-15T10:58:13Z	2026-12-15T05:58:13	200	252063	a476a841b2cb54a1962c481b02ccd4ad852cdedbb3af963767a03d59454dbf6d	d/1846235/0001213900-26-081555.txt
2026-12-15T10:58:14Z	2026-12-15T05:58:14	200	11708	a0632cded1a2fa543c07c688e06550316e844cd27756c6ab135a68e91f20e29c	d/1287750/000162828026050307/0001628280-26-050307-index.htm
2026-12-15T10:58:14Z	2026-12-15T05:58:14	200	11562	0197dc8bac4cc3ff6af8760ce7cb7e1ee0351257eebb82cd973afe546a4c57de	d/1726173/000162828026054841/0001628280-26-054841-index.htm
2026-12-15T10:58:15Z	2026-12-15T05:58:15	200	228936	dff413917ed3452486f2717825647ed73024478c5c43b7617685d92d49a9479b	d/1726173/0001628280-26-054846.txt
2026-12-15T10:58:15Z	2026-12-15T05:58:15	200	11854	fc19e8c18a96be193828b8513db05de0c16092422cd1dfc1bc9cff7ff5becf77	d/1692063/000169206326000039/0001692063-26-000039-index.htm
2026-12-15T10:58:15Z	2026-12-15T05:58:15	200	636733	f73916d81b0209147b2408aa2aea13039763e0c355c194a789da39a53ea79e81	d/1692063/0001692063-26-000037.txt
2026-12-15T10:58:16Z	2026-12-15T05:58:16	200	368051	6ec19984444687b37d8434dc6338e596347afc29d5afe41c089b3f132c1d63b1	d/1692063/0001692063-26-000031.txt
2026-12-15T10:58:16Z	2026-12-15T05:58:16	200	1379790	a4601902475d79a3a0204e8c0bab4ff11583d84ad490e5efdfb82a74634a4762	d/1692063/000169206326000039/sndr-20260630.htm
2026-12-15T10:58:17Z	2026-12-15T05:58:17	200	11917	b361351450a8a06e53650862e0e17df30d047c3674fcc780d0438bd48826739b	d/1751008/000175100826000059/0001751008-26-000059-index.htm
2026-12-15T10:58:17Z	2026-12-15T05:58:17	200	384312	0c2816fc04f02c4cab024e35cbcc47ff9b7c3ba8f774fde07fff16fed4acd6ed	d/1751008/0001751008-26-000057.txt
2026-12-15T10:58:17Z	2026-12-15T05:58:17	200	1334929	b1366572f05a337543761c0132e41b7e7ee12f5c881df57f8836cda74969d220	d/1751008/000175100826000059/app-20260630.htm
2026-12-15T10:58:18Z	2026-12-15T05:58:18	200	11899	3666c7560f0e0c1fe2163668368095640ffc15cf36875717d33b82397ca525d9	d/1674335/000167433526000123/0001674335-26-000123-index.htm
2026-12-15T10:58:18Z	2026-12-15T05:58:18	200	710154	cf38fc26ca9c0d51b1b07dc0b668677e8e420ff5fadc29222af4b585e8ad33f9	d/1674335/0001674335-26-000119.txt
2026-12-15T10:58:19Z	2026-12-15T05:58:19	200	2083348	d1081bb76b62206d26b2cae5767ce9ced612038d033b4d69703ef25e6624c976	d/1674335/000167433526000123/jeld-20260627.htm
2026-12-15T10:58:19Z	2026-12-15T05:58:19	200	11823	d0fd1d220b6d627dc370b6fd4a0ca26b09478e908dd073fd784e8d7c20e8f5e6	d/37785/000003778526000142/0000037785-26-000142-index.htm
2026-12-15T10:58:20Z	2026-12-15T05:58:20	200	678617	7949bd84a637e222ea8cfa566bba3dc7c6818687b0806230677490c6b4283f76	d/37785/0000037785-26-000139.txt
2026-12-15T10:58:20Z	2026-12-15T05:58:20	200	2171657	f0703b88ed0caa95e07a947f234d19773766feb95d9df8794a9706aece6edbb9	d/37785/000003778526000142/fmc-20260630.htm
2026-12-15T10:58:21Z	2026-12-15T05:58:21	200	20342	9e015b43c0fc8abcaef81b2507c2f375d1255e474a7b5058b0fd2d77537e85af	d/1748790/000174879026000022/0001748790-26-000022-index.htm
2026-12-15T10:58:21Z	2026-12-15T05:58:21	200	283502	5403f2fd71b9a579307eb3c84e32c142126ecd1b88c15ce3b971421daf8142cb	d/1748790/0001104659-26-096303.txt
2026-12-15T10:58:21Z	2026-12-15T05:58:21	200	945409	ccc9d881358001ef5ab69efc3c7f217d4a2c6793ae2b446d7090eb4054982135	d/1748790/0001748790-26-000020.txt
2026-12-15T10:58:22Z	2026-12-15T05:58:22	200	3432895	0d1eb4455fc796ea518293e0a027b46a185fa03e9591b44e13a2b0f0c76bfb19	d/1748790/000174879026000022/amcr-20260630.htm
2026-12-15T10:58:22Z	2026-12-15T05:58:22	200	12491	ca1735669e70c85ed37a4ca4cc57899465dd832336f07ced8286c85359c6e29a	d/1937653/000193765326000047/0001937653-26-000047-index.htm
2026-12-15T10:58:23Z	2026-12-15T05:58:23	200	335646	1d41d032e5bccda8f07100cb387450f33492b3f5a6e2ab7032fe3bb63f996923	d/1937653/0001937653-26-000046.txt
2026-12-15T10:58:23Z	2026-12-15T05:58:23	200	1792392	2721e8849b7b95f29331f57ca67300132098528c8aff39a353cc6a72cf7560b4	d/1937653/000193765326000047/zyme-20260630.htm
2026-12-15T10:58:23Z	2026-12-15T05:58:23	200	16362	ac0715939614fa990ce70733759d80ccf633b5801b5a9ebc40a9a01c161d862b	d/202058/000020205826000087/0000202058-26-000087-index.htm
2026-12-15T10:58:24Z	2026-12-15T05:58:24	200	3534424	06d92343cd3549da27b14d941d963124626a6707d655072ea1c94e70b93190ca	d/202058/0000202058-26-000084.txt
2026-12-15T10:58:24Z	2026-12-15T05:58:24	200	195502	421455b157eef4a5716dbce2dfca1d356990f196478f38d5d2bb88a1d6f1bfbe	d/202058/0000202058-26-000074.txt
2026-12-15T10:58:25Z	2026-12-15T05:58:25	200	1637820	c3300255faacc6ccc8220848a59ac49e6059c25c47b8b6068ba3e0b140f967fd	d/202058/000020205826000087/hrs-20261002.htm
2026-12-15T10:58:25Z	2026-12-15T05:58:25	200	11588	9751252151057c4e529b060bc1a63c548b989e522fed52d49f2830a78524f323	d/796505/000117184326005329/0001171843-26-005329-index.htm
2026-12-15T10:58:26Z	2026-12-15T05:58:26	200	378192	c68bc0e9c8373b0e041ac668398578733dfd90c6ae42ff37cf6a5ff9b7c19b04	d/796505/0001171843-26-005241.txt
2026-12-15T10:58:27Z	2026-12-15T05:58:27	200	214650	8eaffb48f87537945c0d4fba0358d64b757cec2bc4bfebaa4fd20dc506bd978a	d/796505/0001171843-26-004903.txt
2026-12-15T10:58:27Z	2026-12-15T05:58:27	200	1440012	ebca1cb3c1d1ea149471f20c9ba674cadfe1661b7fd3c42266e5639a1068eda0	d/796505/000117184326005329/clfd20260630_10q.htm
2026-12-15T10:58:28Z	2026-12-15T05:58:28	200	18119	2e4e52f6ef8fafee720cf02dbfdd7753573bb8555a7339a77c1950b27ddd3918	d/1376986/000137698626000036/0001376986-26-000036-index.htm
2026-12-15T10:58:28Z	2026-12-15T05:58:28	200	1665101	881e80deef37336b2a4bb541966fb878072ff4f9cb27de02ac50e432c033159a	d/1376986/0001376986-26-000033.txt
2026-12-15T10:58:29Z	2026-12-15T05:58:29	200	10207	9dc6caebb92f718a59fba9d2d7c589e4a11bf34d0eb346bc20fa60911e646a87	d/2028686/000119312526346866/0001193125-26-346866-index.htm
2026-12-15T10:58:29Z	2026-12-15T05:58:29	200	12270	21af5bf8aefb42b70fcd95b7328ca36b426188af3b350f2a4f3650cd090960c7	d/1323885/000132388526000035/0001323885-26-000035-index.htm
2026-12-15T10:58:29Z	2026-12-15T05:58:29	200	319827	f9e4b4ee10d8921a2a7db567bbff183325616d9fd9f51329e78d903b81f1e78a	d/1323885/0001323885-26-000032.txt
2026-12-15T10:58:31Z	2026-12-15T05:58:31	200	903448	f6666126c4c3a238943dbe295cb9653858b9e3417fba16c7fb08cecfebe4f217	d/1323885/000132388526000035/atrc-20260630.htm
2026-12-15T10:58:31Z	2026-12-15T05:58:31	200	11536	3fb40d648a18966950fe4e2140583c0632c2e43d08bc99be1ea8089baed8a084	d/1304161/000165495426008346/0001654954-26-008346-index.htm
2026-12-15T10:58:32Z	2026-12-15T05:58:32	200	133451	cdc2598a5e01f479576c0b8ffdbbef1bf0db6bda8abbef07861231fba8be033b	d/1304161/0001654954-26-008347.txt
2026-12-15T10:58:33Z	2026-12-15T05:58:33	200	12881	3cafa7ee6eceb8d70ddedc9c390857c07c3a2a1378c4c1990b8d2c54a21223e8	d/1530950/000153095026000077/0001530950-26-000077-index.htm
2026-12-15T10:58:33Z	2026-12-15T05:58:33	200	2602832	1511e290f00a87c6b06aed5731d6880cfdb47fc467ca1b2e9bbe1ed1eec2cac1	d/1530950/0001530950-26-000076.txt
2026-12-15T10:58:34Z	2026-12-15T05:58:34	200	1658935	121b383cdab315eb7ea9167fe5095cd4a8ace03be38be47d114d80edfa0f5222	d/1530950/000153095026000077/post-20260630.htm
2026-12-15T10:58:35Z	2026-12-15T05:58:35	200	12269	ffcb22a7bda11373b75324e4a1daba3e4b3003b785a06469fddfd710bd1ffae0	d/822818/000082281826000047/0000822818-26-000047-index.htm
2026-12-15T10:58:35Z	2026-12-15T05:58:35	200	584869	4e6c8a6d2173e5564b24ae51407d5ef71b6a5d98967f4fad338ee600e27c6f8c	d/822818/0000822818-26-000045.txt
2026-12-15T10:58:36Z	2026-12-15T05:58:36	200	1737737	f8875010517fd73ef68fd63d341e80acc9ebc4683942b97d4e0c83fc75418227	d/822818/000082281826000047/clh-20260930.htm
2026-12-15T10:58:37Z	2026-12-15T05:58:37	200	11596	484e743b7296f8f4fbf264c1c2d0a02cb6b8f47fd1cec89023acaf21f759910c	d/887359/000162828026050836/0001628280-26-050836-index.htm
2026-12-15T10:58:37Z	2026-12-15T05:58:37	200	392875	c65706d035370adf939870ad7aa0213f674615a2701bae22d16adf673dc25fcc	d/887359/0001628280-26-050815.txt
2026-12-15T10:58:38Z	2026-12-15T05:58:38	200	1063104	3ab0bc0a081b93a167ea3fefcfffd82554731b644a25834b74b72d90f59810fb	d/887359/000162828026050836/vcel-20260630.htm
2026-12-15T10:58:38Z	2026-12-15T05:58:38	200	12315	85c6bdc508c60abaf4e6c0549c6cf374eabe653e00b5ef9565c0b515b819601c	d/85535/000008553526000041/0000085535-26-000041-index.htm
2026-12-15T10:58:39Z	2026-12-15T05:58:39	200	12396	5dea12de604212b60fc7f002b56276c14ffae6fbcb9034b8b58ed2abcb0733dc	d/2028707/000162828026056882/0001628280-26-056882-index.htm
2026-12-15T10:58:39Z	2026-12-15T05:58:39	200	325782	3ce68dd56144771d08ed461b3da1f3169ff4303aea701a9d8b37083e03ddf84f	d/2028707/0001628280-26-056712.txt
2026-12-15T10:58:42Z	2026-12-15T05:58:42	200	1598980	8e01a6e174568e50d95c98923139c046072c8699be48250ef89f90f1c6583e63	d/2028707/000162828026056882/mrln-20260630.htm
2026-12-15T10:58:43Z	2026-12-15T05:58:43	200	11912	785a2b48a36946e2c4fd29a501da3ca933512c9edc090739d456a5ef23eec45f	d/1690680/000162828026054877/0001628280-26-054877-index.htm
2026-12-15T10:58:43Z	2026-12-15T05:58:43	200	11159	ca2efb39bcb8b3a49e98e7c03340417c329f683cf5987f7e46e703d853aa6a46	d/1849056/000162828026054571/0001628280-26-054571-index.htm
2026-12-15T10:58:44Z	2026-12-15T05:58:44	200	151790	a178ce07cde5de8b52e20b4d7a86daf3d04ca3f1cd0867f142335cea5c82d6bd	d/1849056/0001849056-26-000039.txt
2026-12-15T10:58:44Z	2026-12-15T05:58:44	200	11754	1f3e3a716a1a5131d82abf1fa2a734d284ca9c6ba94aca855c6997df6b702a2e	d/1567892/000162828026055614/0001628280-26-055614-index.htm
2026-12-15T10:58:44Z	2026-12-15T05:58:44	200	532131	0fb8fc389a2a3b0881f5b655d4ca28951a29ccd72bda60f7f9af6b808453d1f5	d/1567892/0001628280-26-055477.txt
2026-12-15T10:58:45Z	2026-12-15T05:58:45	200	187557	c737bbce09f258528117f1e1c4619cbd8b9c86b478eddb4013c6d50d225346c6	d/1567892/0001104659-26-089655.txt
2026-12-15T10:58:45Z	2026-12-15T05:58:45	200	1198878	296a1c9ea8603272d70b59e5857440e160d7ca289764a0b7a5d60405432fbc42	d/1567892/000162828026055614/mnk-20260630.htm
2026-12-15T10:58:46Z	2026-12-15T05:58:46	200	12341	cc0b38e823e4c9178efdf4171ffe8032dc07c4775d00cd7cbf6c8cc647971764	d/893538/000089353826000121/0000893538-26-000121-index.htm
2026-12-15T10:58:46Z	2026-12-15T05:58:46	200	1022043	84875bb71a5a5c0a5be366e9a1ce09ecc806c4c35647dab65bf06888a9f65235	d/893538/0000893538-26-000119.txt
2026-12-15T10:58:47Z	2026-12-15T05:58:47	200	150591	3acf1c97170e0aee49be1e64119f95eb0be26f2aa2b42e8011d175904adb382a	d/893538/0000893538-26-000104.txt
2026-12-15T10:58:47Z	2026-12-15T05:58:47	200	1918775	acd5bf934ff433407e17473580d1e703fd71a4d077723533ba48d5cca8ad8836	d/893538/000089353826000121/sm-20260630.htm
2026-12-15T10:58:48Z	2026-12-15T05:58:48	200	11503	91a0511f43ded0c337cbcf3c5d4598763f47b6e2c7669eb869c06033e6c01ed3	d/846617/000084661726000043/0000846617-26-000043-index.htm
2026-12-15T10:58:48Z	2026-12-15T05:58:48	200	12002	f87e1762f9b94c7f7bcb6a3f801dded83eab4c38a122be09b117dc8fd01d5569	d/1428336/000142833626000041/0001428336-26-000041-index.htm
2026-12-15T10:58:49Z	2026-12-15T05:58:49	200	551497	ed547872e15f57d7479c8c0e8fd285ec07f6b24e3037c85fc07d90f4db43d6e2	d/1428336/0001428336-26-000040.txt
2026-12-15T10:58:49Z	2026-12-15T05:58:49	200	1134731	e89fdc41236c6686bf046d8382e12450e8fa22cad71114eb72b7247cfd03e01d	d/1428336/000142833626000041/hqy-20260731.htm
2026-12-15T10:58:49Z	2026-12-15T05:58:49	200	12140	154aab17c9a3398a751bb2b5bdfe0693558bf5ebda16139162fdb29a44d43808	d/1275477/000143774926026516/0001437749-26-026516-index.htm
2026-12-15T10:58:50Z	2026-12-15T05:58:50	200	10242	299a25de3bd2e4a22229dcca310bc49ce4c1393e83f633073dc6c9d75060943d	d/1794776/000119312526333791/0001193125-26-333791-index.htm
2026-12-15T10:58:50Z	2026-12-15T05:58:50	200	14481	b327a713c19513faa00e7cfc07a0f12b7e482c83f10895913a1f2b19116e2a06	d/1158172/000115817226000069/0001158172-26-000069-index.htm
2026-12-15T10:58:50Z	2026-12-15T05:58:50	200	487204	901612d4f3cec479ed0133b208a6ddd0e7628debe9ac774ab0780cb5c869dafc	d/1158172/0001158172-26-000065.txt
2026-12-15T10:58:52Z	2026-12-15T05:58:52	200	634537	ba4ceadcac4d3a08cf9ab18e0a3bcbf0ed6750a90700d1384a87f02831154558	d/1158172/0001158172-26-000059.txt
2026-12-15T10:58:53Z	2026-12-15T05:58:53	200	1559494	21cae9b904a090e092acd3c4fa8b1afc3deb4bcd49aba964a280f4d1f12a3a70	d/1158172/000115817226000069/scor-20260630.htm
2026-12-15T10:58:53Z	2026-12-15T05:58:53	200	11866	d5437cfe76f2c516008c99a8315af164f6474b4ac59a56486d374d2b74a99e24	d/47217/000004721726000051/0000047217-26-000051-index.htm
2026-12-15T10:58:53Z	2026-12-15T05:58:53	200	964301	b407a0ea964c58e1ae25df50768e0d8f4ded5e361099b34abb1b548665c812ab	d/47217/0000047217-26-000048.txt
2026-12-15T10:58:54Z	2026-12-15T05:58:54	200	1959351	acae3698a535f36b69d29c450b1eb812d3aa1912d740f6735741b52e8d33eb6b	d/47217/000004721726000051/hpq-20260731.htm
2026-12-15T10:58:55Z	2026-12-15T05:58:55	200	12185	b6172a1d6a71a63bb955ab802e67d7da0525d9e453170acb3d32f81a09de2ce8	d/831641/000083164126000017/0000831641-26-000017-index.htm
2026-12-15T10:58:55Z	2026-12-15T05:58:55	200	506526	31f2380a4c72397bd10de59a082809ee6c4c567857d4db4cddde7218e7be1406	d/831641/0001104659-26-088213.txt
2026-12-15T10:58:55Z	2026-12-15T05:58:55	200	1783287	b80bdd5e670908040791ca7793eb61f45878429744b0df2a8b3a647afe08ba42	d/831641/000083164126000017/ttek-20260628.htm
2026-12-15T10:58:56Z	2026-12-15T05:58:56	200	12211	610c2e917538784c561b9f49617b764c4227e3a2bad5c93636a7af0f1b32121b	d/1018724/000101872426000026/0001018724-26-000026-index.htm
2026-12-15T10:58:57Z	2026-12-15T05:58:57	200	1308541	4638f860867282b1b95b9fb4e58bc9fc20498780b315d1c392c45baf48d2da7f	d/1018724/0001018724-26-000024.txt
2026-12-15T10:58:57Z	2026-12-15T05:58:57	200	1312626	432ac0ce1634d2d6166f3193ae7f852d795ebe881261401fd311825ad31f114c	d/1018724/0001104659-26-082293.txt
2026-12-15T10:58:58Z	2026-12-15T05:58:58	200	1591532	7ed2f182d2d6959fb0c1f90bdddc98a70ed3ada0293a521fe9ac229d87c87922	d/1018724/000101872426000026/amzn-20260630.htm
2026-12-15T10:58:58Z	2026-12-15T05:58:58	200	10680	8ed42f8abaf8dd60dd5e1cf4659648331385bb2ccbbba24d3de03ae41cc77020	d/1745999/000119312526331541/0001193125-26-331541-index.htm
2026-12-15T10:58:59Z	2026-12-15T05:58:59	200	416906	a0f8f41c75da8f1257b347156b1f2b68e2e3e75a9106ab6bbc5d3980fc0d44e0	d/1745999/0001193125-26-331522.txt
2026-12-15T10:59:00Z	2026-12-15T05:59:00	200	2778157	8c922b4e6c0e52742de9b114e66862f5aed7a67c6b9e5d7b08a4c0d24ab38928	d/1745999/000119312526331541/beam-20260630.htm
2026-12-15T10:59:01Z	2026-12-15T05:59:01	200	10296	490b102ca11909fb37c7dd84e51cbd31b5c1313eaf6e4be222338e2f852e2ab5	d/750558/000119312526342264/0001193125-26-342264-index.htm
2026-12-15T10:59:01Z	2026-12-15T05:59:01	200	11749	ccec7313c747f35be015770321002129a9425a041371ad3a1e6968145c314e6d	d/1468929/000149315226038555/0001493152-26-038555-index.htm
2026-12-15T10:59:01Z	2026-12-15T05:59:01	200	293033	1aeb09c38dd6022cdc6692d5aafc7a19e6d92d71b3a8dc86b29e605d32d17180	d/1468929/0001493152-26-038637.txt
2026-12-15T10:59:03Z	2026-12-15T05:59:03	200	286238	165e38b391d4bfa2a49c8fc96ede46ec6f66db21e2be55590f86f2e8377f1366	d/1468929/0001493152-26-036206.txt
2026-12-15T10:59:04Z	2026-12-15T05:59:04	200	367935	a42a084953ed3b32bbc8701b4051ae6842800534a565a16cf6d204c43b4fb06b	d/1468929/0001493152-26-035258.txt
2026-12-15T10:59:04Z	2026-12-15T05:59:04	200	10737	abacdd5265023c49f1198ec2bc98595c95a5d5775bb55c0ae756694951ce3e2b	d/1130464/000119312526337444/0001193125-26-337444-index.htm
2026-12-15T10:59:05Z	2026-12-15T05:59:05	200	1289638	d52a804046020e8f3ce3d0f9aafe06186da9f36239b3dce1d83af781f29e8fff	d/1130464/0001193125-26-335259.txt
2026-12-15T10:59:05Z	2026-12-15T05:59:05	200	4907394	193262c93aa54c317a0fc743cbbc5c4ccae547f237905dd37e7241a5cfd3d754	d/1130464/000119312526337444/bkh-20260630.htm
2026-12-15T10:59:06Z	2026-12-15T05:59:06	200	12841	7123a49578862384eb68c547a730ba44e8e020e4f7f75721d3038b228c4d2512	d/730263/000073026326000027/0000730263-26-000027-index.htm
2026-12-15T10:59:06Z	2026-12-15T05:59:06	200	5959861	5e7b4313e2974322001ab39ddd149ccdb3b3b1833ec54dd88ce05230cc26cb62	d/730263/0000730263-26-000028.txt
2026-12-15T10:59:07Z	2026-12-15T05:59:07	200	12922	a874ef12962e50fe068ecc25009aae1a2761686c41be805d8ff536072f25ddd4	d/23217/000110465926112354/0001104659-26-112354-index.htm
2026-12-15T10:59:08Z	2026-12-15T05:59:08	200	1039051	af5012f7f3b43d792837b8e68ff60e833ddeb4e1b55388c76d12a1ca3b0d987d	d/23217/0000023217-26-000052.txt
2026-12-15T10:59:09Z	2026-12-15T05:59:09	200	202596	b15831564c9955282a9f8a1624fab308e2308f33187fce5b335bd5a323820538	d/23217/0000023217-26-000047.txt
2026-12-15T10:59:10Z	2026-12-15T05:59:10	200	1535121	c4d225a9da2de14bcc280befa22fa99ac18cc345ec8990a8e0700fe16c187458	d/23217/000110465926112354/tmb-20260830x10q.htm
2026-12-15T10:59:10Z	2026-12-15T05:59:10	200	12132	1fa6061fd78c119d4ff627a9bd5b48147f57c07459dd0fb5fece574117513c66	d/719135/000143774926026346/0001437749-26-026346-index.htm
2026-12-15T10:59:11Z	2026-12-15T05:59:11	200	452719	d396a13632706f2b3d38166f215851af3ff391ec7c3eca42043f79149120dc9d	d/719135/0001437749-26-026262.txt
2026-12-15T10:59:11Z	2026-12-15T05:59:11	200	277110	76d1029f01ca0e909c14cd2c520cf969f404e0037f18180d46dcba4d5a8c839c	d/719135/0001493152-26-034619.txt
2026-12-15T10:59:12Z	2026-12-15T05:59:12	200	1134427	e84411c81f141f7697dc01753e0d59d075b1189536b88ab5c432ed8660d577dd	d/719135/000143774926026346/apyx20260630_10q.htm
2026-12-15T11:00:42Z	2026-12-15T06:00:42	403	263	bcef74eb4b57e0daf7127cb6aa7ad46ef2ff177b1c01315bfcc5311d678100a5	di/2026/QTR2/form.20260619.idx
2026-12-15T11:00:43Z	2026-12-15T06:00:43	403	243	b77dc160f120d0ad7b5a094f952fdae2d6c69bf2d314d98128529e8bea90a240	di/2026/QTR3/form.20260703.idx
2026-12-15T11:00:43Z	2026-12-15T06:00:43	403	263	5403898a80ecfef2a530b5ba9b4e02e648a639842338fada03d9f503c1d0d814	di/2026/QTR3/form.20260907.idx
2026-12-15T11:00:44Z	2026-12-15T06:00:44	403	243	e119e21ebef65d9d2d10b873e6dd7144a0471c0faf6bc4ebfa69812635741e79	di/2026/QTR4/form.20261012.idx
```
