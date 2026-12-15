# F3 · Hours 0–6 cross-issuer reconciliation kill-test

- **Timestamp:** captures `2026-12-15 05:13:54–05:28:18 UTC` (`2026-12-15 00:13:54–00:28:18 EST`); note written `05:28–05:50 UTC` (`00:28–00:50 EST`).
- **Base revision:** `26f0775a` (branch `worktree-w13-f3-killtest`).
- **Spec:** [`2026-12-15-astra-run1-phase2-f3.md`](2026-12-15-astra-run1-phase2-f3.md) §3.1 "Hours 0–6"; facts carried from [`2026-12-15-astra-run1-gate1-verification.md`](2026-12-15-astra-run1-gate1-verification.md).
- **Universe (frozen, 15 funds, 6 underlyings):** GraniteShares `NVDL`, `TSLR`, `CONL`; Direxion `NVDU`/`NVDD`, `TSLL`/`TSLS`, `AAPU`/`AAPD`, `MSFU`/`MSFD`, `AMZU`/`AMZD`, `GGLL`/`GGLS`.
- **Code:** `pods/ocaml/f3_reset.ml` (`f3-reset`, `f3-reset --test`): Phase 2 equations plus the issuer-specific swap-exposure mapping found below.
- **Spend / access:** zero paid spend, zero VPN/proxy, zero pushes. No holdings CSV/XLS, holdings API response or market data dated in `[2026-11-01, 2027-01-31)` was downloaded or read; window-dated holdings endpoints were touched by `HEAD` only (headers, empty body). No `data/holdout/`, no `~/embargo/`. Product HTML was fetched and only labels, links and field names were extracted; any numeric values embedded in it were not read or recorded.
- **Agents:** non-SEC hosts got `moneymachine-research/0.1 (F3 cross-issuer reconciliation kill-test; non-commercial research; low-rate)`. SEC hosts got the project's configured `SEC_USER_AGENT` from `.keys.env`, following the `ops/capture-b.nix` rule that it goes only to `www.sec.gov` (value not recorded). The first `sec.gov` request with the generic agent returned **403** (row `sec_robots`).

---

## 1. Verdict

**Recommendation: PASS (conditional). Do not terminate F3 at Hours 0–6.**

The kill condition reads: *"If the actual-exposure model cannot be constructed prospectively across the required issuers from timely information, terminate F3."* No evidence shows that construction is impossible:

- **GraniteShares:** A pre-window daily file (dated `2025-07-22`) separates swap exposure from cash. Its swap row is labelled `Market/Notional Value` and equals 200.30% of NAV. It also carries `Shares/Par` (referenced share count), `Shares Outstanding` and `NAV/Share`, and its `Position Date` is the next session. In 2025 snapshots the prior-business-day file was linked from the product page between 06:41 and 13:30 ET, before the 15:25 ET decision.
- **Direxion:** Each fund's undated `/holdings/{TICKER}.csv` was last modified 17:04:53–17:05:03 EST on the trade date (`2026-12-14`), well before the next 15:25 decision. Its schema has `Shares`, `Price` and `MarketValue` for each row, plus `SharesOutstanding` and `TradeDate`.
- **Cross-issuer aggregation:** Feasible, but only with issuer-specific field mapping. In pre-window N-PORT filings the two issuers encode the same economics oppositely (§3). The mapping is implemented and tested in `f3_reset.ml`.

Three items stay **INCONCLUSIVE**. They are not failures, and none can be resolved without window-dated payloads or a human decision:

1. **Direxion swap `MarketValue` semantics.** The daily CSV may report swap notional (exposure) or swap fair value. `Shares × Price` gives exposure *if* swap rows report referenced shares. No pre-window Direxion CSV is reachable: the file is overwritten in place and Wayback has no captures.
2. **Current GraniteShares file format.** The 2026 files are 5,120 bytes each, against 25,088 bytes for the 2025 file. The format or schema may have changed since 2025.
3. **GraniteShares weekday posting tail.** The Monday `2026-12-14` file was still not linked at `2026-12-15 00:20 EST`. The Friday file had been uploaded Sunday 23:42–23:48 EST. Only 5 weekday observations exist (2025).

**Binding follow-up (same kill condition).** At the first permitted capture (§5), check two things. If Direxion swap rows have neither a referenced-share count nor notional, or the current GraniteShares file lacks exposure or AUM fields, then the actual-exposure model cannot be built for that issuer from timely data, and F3 is **KILLED** as specified. The frozen universe forbids dropping an issuer.

---

## 2. Reconciliation table (Astra §3.1, 7 rows)

| # | Required reconciliation | Evidence (rows in §6) | Result |
|---|---|---|---|
| 1 | **Target leverage**: each fund's signed target verified against disclosure | Pre-window N-PORT `seriesName` for all 15 series (`nport_*`, filed `2026-08-31` GS / `2026-09-28` Direxion): GS "2x Long {NVDA,TSLA,COIN} Daily ETF"; Direxion "Daily {NVDA,TSLA,AAPL,MSFT,AMZN,GOOGL} Bull 2X / Bear 1X Shares". Realized period-end exposure/net assets (§3): GS `+2.003`, `+2.002`, `+1.997`; Direxion bulls `+2.000`, bears `−1.000` (all 12). GS product HTML `LEVERAGE_FACTOR "2x"`. Gate 1 Form 497s (daily rebalance at close). SEC `company_tickers_mf.json` maps all 15 tickers to distinct series IDs. | **PASS.** Signed targets: `+2` ×9 (NVDL, TSLR, CONL, NVDU, TSLL, AAPU, MSFU, AMZU, GGLL), `−1` ×6 (NVDD, TSLS, AAPD, MSFD, AMZD, GGLS). No `−2` fund is in the universe. |
| 2 | **AUM**: prior-close net assets reconstructible before the decision | GS 2025 XLS: `Shares Outstanding` × `NAV/Share` equals the `US Dollars` (cash/collateral) row exactly, and that row is weighted 100%. GS product JS: NAV-history API rows carry `PriceDate`, `Price`, `AUM`. Direxion CSV: `SharesOutstanding` + `TradeDate`. Direxion product JSON: `Nav`, `TradeDate`. Posting times as in row 5. | **PASS (conditional on row 5 timing and the current GS format).** `A0 = SO × NAV` is available for both issuers before the next 15:25 ET. |
| 3 | **Actual starting exposure**: underlying exposure distinguishable from derivative fair value and cash | **GS (2025 file):** swap row `Asset Group=SW`, `Shares/Par`=referenced shares, `Market/Notional Value`=200.30% of NAV (exposure). The cash row is separate, and no fair-value column exists. **Direxion (CSV schema from site JS):** `StockTicker, SecurityDescription, Shares, Price, MarketValue, Cusip, HoldingPercent`, a single value column. N-PORT shows Direxion's books hold both signed notional and fair value (§3). | **GS: PASS** (2025 schema; 2026 format unverified). **Direxion: INCONCLUSIVE**: the meaning of swap `MarketValue` is unverifiable without a window-dated payload. Rule followed: notional is *not* inferred from fair value. |
| 4 | **Swap reset**: exposure changes distinguishable from accounting valuation changes | N-PORT: GS keeps `notionalAmt` at contract inception and `valUSD = notional + unrealized` (identity holds line by line to within $0.21 across all 21 GS swap lines). Contracts are not reset daily (NVDL unrealized/notional = 1.08), so exposure is managed by adding or partly terminating contracts. Direxion signed `notionalAmt` sums to exactly `L × net assets` at period end, so notional is managed to target, and `valUSD` = fair value. Daily files: GS `Shares/Par` (referenced shares) is constant under passive appreciation, so `K = Δshares × price`. Direxion `Shares` plays the same role *if* it is the referenced count on swap rows. | **GS: PASS** (net exposure change observable daily; contract-level resets aggregated away). **Direxion: INCONCLUSIVE** (same open item as row 3). |
| 5 | **Holdings freshness**: publication and effective dates establish what was observable at decision time | **Direxion:** `HEAD /holdings/{T}.csv` ×12 → 200, `text/csv`, 972–1,913 B, `Last-Modified` `2026-12-14 22:04:53–22:05:03 UTC` (`17:04:53–17:05:03 EST`), `cache-control: no-store`. Overwritten in place, no dated archive, no Wayback captures. **GS:** current links `…_20261211.xls` ×3 → `HEAD` 200, 5,120 B each, `Last-Modified` `2026-12-14 04:42:23–04:48:04 UTC` (`2026-12-13 23:42–23:48 EST`, Sunday). Monday's file was not linked at `05:16`/`05:20 UTC` (`00:16`/`00:20 EST`). 2025 snapshots (date in name → linked by, ET): `0107→Wed 08:19`, `0604→Thu 06:41`, `0722→Wed 12:03`, `0724→Fri 13:30`; Friday `0613` was still linked Mon 16:16. The 2025 file dated `20250722` had `Position Date 07/23/2025` and an OLE creation time of `2025-07-22 23:38` (time zone not established). Superseded dated files return **404** (Wayback CDX: `20240205`, `20240411`, `20240621`, `20241107`, `20250812`). | **PASS (conditional).** Both issuers published prior-close (post-reset) holdings before the next 15:25 ET in every observed case. Neither keeps a point-in-time archive, so F3 must self-capture with receipt timestamps. Direxion `TradeDate` semantics (D vs D+1) are unverified. The GS sample is small (n=5 weekday) and the Monday-night 2026 posting was not seen by 00:20 EST. |
| 6 | **AP treatment**: recognized flows distinguished from secondary-market turnover | Daily `ΔSharesOutstanding × NAV` (both issuers) is the recognized net creation, published after close. Form 497 (Gate 1): AP orders accepted until 16:00 ET, baskets published via NSCC pre-open, and no intraday shares-outstanding disclosure found on either site. The §1.3 proxy `F̂` is premium-signed turnover by construction. | **PASS at daily granularity; intraday ΔF UNIDENTIFIED.** Recognized flows can be separated from turnover only after the close. The 15:25→15:45 `ΔF` can only be stressed (±1% AUM), which is what the spec does. `F̂` must stay labelled as a turnover proxy. |
| 7 | **Cross-issuer aggregation**: each fund once, consistent signed exposure and dollar units | 15 distinct SEC series IDs. Groups: NVDA {NVDL, NVDU, NVDD}, TSLA {TSLR, TSLL, TSLS}, COIN {CONL}, AAPL/MSFT/AMZN/GOOGL {U, D} pairs, with no duplicates. **The same N-PORT field means different things by issuer** (§3): summing `valUSD` would add GS *exposure* to Direxion *fair value*. All values are USD. Direxion bear notional is negative-signed. | **PASS (conditional on row 3, Direxion).** Requires an issuer-specific mapping: GS exposure = `valUSD`, Direxion exposure = signed `notionalAmt` (+ direct equity). This is implemented as `F3_reset.swap_exposure`/`beta_of` and tested on synthetic lines. |

---

## 3. N-PORT exposure reconciliation (pre-window filings)

Latest N-PORT-P per series filed before `2026-11-01` (GS period `2026-06-30`, filed `2026-08-31`; Direxion period `2026-07-31`, filed `2026-09-28`). The parsing script only sums each holding's fields; ratios are against reported `netAssets`.

| Fund | Swaps | Σ`valUSD`/NA | Σ`notionalAmt`/NA | (Σnotional + direct equity)/NA | Σ`valUSD` − Σ(notional + unrealized) |
|---|---:|---:|---:|---:|---:|
| NVDL (GS) | 9 | **2.003** | 0.962 | 0.962 | 0 |
| TSLR (GS) | 5 | **2.002** | 1.231 | 1.231 | 0 |
| CONL (GS) | 7 | **1.997** | 2.163 | 2.163 | 0 |
| NVDU (Dx) | 6 | 0.053 | 1.871 | **2.000** | −notional |
| TSLL (Dx) | 7 | −0.559 | 1.843 | **2.000** | −notional |
| AAPU (Dx) | 6 | −0.047 | 1.880 | **2.000** | −notional |
| MSFU (Dx) | 4 | 0.051 | 1.889 | **2.000** | −notional |
| AMZU (Dx) | 4 | 0.127 | 1.932 | **2.000** | −notional |
| GGLL (Dx) | 6 | −0.019 | 1.833 | **2.000** | −notional |
| NVDD (Dx) | 5 | 0.036 | **−1.000** | **−1.000** | −notional |
| TSLS (Dx) | 5 | 0.181 | **−1.000** | **−1.000** | −notional |
| AAPD (Dx) | 5 | 0.022 | **−1.000** | **−1.000** | −notional |
| MSFD (Dx) | 3 | −0.057 | **−1.000** | **−1.000** | −notional |
| AMZD (Dx) | 3 | −0.051 | **−1.000** | **−1.000** | −notional |
| GGLS (Dx) | 3 | 0.005 | **−1.000** | **−1.000** | −notional |

Reading: GS `valUSD` = notional + unrealized = marked exposure. Direxion `valUSD` = unrealized = fair value, while signed `notionalAmt` (plus 7–17% of NA held directly in the stock by the bull funds) = exposure. N-PORT is 59–62 days stale at publication, so it validates the mapping but cannot serve as a decision-time input.

**Implication for the 48-hour stage (forecast, not a verdict).** At both issuers the actual starting exposure sits within 0.3% of target (`|β0 − L| ≤ 0.003`). In the §1.2 correction the holdings-dependent term `A0(L−1)(β0−L)(1+R_a)r` is therefore roughly an order of magnitude smaller than the `A0(L−1)·L·R_a·r` term for |R_a| of 1–3%, and that larger term needs only `L`, `A0` and the 15:25 return. Holdings reconciliation should add little `q_trade` beyond the `(1+R_a)` rescaling. AP flows, which are unobservable intraday, remain the only source of wrong-sign disagreement. This lowers the prior for clearing the §2.4 `q_trade ≥ 7.77%` ceiling. It is not a kill reason at Hours 0–6.

---

## 4. Field-availability details

- **Direxion holdings endpoint.** It is not in the HTML: the "Daily Fund Holdings (csv)" anchor is `href="#"`, wired in Next.js chunk `1983.52e4eb90f9e0e3fd.js` to `href="/holdings/{TICKER}.csv"`. The table renderer reads `TradeDate`, `SharesOutstanding`, `Holdings[].{StockTicker, SecurityDescription, Shares, Price, MarketValue, Cusip, HoldingPercent}`. Gate 1's "valid current Direxion holdings URL" gap is closed. The old `/product/nvda-bull-bear-2x-1x-etfs` slugs are superseded by `/product/daily-{nvda,tsla,aapl,msft,amzn,googl}-bull-and-bear-leveraged-single-stock-etfs` (all 200).
- **GraniteShares holdings.** The product HTML links `/media/{folder}/{t}_holdings_file_{YYYYMMDD}.xls`. The media folder changed from `q3sdiosn` (2023–2025, NVDL) to `lurill5v` (2026). The page widget POSTs `{ticker, dataDate}` to a signed Azure Logic Apps `ProductHoldings` endpoint and renders `security`, `value` ("market value") and `weight`. A note states "Swap exposure totals …% notional across counterparties". AUM and NAV come from a `ProductNavHistory` endpoint (`PriceDate`, `Price`, `ClosingPrice`, `AUM`, `PremiumDiscount`). Neither API was called. Because the holdings API takes an arbitrary `dataDate`, it *may* serve pre-window history. Querying it is outside this task's allowed inputs and needs a human decision (§5).
- **GraniteShares 2025 XLS** (`nvdl_holdings_file_20250722.xls`, fetched from the Wayback copy captured `2025-07-23 15:25 UTC` (`11:25 EDT`); 25,088 B, SHA-256 `cfce007f…3924d16`; read by headless LibreOffice CSV conversion in an isolated directory). Columns: `Position Date, ETF Ticker, Ticker/Cusip, Security Description, Shares/Par, Asset Group, Mat/Exp Date, Market/Notional Value, Contract Size, Value 1 Pt, Shares Outstanding, Percentage Weighting, NAV/Share`. It has two rows: `NVDA` (`SW`, weight 200.301288%) and `USD`/`US Dollars` (`CU`, weight 100%, equal to SO × NAV). The 2025 file is outside the protected window by more than 15 months. It was used only for column semantics, and no payload is committed.
- **robots.txt.** `graniteshares.com`: `Allow: /`, disallow `/umbraco` only. `direxion.com`: `Allow: /` for `*` (named SEO crawlers disallowed). `sec.gov`: fetched with the configured agent (200). Fair-access rate respected (≤ ~3 req/s).

---

## 5. Remaining uncertainty and next steps

1. **Forward-window constraint.** Any prospective capture (Hours 6–48 or the shadow run) made now would be data dated inside `[2026-11-01, 2027-01-31)`. The earliest unrestricted two-session start is **Mon 2027-02-01**, unless the human releases the window for F3 capture.
2. **First-capture checks (binding, §1):** (a) whether Direxion swap rows carry a referenced-share count equal to `MarketValue / Price` or to notional/price; (b) the current GS XLS columns, which must include exposure and SO × NAV; (c) `TradeDate` / `Position Date` semantics versus `Last-Modified`.
3. **Optional, needs a human decision:** a pre-window `dataDate` query to the GS `ProductHoldings` API would settle the 2026 schema without touching the window.
4. **GS weekday posting time.** A low-rate poll of the NVDL product HTML (every 20 min, link names only; `HEAD` on change) was running when this note was written. Its log is not committed, and its result is not part of this verdict.
5. **Failed machinery (not evidence):** Wayback CDX returned 503 "Temporarily Offline" at `05:28 UTC` (`00:28 EST`) for 2026 media prefixes, and the first prefix query returned mixed 503/200 with an empty body. 2026 pre-window GS files could therefore not be looked up.

---

## 6. Retrieval log

All `GET` unless noted. `HEAD` rows have an empty body (SHA-256 of zero bytes, `e3b0c442…b855`). Times are UTC with EST in brackets; all are on `2026-12-15` (`2026-12-15` EST, after 00:00).

| Key | Method | URL | UTC (EST) | HTTP | Bytes | SHA-256 |
|---|---|---|---|---:|---:|---|
| `gs_robots` | GET | `https://graniteshares.com/robots.txt` | 05:13:54 (00:13:54) | 200 | 848 | `7c084f24691b9ac2d715a042f72dbbbf11600e9781c6a6f71d10504f1d88b070` |
| `dir_robots` | GET | `https://www.direxion.com/robots.txt` | 05:13:55 (00:13:55) | 200 | 659 | `eb1bccf876f735551052dd126457f0ab872bf9855e8069666359d94ed176d6cb` |
| `sec_robots` | GET | `https://www.sec.gov/robots.txt` (generic agent) | 05:13:56 (00:13:56) | 403 | 1,925 | `7e3f62bc4be622c7c4158e737025a009fa65d8fbffeea0da9d0ff08a8f85203e` |
| `sec_robots2` | GET | `https://www.sec.gov/robots.txt` | 05:14:22 (00:14:22) | 200 | 2,736 | `f83678ce2bb4a1f7603e0f7f0eac1bc7f1063f45997516a8cd6f4029f234c623` |
| `sec_gs_sub` | GET | `https://data.sec.gov/submissions/CIK0001689873.json` | 05:14:22 (00:14:22) | 200 | 220,794 | `b2b5b4da9c8d979fa9760286b4858a911e6a6ca43fca12dd82114c8cc430e057` |
| `sec_dir_sub` | GET | `https://data.sec.gov/submissions/CIK0001424958.json` | 05:14:23 (00:14:23) | 200 | 194,142 | `a6b225ecc4ebfa205ace8ce3054209157cc50fe6ea975fb5af46a62dcdae30b5` |
| `sec_mf_tickers` | GET | `https://www.sec.gov/files/company_tickers_mf.json` | 05:14:35 (00:14:35) | 200 | 1,230,127 | `b07f07401b8c732da8bac68acbfbadfb7dbdd14694640f05f2ac03d483b9b86a` |
| `ser_NVDL` | GET | `https://www.sec.gov/cgi-bin/browse-edgar?action=getcompany&CIK=S000076344&type=NPORT-P&dateb=20261031&owner=include&count=10&output=atom` | 05:14:44 (00:14:44) | 200 | 16,333 | `ec1e6ae9b573868224d3ef8d7d4f9e843364aa96387465fd36b64600fb81e9bf` |
| `ser_CONL` | GET | same, `CIK=S000076356` | 05:14:45 (00:14:45) | 200 | 16,331 | `f415c9dd647887d02214d70943ea5350211dd9ff5261b3ca5182da0b4ae5d9bf` |
| `ser_TSLR` | GET | same, `CIK=S000081146` | 05:14:46 (00:14:46) | 200 | 16,329 | `b0e175bfb37bd47400db07a1567d26b6f1c05d2dca1bef6c492bc181c281ada7` |
| `ser_NVDU` | GET | same, `CIK=S000081684` | 05:14:46 (00:14:46) | 200 | 16,498 | `7e82ccb58d69e2825d6ef16535d1c2d7aa7fc55c9afdb93fc51b0fb0b44c8a2d` |
| `ser_NVDD` | GET | same, `CIK=S000076248` | 05:14:47 (00:14:47) | 200 | 16,498 | `7f3076ddb86928e861845ed8f11dccad5bf1ec7cf61398dbef25f64853b6de51` |
| `ser_TSLL` | GET | same, `CIK=S000072483` | 05:14:48 (00:14:48) | 200 | 16,498 | `5c93703b740fb3bc9cf67bfb387f25dbda54382e9e7d39f57fb32060232b59cb` |
| `ser_TSLS` | GET | same, `CIK=S000071019` | 05:14:50 (00:14:50) | 200 | 16,498 | `3a3017ff02f491ef0e10ff2171e120cfa819ea36fa899d124cdcfcc3d74a7ca3` |
| `ser_AAPU` | GET | same, `CIK=S000076233` | 05:14:51 (00:14:51) | 200 | 16,498 | `8af336b057cb6e051926dd93ff362e10d96d27aab35fdbdd41b95a13a834ae22` |
| `ser_AAPD` | GET | same, `CIK=S000076244` | 05:14:51 (00:14:51) | 200 | 16,498 | `9f15dae0a79996527a37f58846af03cf2b342537ae44c58ccfadde57fc08e94f` |
| `ser_MSFU` | GET | same, `CIK=S000076235` | 05:14:53 (00:14:53) | 200 | 16,498 | `1db4b4e3b4641a4d162f13f4ed885abfd22fc487154c8d508d3b373b344bf1a6` |
| `ser_MSFD` | GET | same, `CIK=S000076245` | 05:14:53 (00:14:53) | 200 | 16,498 | `0b4dd489f4657415234a1472f8b9bc0158f177f0644cc02ea177f934c931b149` |
| `ser_AMZU` | GET | same, `CIK=S000076237` | 05:14:54 (00:14:54) | 200 | 16,498 | `95a754c17c03542f23d3eefee010916594d5edee836a8ad495c66af06494e3c0` |
| `ser_AMZD` | GET | same, `CIK=S000076246` | 05:14:55 (00:14:55) | 200 | 16,498 | `5ff268e8b4e3f693ba6a1f13347c6d5f068e8f9fcaa0906360ca87ffeffcdef1` |
| `ser_GGLL` | GET | same, `CIK=S000076239` | 05:14:56 (00:14:56) | 200 | 16,498 | `52f862ce03eec183296422c9c973483ef29217606834c7cce5b6ebf7f2596452` |
| `ser_GGLS` | GET | same, `CIK=S000076247` | 05:14:58 (00:14:58) | 200 | 16,498 | `df5a17658eb131582f6bd6392a2f702844b3f041ab6eae6aad73bc6bbd3b289a` |
| `nport_AAPD` | GET | `https://www.sec.gov/Archives/edgar/data/1424958/000119312526404457/primary_doc.xml` | 05:15:04 (00:15:04) | 200 | 20,990 | `9a89f37310a8c63c6963a7080253936754a984ac79aa015dc85f1819cc762fb9` |
| `nport_AAPU` | GET | `…/1424958/000119312526404449/primary_doc.xml` | 05:15:05 (00:15:05) | 200 | 24,493 | `a3c5004e2e2904c10c282de7ea4828f94cbc6334ade7f09fa1979fdd0687fecd` |
| `nport_AMZD` | GET | `…/1424958/000119312526404461/primary_doc.xml` | 05:15:06 (00:15:06) | 200 | 14,966 | `32cf6a8d97d21a29347053ca8909056152306e44d9821a4f6d4dcce14f19b5b1` |
| `nport_AMZU` | GET | `…/1424958/000119312526404465/primary_doc.xml` | 05:15:08 (00:15:08) | 200 | 19,429 | `6a47616db7c94558a8ffd804bbc5f17d47f49716f30c38ed886fab01711f02c6` |
| `nport_CONL` | GET | `…/1689873/000104916926002358/primary_doc.xml` | 05:15:08 (00:15:08) | 200 | 23,309 | `f32c8b3c5c10be7130168af19be2e65167950cc617c9a522bddd6ea896c47b34` |
| `nport_GGLL` | GET | `…/1424958/000119312526404532/primary_doc.xml` | 05:15:10 (00:15:10) | 200 | 24,700 | `331d6afa4ffe50f38b1f82588ba08de77ea260199c1fcff2f67a49a97069a858` |
| `nport_GGLS` | GET | `…/1424958/000119312526404478/primary_doc.xml` | 05:15:11 (00:15:11) | 200 | 15,007 | `92faf55b6c73f5c400b1403659dae924f18c2922bf314e4aa0e50e79e409a170` |
| `nport_MSFD` | GET | `…/1424958/000119312526404504/primary_doc.xml` | 05:15:12 (00:15:12) | 200 | 15,003 | `4d8a9032b24f2557f6e7f144bd2ecc93aeb468287dd12bb8605f77ff7fcdff5d` |
| `nport_MSFU` | GET | `…/1424958/000119312526404512/primary_doc.xml` | 05:15:13 (00:15:13) | 200 | 19,527 | `00d396134d575a1e5d0f53853f4a05d00eb2e08afb5558a579297c93639c1b7e` |
| `nport_NVDD` | GET | `…/1424958/000119312526404523/primary_doc.xml` | 05:15:14 (00:15:14) | 200 | 21,029 | `bef60500383914ceae6fc881ce0bb9f2203161d9864f56ad9f1c4f289e97cf91` |
| `nport_NVDL` | GET | `…/1689873/000104916926002460/primary_doc.xml` | 05:15:15 (00:15:15) | 200 | 29,195 | `64233dc4b522fc4181fe8aa7e977033180c70742f43dab87b703124a41d2c1a9` |
| `nport_NVDU` | GET | `…/1424958/000119312526404525/primary_doc.xml` | 05:15:16 (00:15:16) | 200 | 24,633 | `854e1778dffe59eea3c33b4117bf2a395ea792db7b4d5f8f0505f639cffd9a00` |
| `nport_TSLL` | GET | `…/1424958/000119312526404551/primary_doc.xml` | 05:15:17 (00:15:17) | 200 | 28,125 | `37f2f5013b5db630f6afd3eee94cc3f9951c8da454ad65f538b6a41e9a7703e0` |
| `nport_TSLR` | GET | `…/1689873/000104916926002475/primary_doc.xml` | 05:15:18 (00:15:18) | 200 | 18,470 | `a17c4efa675fabe70241e78c57c8c72d1a5db6122ebe2a685b810ba242b0e4ca` |
| `nport_TSLS` | GET | `…/1424958/000119312526404491/primary_doc.xml` | 05:15:19 (00:15:19) | 200 | 20,995 | `3c24bbd3a0b58deb5cac97811a55e6aa64513713c1aa3bc0621262f24ef1deb0` |
| `gs_nvdl` | GET | `https://graniteshares.com/institutional/us/en-us/etfs/nvdl/` | 05:15:58 (00:15:58) | 200 | 422,616 | `3d78964f5175a573da001bcbb1722fc76ba4a5943ea834a36a286dfc8ab55d8c` |
| `gs_tslr` | GET | `…/etfs/tslr/` | 05:15:59 (00:15:59) | 200 | 420,068 | `c38d7f2f8c454a7c088599160c8cebd79056559027a6d1b41ef20bc6c8db8df5` |
| `gs_conl` | GET | `…/etfs/conl/` | 05:16:00 (00:16:00) | 200 | 420,903 | `a282eff0bd3ee1370e94826a167f3da35c79a244b25ea53b82b40dbd13a897df` |
| `dir_sitemap` | GET | `https://www.direxion.com/sitemap.xml` | 05:16:01 (00:16:01) | 200 | 141,745 | `96c7596d4ecf0803e5e4c6b2766691d20610750833128ba204c242a51d86e47a` |
| `dirp_nvda` | GET | `https://www.direxion.com/product/daily-nvda-bull-and-bear-leveraged-single-stock-etfs` | 05:16:10 (00:16:10) | 200 | 1,220,527 | `62c63bbea714e9964dc666b5f33278ae8be0c53d9a02dc28905c1bef1fbacca3` |
| `dirp_msft` | GET | `…/daily-msft-…` | 05:16:11 (00:16:11) | 200 | 1,219,929 | `502edbd94369eeb2ff07893030fff6cd9b6895626e35f95fcdc535df37439014` |
| `dirp_googl` | GET | `…/daily-googl-…` | 05:16:12 (00:16:12) | 200 | 1,222,549 | `2db794062759bf8fa1e0def876fd5ecf9610f4e4ed60c59348e862c9f9890857` |
| `dirp_amzn` | GET | `…/daily-amzn-…` | 05:16:12 (00:16:12) | 200 | 1,222,868 | `8ae39df1f86e4a19b036f4cb64c41dd2610f5e9fd0ccccbae076a87cd6f5db23` |
| `dirp_tsla` | GET | `…/daily-tsla-…` | 05:16:13 (00:16:13) | 200 | 1,225,346 | `a38c410e39f25fe180d87904aceb013fe6df043d3e1d91f6f44c0c1d8ba61ccb` |
| `dirp_aapl` | GET | `…/daily-aapl-…` | 05:16:14 (00:16:14) | 200 | 1,217,858 | `d2dd54e807fbd1ba16ccb4f004fb97e88d6ebbfc7c1ab1bc528d16bb3eac7fcb` |
| `dir_slugjs` | GET | `https://www.direxion.com/_next/static/chunks/pages/product/%5Bslug%5D-ccfedf85c8a6929a.js` | 05:16:36 (00:16:36) | 200 | 64,769 | `71029289df7c16c23eb19d17caab45684ffd447298e8d03de67c6c1f1f75ed07` |
| `dir_webpack` | GET | `https://www.direxion.com/_next/static/chunks/webpack-18198da54e5378c9.js` | 05:16:47 (00:16:47) | 200 | 7,333 | `a63bf2a4b8afc45b6f8b2429a04819e94b0ce2d7dd64dcc8c3301dd57414509b` |
| `dir_holdjs` | GET | `https://www.direxion.com/_next/static/chunks/1983.52e4eb90f9e0e3fd.js` | 05:16:52 (00:16:52) | 200 | 4,709 | `b1357a95b4425bf6eb1ddbdaa63c9f3d95c26272ab3b1808ef6f17a39caeab67` |
| `head_dir_{T}` ×12 | **HEAD** | `https://www.direxion.com/holdings/{NVDU,NVDD,TSLL,TSLS,AAPU,AAPD,MSFU,MSFD,AMZU,AMZD,GGLL,GGLS}.csv` | 05:17:04–05:17:10 (00:17:04–00:17:10) | 200 ×12 | 0 (CL 972–1,913) | empty; `Last-Modified` 2026-12-14 22:04:53–22:05:03 UTC (17:04:53–17:05:03 EST) |
| `head_gs_NVDL` | **HEAD** | `https://graniteshares.com/media/lurill5v/nvdl_holdings_file_20261211.xls` | 05:17:29 (00:17:29) | 200 | 0 (CL 5,120) | empty; `Last-Modified` 2026-12-14 04:45:49 UTC (2026-12-13 23:45:49 EST) |
| `head_gs_TSLR` | **HEAD** | `https://graniteshares.com/media/fi0eh0o4/tslr_holdings_file_20261211.xls` | 05:17:30 (00:17:30) | 200 | 0 (CL 5,120) | empty; `Last-Modified` 2026-12-14 04:48:04 UTC (2026-12-13 23:48:04 EST) |
| `head_gs_CONL` | **HEAD** | `https://graniteshares.com/media/14xnn033/conl_holdings_file_20261211.xls` | 05:17:31 (00:17:31) | 200 | 0 (CL 5,120) | empty; `Last-Modified` 2026-12-14 04:42:23 UTC (2026-12-13 23:42:23 EST) |
| `wb_gs_cdx` | GET | Wayback CDX, `graniteshares.com/media/` prefix, NVDL 2026-01..10 filter | 05:18:20 (00:18:20) | 503→200 mix | 0 | failed machinery |
| `poll_gs_nvdl_1` | GET | `…/etfs/nvdl/` (poll; link name only) | 05:20:36 (00:20:36) | 200 | 422,616 | `c56e0cbbb6ff022a502dfc29e419c3a4c5fac9f1d4ab0f333ea7ba39a89abb94` |
| `wb_gs_page_cdx` | GET | Wayback CDX, NVDL page, 2026-08..10 | 05:24:06 (00:24:06) | 200 | 0 | no captures |
| `wb_gs_page_cdx2` | GET | Wayback CDX, NVDL page, 2025..2026-10 | 05:24:14 (00:24:14) | 200 | 741 | `2253804d7eaeb5586a3a6ed5e7c84884c185cce46d45a1acbb6e1e96c7af2234` |
| `wb_dir_csv_cdx` | GET | Wayback CDX, `direxion.com/holdings/NVDU.csv`, ≤2026-10 | 05:24:15 (00:24:15) | 200 | 0 | no captures |
| `wb_gs_20250108131938` | GET | `https://web.archive.org/web/20250108131938id_/https://graniteshares.com/institutional/us/en-us/etfs/nvdl/` | 05:24:24 (00:24:24) | 200 | 353,547 | `9e01788fe8e5db31915e5166fb02e2f499734e806823a58129fc1d65ed4fa3af` |
| `wb_gs_20250605104100` | GET | same pattern, `20250605104100` | 05:24:42 (00:24:42) | 200 | 356,111 | `538cabd8f2268235e7997245eab354635425fc7fcbf8b0ca58bd7f67822d1f96` |
| `wb_gs_20250616201616` | GET | same pattern, `20250616201616` | 05:24:49 (00:24:49) | 200 | 356,204 | `847563052f95be61a7983e096fe062809c47c8af57c460c663ba373f0b9877e2` |
| `wb_gs_20250723160312` | GET | same pattern, `20250723160312` | 05:25:00 (00:25:00) | 200 | 356,907 | `39451222c2023e02b268ac82ad302b0888164664471620e9a72f1fb68d8d7b5e` |
| `wb_gs_20250725173048` | GET | same pattern, `20250725173048` | 05:25:06 (00:25:06) | 200 | 356,907 | `b1806f433abc55ad963653bd685266bda2ccf5e46db5572f04a40e4d87f64210` |
| `wb_gs_2025…` ×6 | GET | same pattern, `20250108183010`, `20250109182549`, `20250723101129`, `20250813045154`, `20250813083839`, `20250814103748` | 05:24:30–05:25:27 | 200 | 112,482–114,580 | no holdings link in body (alternate page variant); not used |
| `wb_gs_media_cdx` | GET | Wayback CDX, `graniteshares.com/media/q3sdiosn/` prefix, ≤2025 | 05:26:00 (00:26:00) | 200 | 2,032 | `e7d6cd503c58f3d9e605770cc0b59b2e91eff333655f6d0beef662d8fcafd05d` |
| `wb_gs_xls_20250722` | GET | `https://web.archive.org/web/20250723152518id_/https://graniteshares.com/media/q3sdiosn/nvdl_holdings_file_20250722.xls` | 05:26:20 (00:26:20) | 200 | 25,088 | `cfce007f903af720d1fceb4d4f5a8257b1d89f761c0da9d28d1653e2f3924d16` |
| `wb_dir_cdx2` | GET | Wayback CDX, `direxion.com/holdings/` prefix, 12 tickers, ≤2025 | 05:26:27 (00:26:27) | 200 | 0 | no captures |
| `wb_gs_media2026_cdx` | GET | Wayback CDX, `graniteshares.com/media/lurill5v/` prefix, ≤2026-10 | 05:28:13 (00:28:13) | 503 | 11,832 | failed machinery ("Temporarily Offline") |
| `wb_gs_media_2026q3` | GET | Wayback CDX, `graniteshares.com/media/` prefix, NVDL 2026-01..10 | 05:28:18 (00:28:18) | 503 | 11,832 | failed machinery |

Payloads stayed in the job's scratch directory and are not committed. Only the hashes above are kept.
