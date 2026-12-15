# Coinbase Derivatives (`-20DEC30-CDE`) · Gate 1 primary-source audit (terms, fees, open-interest cadence, contract specs)

2026-12-15 (`05:57:15` to `06:03:25 UTC`, i.e. `00:57:15` to `01:03:25 EST`), worker W14 (Claude Opus 5.5). It serves
GPT-6.3 Astra Run 2 Rank 7, "US regulated altcoin futures — forced-deleveraging versus information shocks"
([run](2026-12-15-astra-run2-high-n.md), table row 7). The audit is modelled on the
[Kalshi Gate 1 audit](2026-12-15-kalshi-gate1.md). Fetches were read-only and covered robots.txt files, Coinbase legal
pages, CDP developer documentation, and the Coinbase Derivatives (CDE) fee schedule, product reference and rulebook
PDFs.

**What was not done.** No request was sent to any market, product, book, trade or candle endpoint, REST or WebSocket:
not `api.coinbase.com/api/v3/brokerage/market/...`, not `advanced-trade-ws.coinbase.com`, and not
`api.exchange.fairx.net`. The legality-first step settled the question before any of those were needed: section 2.1
shows that the CDP Terms forbid automated recording and storage of data obtained through any Coinbase API. So the
optional one-shot product-metadata snapshot was **not taken**. The only requests to API hosts were their
`/robots.txt` paths (`api.coinbase.com` 404, `api.exchange.coinbase.com` 401), and these touch no market endpoint.

No price, book, trade, funding or open-interest values were fetched or recorded. This session falls inside the forward
window `[2026-11-01, 2027-01-31)`. One page read for specs, `coinbase.com/derivatives/market-references`, also prints
indicative initial margin in dollars, and those dollar figures imply current prices. Only the **percentages** are
copied below. `data/holdout/` and `~/embargo/` were not accessed. There was no spend, no VPN or proxy, no login and no
account signup. No attempt was made to get past the Cloudflare challenge on `help.coinbase.com`.

Every request carried `User-Agent: moneymachine-research-probe contact@example.com` and `Accept-Encoding: identity`,
and `curl -L` followed redirects. Hashes are SHA-256 of the response body as received. The bodies sit in the job
scratch directory and are **not committed**. PDF text was extracted with `pdftotext -layout` (nixpkgs
`poppler-utils` 26.11.0). HTML text was extracted with a stdlib HTML parser run under `python3 -I`, in scratch only. That parser dropped
the body of the Prohibited Use page, so every clause search in section 2 was rerun with `grep` on the raw HTML.

## 0. Verdicts

| # | Question | Verdict | Basis |
|---|---|---|---|
| G1 | Automated read-only polling of the public Advanced Trade REST/WS market data as a research source (`venue/sources.toml` `[coinbase]`) | **BLOCK** | The CDP Terms of Service (last modified 2026-06-23) bind on use ("By using the CDP Tools, you are agreeing to these terms"). They define CDP Tools to include "any Coinbase application programming interface" and "data, or content obtained from, through or in connection with a Coinbase API". Section 9 says: "you are strictly prohibited from recording data or content accessed via the CDP Tools through the use of any automated programs, software, or any other method of screen scraping". It also bans storage "other than for purposes allowed under these terms" and any use "not expressly authorized", and it bans benchmarking use. No clause carves out unauthenticated public endpoints (section 2.1). The CDE Rulebook adds that the Exchange has a proprietary interest in its market data (Rule 1003). **`venue/sources.toml` was left untouched, and no stanza is proposed.** |
| G1b | Auth needed for public market data / real-time books? | **No auth for public data (technically); account for anything else** | Docs: public REST "A JWT is not required", with responses "cached for 1 second". The public WebSocket `wss://advanced-trade-ws.coinbase.com` channels `heartbeats`, `candles`, `status`, `ticker`, `ticker_batch`, `level2` and `market_trades` say "A JWT is not required". `user` and `futures_balance_summary` need a CDP JWT. Trading needs a Coinbase Financial Markets (CFM) futures account. Being technically open grants no licence (G1). |
| G2 | All-in fee stack | **CONDITIONAL (partly verified)** | Verified: the CFM Intro tier is **0.0950% maker / 0.1000% taker**, so 20 bp for a taker round trip. On top of that, "$0.15/contract", which CFM says covers "exchange, NFA, and clearing fees". The CDE exchange fee alone is **$0.10 per side per contract** (Non-Professional or Professional, electronic) and $0.07 for Market Makers, effective trade date 2026-12-09. CDE charges no exchange settlement or membership fee. The fixed charge is **material for these small contracts**: round-trip fixed cost in bp = 3000 / notional-per-contract in USD (section 4). Not verified: how the $0.15 splits into NFA and clearing; whether it is charged per side (taken as per side here, because the exchange component alone is per side); and the hourly funding interval, because the help-centre page returned 403 from Cloudflare. |
| G3 | **Kill question:** is `open_interest` intraday or daily? | **KILL (documentary)** | The exchange's own market-data specs define open interest as end-of-session. UDP snapshot `OpenInterest`: "The total open interest for the market at the close of the prior trading session". FIX `TradingReferenceDate` (5796): "Usually the current trading date, except for open interest and closing price (which is usually previous trading date)". Rulebook Rule 906: the Exchange publishes "a Daily Settlement Price … and information regarding volume, open interest". The Advanced Trade `FutureProductDetails.open_interest` is a bare `string` with no description, no timestamp and no documented cadence, and no public WebSocket channel carries open interest (section 5). Astra's trigger was "Reject if OI is effectively daily", and on primary documents it fires. This was not checked empirically, because G1 blocks the endpoint. |
| G4 | Contract list, sizes, margin, liquidation | **VERIFIED (specs) / UNVERIFIED (CFM liquidation procedure)** | All 14 named `-20DEC30-CDE` contracts are listed in the Coinbase derivatives sitemap. Contract sizes come from the CFM product table and the CDE Product Reference (2026-03-02). Maximum CFM leverage is 4x or 5x for each of the 14, and indicative initial margin percentages come from the clearing house (section 6). Liquidation semantics are available only as API-schema definitions ("When your available funds for collateral drop to the liquidation threshold, some or all of your futures positions will be liquidated"). The CFM customer agreement and help pages could not be read. |
| — | **Gate 1 overall for Rank 7 as specified** | **BLOCK + KILL** | Either finding alone stops the candidate. Under CLAUDE.md, the terms question goes to the human. The OI cadence finding kills the design even if data access were licensed, because exchange OI updates once per trade date (section 7). |

## 1. Fetch log

| URL | Retrieved (UTC) | EST | HTTP | Bytes | SHA-256 |
|---|---|---|---:|---:|---|
| `https://www.coinbase.com/robots.txt` | `2026-12-15T05:57:15Z` | `2026-12-15T00:57:15-05:00` | 200 | 3,282 | `7da87343a8d8b7782949de7da7d4b9162c2e26689606972e97228f576e6884f3` |
| `https://api.coinbase.com/robots.txt` | `2026-12-15T05:57:16Z` | `2026-12-15T00:57:16-05:00` | 404 | 19 | `b16e15764b8bc06c5c3f9f19bc8b99fa48e7894aa5a6ccdad65da49bbf564793` |
| `https://api.exchange.coinbase.com/robots.txt` | `2026-12-15T05:57:17Z` | `2026-12-15T00:57:17-05:00` | 401 | 27 | `9164bc05d19422ae7dacc48e15cb74d7678a51fcbec16cd259a55863cace8cea` |
| `https://docs.cdp.coinbase.com/robots.txt` | `2026-12-15T05:57:19Z` | `2026-12-15T00:57:19-05:00` | 200 | 177 | `8846beb17dbc4b76a4647c02b31c4fa3682e0cc42895cf42e50b561bcfbc7964` |
| `https://help.coinbase.com/robots.txt` (Cloudflare challenge) | `2026-12-15T05:57:20Z` | `2026-12-15T00:57:20-05:00` | 403 | 5,218 | `9726fbc026a7e9fd0c2dc5abfa3ace5f52c3a5e5f8f05cd590028198029733ab` |
| `https://docs.cdp.coinbase.com/llms.txt` | `2026-12-15T05:57:31Z` | `2026-12-15T00:57:31-05:00` | 200 | 59,984 | `f681079011bf2fa0de3d3d86e1e68a5f42f2dc44d5fa0ef7297e6a0c2c9b2360` |
| `https://www.coinbase.com/legal/user_agreement/united_states` | `2026-12-15T05:57:32Z` | `2026-12-15T00:57:32-05:00` | 200 | 1,877,259 | `ee3fe3fae11863b625a14dbcbd05c507b86b64429456abbea9635733b4da3b1a` |
| `https://www.coinbase.com/legal/developer-platform/terms-of-service` | `2026-12-15T05:57:34Z` | `2026-12-15T00:57:34-05:00` | 200 | 799,092 | `7216b9e20a2b2a2ed5e2f9892f1d470c8eee3f20ae515e95ca6e9c6ad5adc1fd` |
| `https://www.coinbase.com/sitemap-derivatives-index.xml` | `2026-12-15T05:57:37Z` | `2026-12-15T00:57:37-05:00` | 200 | 4,960 | `e8294c4eb24a7ca33e8343d35a164813e9c70212962f21669aa2d85d2ef70d15` |
| `https://www.coinbase.com/legal/prohibited_use` | `2026-12-15T05:58:25Z` | `2026-12-15T00:58:25-05:00` | 200 | 481,498 | `919900c6b7e21f58cc7bad63eb0a100175a624c4e66bc52d359deb092b4dc688` |
| `D/_llms/api-reference/coinbase-advanced-trade-api.txt` | `2026-12-15T05:58:33Z` | `2026-12-15T00:58:33-05:00` | 200 | 53,747 | `9b995503e2af76583bc462418c45ca50a5a27fcd2f34db49ce38b6727a5e655c` |
| `AT/rest-api/public/list-public-products.md` | `2026-12-15T05:58:41Z` | `2026-12-15T00:58:41-05:00` | 200 | 42,135 | `0ccab4d6140fcaae0134f7118fc9c47a77c8ca1d88c13955ebfceda906d22057` |
| `AT/rest-api/public/get-public-product-book.md` | `2026-12-15T05:58:43Z` | `2026-12-15T00:58:43-05:00` | 200 | 6,115 | `da49d44cf0270537297a3829ddc7fb77cb3ed23f0275bd895a632db62bad500c` |
| `AT/rest-api/public/get-public-product.md` | `2026-12-15T05:58:44Z` | `2026-12-15T00:58:44-05:00` | 200 | 36,601 | `b0a95f1dcd05585ee2675b01f24069ba96d383f83ddb2d3ee51b1de7a6f9fd84` |
| `AT/rest-api/advanced-trade-spec.yaml` | `2026-12-15T05:58:45Z` | `2026-12-15T00:58:45-05:00` | 200 | 408,110 | `e1edecbc619a505853dfa5b7457f5660f0053c596af39d949899bd7993bba4b2` |
| `AT/advanced-trade-asyncapi.json` | `2026-12-15T05:58:47Z` | `2026-12-15T00:58:47-05:00` | 200 | 57,210 | `d60f9b4cc07112566d0439f13d10fb985f8303cdd805fefd58ba7169df1f866f` |
| `D/derivatives/downloads/cde-public-api-spec.json` | `2026-12-15T05:58:49Z` | `2026-12-15T00:58:49-05:00` | 200 | 130,355 | `2b8f1929f147956073a0ae5860d012c1031458d47ca24f6b01df7c0d88f6b9c7` |
| `D/derivatives/changes/changelog.md` | `2026-12-15T05:58:52Z` | `2026-12-15T00:58:52-05:00` | 200 | 24,584 | `d64822e3b738d9a3e4cfb097ccad775bbc4a2c99c80d230eb07ef88ce1fcb620` |
| `AT/rest-api/introduction.md` | `2026-12-15T05:59:12Z` | `2026-12-15T00:59:12-05:00` | 200 | 3,803 | `8600bf3ae697dc4283a87321e3bf22746b828fae3758c6f94ab469900cf82607` |
| `AT/websocket/level2.md` | `2026-12-15T05:59:13Z` | `2026-12-15T00:59:13-05:00` | 200 | 9,969 | `bd666c8eef22ec09c4df1b8788f6b2826e6d8bdfeb2a2271cacf9965a4869a46` |
| `AT/websocket/ticker.md` | `2026-12-15T05:59:14Z` | `2026-12-15T00:59:14-05:00` | 200 | 10,933 | `7e2ec16be6bc9f7c0e59b0cd4053e88bcf74ff1d360610827fffc3a2b1665e65` |
| `AT/websocket/heartbeats.md` | `2026-12-15T05:59:16Z` | `2026-12-15T00:59:16-05:00` | 200 | 6,947 | `ec4fe724c67840d2e776850d681e965cff65a39032eefeecf51eaa648db6ab47` |
| `AT/websocket/product-status.md` | `2026-12-15T05:59:17Z` | `2026-12-15T00:59:17-05:00` | 200 | 10,029 | `5246f7ef168e1ddcebd5bc84a75e7590530b95dfb2a6a2f2f14b058e2bcdf100` |
| `D/coinbase-app/advanced-trade-apis/websocket/websocket-endpoints.md` | `2026-12-15T05:59:22Z` | `2026-12-15T00:59:22-05:00` | 200 | 13,636 | `bc858c18c85b76e5b40beb26e507a11c4038806d093b8e2c5ffc68fa4a74468b` |
| `D/coinbase-app/advanced-trade-apis/rest-api.md` | `2026-12-15T05:59:24Z` | `2026-12-15T00:59:24-05:00` | 200 | 19,407 | `aa4023cd71b53f78c2deef32235e9cad38430109e8ebcf9c007d2565de3397d6` |
| `D/coinbase-app/advanced-trade-apis/websocket/websocket-overview.md` | `2026-12-15T05:59:25Z` | `2026-12-15T00:59:25-05:00` | 200 | 11,834 | `c5007575da36e53e6b3bb7e9f1aa192ccc6a9da98d503794458f360271bb25dc` |
| `D/_llms/docs.txt` | `2026-12-15T05:59:41Z` | `2026-12-15T00:59:41-05:00` | 200 | 72,862 | `74097bedaf5935046bd68d16d5fcee14029cb06f28e71e960f1ef79c3763f0d3` |
| `D/derivatives/introduction/welcome.md` | `2026-12-15T05:59:47Z` | `2026-12-15T00:59:47-05:00` | 200 | 1,444 | `8ce192c751de87b406d98531bf2ba361a8d0dc5ef2f4074de6ea530bb591b01e` |
| `D/derivatives/introduction/market-hours.md` | `2026-12-15T05:59:49Z` | `2026-12-15T00:59:49-05:00` | 200 | 11,422 | `893a617b4b80f81e39ea2a759b5a918aa342822bf74f693a3debaf4f3c9dbda1` |
| `D/derivatives/introduction/downloads.md` | `2026-12-15T05:59:50Z` | `2026-12-15T00:59:50-05:00` | 200 | 2,966 | `ad8c874f3bb212cb3f8ee2c41fcc10ba94b10828061b404cefa0cf18c80b2277` |
| `D/derivatives/sbe/sbe-api-reference.md` | `2026-12-15T05:59:51Z` | `2026-12-15T00:59:51-05:00` | 200 | 2,700 | `1fd02acd87467c43e0d5d8b5363b1a5c12362a25b9c5ee053f7c36e195714f93` |
| `D/derivatives/udp/udp-api-reference.md` | `2026-12-15T05:59:53Z` | `2026-12-15T00:59:53-05:00` | 200 | 1,297 | `16a4a6e3c1e93ce8de2e3ea333b22f478acfeacb3f59d90ed2670a93cd3d7dab` |
| `D/derivatives/fix/fix-api-reference.md` | `2026-12-15T05:59:55Z` | `2026-12-15T00:59:55-05:00` | 200 | 5,492 | `f3fd8a1a86d8fdc2914b375e1ce7cba873fcba5c7e69fb96376b1948de226bb1` |
| `D/derivatives/fix/market-data.md` | `2026-12-15T06:00:11Z` | `2026-12-15T01:00:11-05:00` | 200 | 9,296 | `bf1b66aaae26c62143264a822cd5c67b06db7aebcb0024fac3128beac9d863b6` |
| `D/derivatives/fix/code-sets.md` | `2026-12-15T06:00:13Z` | `2026-12-15T01:00:13-05:00` | 200 | 7,177 | `7f64bec2fe58a990f48b1285eb70f9c76c0f8371a340fb2341c2b189a61ef881` |
| `D/derivatives/introduction/runbook.md` | `2026-12-15T06:00:14Z` | `2026-12-15T01:00:14-05:00` | 200 | 8,979 | `8a0887ea0867db6edf268f9606ba50a09a4d373a6919027d42b23f398b797c9b` |
| `https://www.coinbase.com/derivatives` | `2026-12-15T06:00:29Z` | `2026-12-15T01:00:29-05:00` | 200 | 607,252 | `fc8a0a269a611d005b4f82b041df1c8350afc4680a7a3ec87c94d2ab4be73272` |
| `https://www.coinbase.com/advanced-vip` | `2026-12-15T06:00:31Z` | `2026-12-15T01:00:31-05:00` | 200 | 672,464 | `821572ea54e9568a890795be800ca4f8c295aafdadc3d3d3ac27aa7b41adce34` |
| `https://help.coinbase.com/coinbase/derivatives/us-perpetual-futures-overview` (Astra's funding source; Cloudflare challenge) | `2026-12-15T06:00:33Z` | `2026-12-15T01:00:33-05:00` | 403 | 5,395 | `bfe8d807720134fd146d1fedca22382c69e78a5f7336874e0efb8dbd132ca27a` |
| `https://www.coinbase.com/sitemap-derivatives-en.xml` | `2026-12-15T06:00:34Z` | `2026-12-15T01:00:34-05:00` | 200 | 13,251 | `6843477ee86e9ab12129b1f369cb0c2384af8a24da8ede2bb6d3bcc238b0a30b` |
| `C/…/SSP___Binaries_CDE_Fee_Schedule_Update__3_.pdf` (linked from `/derivatives`; `Last-Modified` 2026-12-05) | `2026-12-15T06:00:53Z` | `2026-12-15T01:00:53-05:00` | 200 | 218,788 | `2bf72312424c95702d07834770a321840478e5be6246292fe3fc39296212d7f6` |
| `https://www.coinbase.com/derivatives/market-references` | `2026-12-15T06:00:54Z` | `2026-12-15T01:00:54-05:00` | 200 | 4,021,501 | `b7fa593aa92720ed84e8c8ab6435be89fd711cf4f3c480eae38ed41561ef8575` |
| `https://www.coinbase.com/derivatives/historical-data` (client-rendered; no readable text) | `2026-12-15T06:00:57Z` | `2026-12-15T01:00:57-05:00` | 200 | 294,437 | `cc690e452e57db0e9f8f66b127dbcde1c9ae0564d6862fcb1e2be4d120571597` |
| `https://www.coinbase.com/derivatives-trading/us-derivatives` | `2026-12-15T06:00:58Z` | `2026-12-15T01:00:58-05:00` | 200 | 877,977 | `454eddc535d3f138ec860113e6ced2ee1cbecb8f7e87cc7c47e310f0cd12fbd9` |
| `C/…/SSP___Binaries_CDE_Fee_Schedule_Update__4_.pdf` (linked from market references; `Last-Modified` 2026-12-07; **used**) | `2026-12-15T06:01:06Z` | `2026-12-15T01:01:06-05:00` | 200 | 218,395 | `e3be6f6665e79a7d08e619921bc289b7466566fd556abf21d90212205897b04a` |
| `C/…/CDE_Product_Reference_-_03_02_2026.pdf` (`Last-Modified` 2026-02-27) | `2026-12-15T06:01:08Z` | `2026-12-15T01:01:08-05:00` | 200 | 73,304 | `f4fa065d18d7a842a0f93d88ad42b73d2ae87af4ff3a9505544b8eec604e6a6a` |
| `C/…/CDE_Rulebook_December_2026_v.1.pdf` (111 pp; PDF created 2026-12-03, modified 2026-12-08) | `2026-12-15T06:01:10Z` | `2026-12-15T01:01:10-05:00` | 200 | 380,025 | `f9377835e1e66e0d2435b67f24e53c708d778120c82d618257e8dbe58fb8d86a` |
| `D/derivatives/udp/incrementals.md` | `2026-12-15T06:02:51Z` | `2026-12-15T01:02:51-05:00` | 200 | 18,438 | `b2f3bf3041b796f74c29ffa6f79f7033bb29325865d34a9878c1c193f3b60f9d` |
| `D/derivatives/udp/snapshots.md` | `2026-12-15T06:02:53Z` | `2026-12-15T01:02:53-05:00` | 200 | 14,412 | `f525858f00e527020727da03a1d421522d645b6917092bcb5258423f482f53a0` |
| `D/.well-known/search?q=perp style futures funding rate hourly interval CDE` (docs search API) | `2026-12-15T06:03:05Z` | `2026-12-15T01:03:05-05:00` | 200 | 42,087 | `feb2bcaa5c64cf47b1f45dd190a7a8c789fef696025440c54fd006ec24ee0e8f` |
| `https://www.coinbase.com/legal/cfm` (guess for CFM customer agreement) | `2026-12-15T06:03:23Z` | `2026-12-15T01:03:23-05:00` | 404 | 427,354 | `a62d4784d6332c7dc01c6cb5b7a6243931e28b7af29be75c05852a93ca88638b` |
| `https://www.coinbase.com/legal/futures-customer-agreement` (second guess) | `2026-12-15T06:03:25Z` | `2026-12-15T01:03:25-05:00` | 404 | 428,297 | `56abfb3295c4698e02653eceb58f58009d8b0fcd6ee78f6918a7a6269b8e4c28` |

Abbreviations: `D` is `https://docs.cdp.coinbase.com`; `AT` is `D/api-reference/advanced-trade-api`; `C/…` is
`https://assets.ctfassets.net/k3n74unfin40/<asset-id>/<hash>`, and the full URLs sit in the scratch log. Fee Schedule
Updates 3 and 4 differ only in naming and line layout. "Perp Style Futures" became "Perp Futures" for C50 and for the
five index perps (AIP, CHN, DEF, TEK, US5). Every fee figure is identical in both.

## 2. Terms

### 2.1 Coinbase Developer Platform Terms of Service ("Last modified: June 23, 2026"), verbatim

> "By using the Coinbase Developer Platform Tools (the "CDP Tools"), you are agreeing to these terms […] These terms
> are effective as of the first date that you use the CDP Tools."

> "The CDP Tools are the development applications, infrastructure tools, or other developer services provided by
> Coinbase […] including, but not limited to: any Coinbase application programming interface ("API") and any
> accompanying or related documentation, source code, smart contracts, executable applications, and other materials,
> data, or content obtained from, through or in connection with a Coinbase API […] These terms apply whether you use
> the CDP Tools for your internal purposes or to develop applications or other services for your end users."

> "CDP Tools License Grant. Coinbase grants you a limited, revocable, non-exclusive, non-transferable, and
> non-sublicensable license to access and use the CDP Tools and underlying content available at
> https://cdp.coinbase.com for authorized purposes subject to these terms and conditions."

> "9. Use Restrictions […] Unless otherwise agreed with Coinbase in writing, you shall not, and shall not encourage or
> authorize others to:
> Use the CDP Tools in any manner that is not expressly authorized by these terms. […]
> Use or access the CDP Tools for purposes of monitoring the availability, performance, or functionality of any of
> Coinbase's products and service or for any other benchmarking purposes. […]
> Collect, cache, aggregate, or store data or content accessed via the CDP Tools other than for purposes allowed under
> these terms. You may not share such data or content with third parties in any manner without Coinbase's prior
> written authorization. Further, you are strictly prohibited from recording data or content accessed via the CDP
> Tools through the use of any automated programs, software, or any other method of screen scraping."

> "Registration. You may be required to create an account to use certain CDP Tools subject to these terms."

**Reading.** The public endpoints `api.coinbase.com/api/v3/brokerage/market/*` are "a Coinbase API", and their
responses are "data … obtained from … a Coinbase API". The Terms attach on use, not on signup. Rank 7's capture plan,
"receipt-log all 14 contracts and spot references for 48 hours", is by definition recording API data with an automated
program, which section 9 "strictly" prohibits. Storage would also need a purpose "allowed under these terms", and none
is listed for research. The Terms contain no AI- or ML-specific clause: a search of the raw HTML for "artificial
intelligence", "machine learning", "crawl", "spider" and "data mining" found nothing. So this BLOCK rests on the anti-recording and anti-storage clauses, not on an AI ban as at
Kalshi.

The documentation's "A JWT is not required" (section 3) describes access control, not a licence. Where the two
conflict, the use-triggered Terms govern. Whether an anonymous caller is bound at all is a legal question this audit
does not settle. Either way, the terms **do not explicitly permit** automated read-only polling, which is the bar for
a `venue/sources.toml` certificate. That is why no market endpoint was called and no stanza is proposed.

### 2.2 CDE Rulebook (December 2026 v.1), Rule 1003 "Market Data", verbatim

> "(a) All Participants and all employees, agents, vendors, and other Persons affiliated with the foregoing understand
> and acknowledge that the Exchange has a proprietary interest in: (1) the price and quantity data from each and every
> Transaction […] (2) the price and quantity data for each and every bid and offer […] (3) the Daily Settlement Price
> of each Contract; (4) any data and information derived from (1), (2) and (3) […]
> (b) Participants may not distribute, sell or retransmit information displayed on the Exchange Trading System to any
> third party. Notwithstanding the foregoing, Participants may distribute, sell or retransmit market data pursuant to a
> duly executed market data agreement."

This binds Participants, and a CFM customer trades through CFM, the FCM. The Rule shows that a licence route exists, a
market data agreement, but none is publicly granted.

### 2.3 User Agreement (US, "Last updated: November 18, 2026") and Prohibited Use Policy

The US User Agreement was searched for scraping, robots, automated access, AI/ML and data-licence terms. It has none
of these. It governs account holders. Its Advanced Trading appendix routes fees to the Trading Rules and says "You may
not sell, lease, furnish, or otherwise permit or provide access to your Trading Account to any other entity". The
raw HTML of the Prohibited Use Policy has no scraping, crawling, data-mining or AI terms. Its closest clause is
"Abusive Activity: Actions which impose an unreasonable or disproportionately large load on our infrastructure, or
detrimentally interfere with, intercept, or expropriate any system, data, or information". A low-rate poller would not
obviously breach it, but it grants nothing. The CFM
futures customer agreement, which governs futures accounts, **could not be located**: two guessed URLs returned 404,
and the help centre is behind a Cloudflare challenge.

### 2.4 robots.txt

- `www.coinbase.com`: `User-Agent: *` disallows `/oauth/`, `/signup-interstitial`, `/join/`, `/spot/*`,
  `/advanced-trade/spot/`, `/converter/*/*?currencyPage*`, `/price/*?locale*`, `/partner/`, `/lp/` and
  `/cookie-preferences` (with locale-prefixed variants). It allows `/.well-known/`. It lists
  `sitemap-derivatives-index.xml` among its sitemaps. `/derivatives`, `/derivatives/market-references`,
  `/derivatives-trading/` and `/advanced-vip` are **not** disallowed.
- `docs.cdp.coinbase.com` (complete): `User-agent: *` / `Content-Signal: ai-train=yes, search=yes, ai-input=yes` /
  `Disallow: /cdn-cgi/` / `Allow: /_next/image` / `Disallow: /_next/` / `Sitemap: …/sitemap.xml`. The docs pages also
  carry an `agent:` front-matter block pointing agents to a search API. The documentation explicitly signals
  `ai-input=yes`. That covers the docs only, not market data.
- `api.coinbase.com/robots.txt`: 404 (`404 page not found`). `api.exchange.coinbase.com/robots.txt`: 401
  (`{"message":"Unauthorized."}`). A missing robots.txt does not permit anything that the Terms in section 2.1
  forbid.
- `help.coinbase.com`: 403, Cloudflare `cf-mitigated: challenge`. Not attempted further.

## 3. API surface (from documentation only; no endpoint called)

REST (`D/coinbase-app/advanced-trade-apis/rest-api.md`), verbatim: "Public market data for spot crypto and US
futures." The public endpoints listed are `GET /time`, `/market/product_book`, `/market/products`,
`/market/products/{product_id}`, `…/candles` and `…/ticker`. The page continues: "A JWT is not required." "Public
responses are cached for 1 second. For live data, use the WebSocket, send `cache-control: no-cache`, or call the
private product endpoints." In the OpenAPI spec, the global `security` is `ApiKey`/`OAuth2`, and `/market/*`
operations override it with `security: []`. `list-public-products` notes "If omitted, only SPOT products are
returned" for `product_type`.

WebSocket (`websocket-endpoints.md`), verbatim: "Public market data for spot crypto and US futures." The public URL is
`wss://advanced-trade-ws.coinbase.com`, with channels `heartbeats`, `candles` ("five-minute buckets, updated every
second"), `status`, `ticker`, `ticker_batch`, `level2` and `market_trades` ("batched over the last 250 ms"). Notes: "A
JWT is not required." "Most channels close within 60-90 seconds when no updates arrive." The private URL is
`wss://advanced-trade-ws-user.coinbase.com`, with channels `user` and `futures_balance_summary`, and "A CDP JWT is
required". The older `websocket-overview.md` still shows `jwt` in every subscribe example and says "Most channels are
now available without authentication." The endpoints page is the newer statement.

CDE's own APIs (FIX 4.4, SBE, UDP multicast, and a REST spec whose server is `api.exchange.fairx.net`) are
member/FCM-facing: firm positions, kill switch, block trades. They need exchange connectivity through a clearing FCM.
They are not a retail data path.

## 4. Fees (G2)

**CFM (FCM) commission**, from `coinbase.com/advanced-vip`, "Fee Levels" table. These are futures-volume rates:

| Level | 30d futures volume | Futures maker | Futures taker |
|---|---|---:|---:|
| Intro | ≥ $0 | 0.0950% | 0.1000% |
| Advanced 1 | $100K | 0.0650% | 0.0800% |
| Advanced 2 | $500K | 0.0550% | 0.0700% |
| Advanced 3 | $2.5M | 0.0450% | 0.0700% |
| VIP 1 / VIP 2 | $10M / $25M | 0.0450% / 0.0250% | 0.0500% / 0.0500% |
| VIP 3 → VIP 8 | $100M → $5B | 0.0150% → 0.0050% | 0.0400% → 0.0100% |

Footnote, verbatim: "* Futures also carry $0.15/contract; unchanged in Sep — subsequent update Oct." The US
derivatives page adds: "³ This does not include a $0.15 charge per contract to cover exchange, NFA, and clearing
fees." and "Enjoy volume-based fees as low as 0.005% maker.³"

**CDE exchange fee** (`Fee Schedule`, "Effective Trade Date December 9th, 2026"), verbatim: "Coinbase Derivatives …
charges exchange trading fees per side (both buy and sell) per contract." "Coinbase Derivatives does not charge
exchange settlement fees or exchange membership fees." "Participants accessing Coinbase Derivatives through a
third-party FCM may be charged separate brokerage, clearing, or commission fees by their FCM that vary from this
schedule." The altcoin group includes all 14 Rank 7 symbols: LCP, DOP, XLP, LNP, HEP, SLP, XPP, SUP, ZEC, AVE, ENA,
NER, BNB and HYP. It is charged per side as follows:

| Market Maker electronic | MM block | Non-Professional electronic | NP block | Professional electronic | Pro block |
|---:|---:|---:|---:|---:|---:|
| $0.07 | $0.01 | $0.10 | $0.01 | $0.10 | $0.01 |

The BTI/ETI group is charged $0.45/$0.75. Under the schedule's definition, a Non-Professional must be "Not using a
fully automated order generating computer system". An agent-driven strategy would therefore be Professional, but the
fee is the same $0.10 for these products. Rule 907: "Clearing fees … may be incorporated into the Exchange Fees
assessed pursuant to Rule 306."

**What the $0.15 means in bp.** Assume $0.15 is charged per side, as the exchange's own component is. Then the
round-trip fixed charge is $0.30 per contract, which is **3000 / N bp**, where N is the USD notional of one contract.
At $0.30 per round trip it would be 1500 / N bp, half that. Astra's assumed "3–16 bp fixed-contract charges" therefore
requires N between $1,875 and $10,000. The break-even underlying price is shown below. This audit fetched no prices.
Compare each threshold with your own pre-window reference price.

| Symbol | Contract | Tick (price / $) | Underlying price for fixed RT = 16 bp (N = $1,875) | … = 10 bp (N = $3,000) |
|---|---|---|---:|---:|
| SLP | 5 SOL | 0.01 / $0.05 | $375 | $600 |
| XPP | 500 XRP | 0.0001 / $0.05 | $3.75 | $6.00 |
| LCP | 5 LTC | 0.01 / $0.05 | $375 | $600 |
| ZEC | 1 ZEC | 0.05 / $0.05 | $1,875 | $3,000 |
| HYP | 10 HYPE | n/a* | $187.50 | $300 |
| AVE | 5 AAVE | 0.01 / $0.05 | $375 | $600 |
| LNP | 50 LINK | 0.001 / $0.05 | $37.50 | $60 |
| NER | 500 NEAR | 0.0001 / $0.05 | $3.75 | $6.00 |
| SUP | 500 SUI | 0.0001 / $0.05 | $3.75 | $6.00 |
| XLP | 5,000 XLM | 0.00001 / $0.05 | $0.375 | $0.60 |
| ENA | 5,000 ENA | 0.00001 / $0.05 | $0.375 | $0.60 |
| DOP | 5,000 DOGE | 0.00001 / $0.05 | $0.375 | $0.60 |
| HEP | 5,000 HBAR | 0.00001 / $0.05 | $0.375 | $0.60 |
| BNB | 1 BNB | n/a* | $1,875 | $3,000 |

\* HYP and BNB were listed after the 2026-03-02 Product Reference, so their tick is not in a fetched primary source.
Their contract sizes come from the CFM product table.

An illustrative example, not an observation: if SOL traded at $150, an SLP contract would be $750 notional. Fixed
charges would then be **40 bp per round trip**, on top of 20 bp Intro taker commission. One $0.05 tick would be
6.7 bp. So the Astra cost band "28–56 bp" holds only for contracts whose notional is around $2k or more. For the
nano-sized altcoins it is probably understated by a multiple. This matters for G2 even if G1 and G3 were resolved.

**Funding.** CDE documents a per-instrument `FundingIntervalMinutes` (UDP) and `FundingInterval` (9002), "Time in
minutes between funding periods", plus FIX funding entries `t`, `p`, `f`, `m`, `k`. Advanced Trade exposes
`funding_interval`, `funding_rate` and `funding_time` on `FutureProductDetails`. **The hourly figure itself is
unverified.** Astra's source, the help-centre "US perpetual futures overview", returned 403, and none of the CDE docs
fetched states 60 minutes. The docs-search hit for "hourly funding" is the Deribit-based Global Derivatives method
`public/get_funding_rate_history`, which is a different venue. Daily settlement for crypto contracts is at 3:00 PM CT
(Rule 906(b)(ii)). The 24x7 trade date rolls at 4:00 PM CT. Price limits: "a 10% price fluctuation limit based on a
reference price calculated from the last 60 seconds of each hour, entering a 2-minute Halt state if limits are
reached" (market-hours page).

## 5. The kill question (G3): open-interest cadence

**Exchange-native definition, from three independent CDE documents:**

1. UDP periodic snapshots, `End of Snapshot` message, verbatim: "`OpenInterest` | int32 | 4 | 140 | The total open
   interest for the market at the close of the prior trading session". The UDP incrementals feed also has an
   `Open Interest (42)` message with a single `Quantity` field and no time-of-measurement field.
2. FIX Market Data `MarketDataSnapshotFullRefresh (35=W)`, tag 5796 `TradingReferenceDate`, verbatim: "Usually the
   current trading date, except for open interest and closing price (which is usually previous trading date)." Open
   interest is `MDEntryType (269) = C`.
3. Rulebook Rule 906, verbatim: "For each Contract, the Exchange shall publish a Daily Settlement Price, and on the
   Contract's expiration, a Final Settlement Price, and information regarding volume, open interest and opening and
   closing ranges." Rule 909(c): the Clearing Firm "must accurately report to the Exchange and the Clearing House …
   open interest". That obligation is about clearing-firm position reporting, which this audit takes to be an
   end-of-day process. The rule text does not say so.

So CDE's open interest is a **prior-session-close figure**, refreshed once per trade date: daily, after the 4:00 PM CT
roll and clearing. That is the standard futures-exchange convention, and here it is stated explicitly.

**Advanced Trade's `open_interest`.** In `advanced-trade-spec.yaml`, `FutureProductDetails.open_interest` is `type:
string`, with no description, no unit and no as-of timestamp. Its neighbours `settlement_price` ("The most recent
official settlement price") and `funding_time` are documented, but it is not. No Advanced Trade WebSocket channel
carries open interest: the AsyncAPI property names include none, and the public channels are price, book, trade,
candle and status channels. Nothing documents that Coinbase recomputes intraday OI from CFM's own book. Even if it
did, it would be CFM's customer slice, not exchange OI.

**Verdict: KILL as specified.** Astra's #1 kill trigger is "Reject if OI is effectively daily". Primary documentation
says it is daily, so the trigger fires. The residual uncertainty is narrow: whether the retail-API field is a
different, intraday quantity. It cannot be tested without calling an endpoint that G1 blocks. If the human later
licenses access, one could poll `open_interest` twice an hour apart and see whether it moves between trade-date rolls.
That would test the residual, but it would not revive the design unless the field moves intraday **and** is defined.

Consequence for N_eff: Astra's 483 assumed 8 three-hour blocks per day. With daily OI, OI-conditioned decisions drop
to at most one per day, so N_eff falls to about 483 / 8 ≈ 60. That is far below the 582 Confirmation Wall bar,
before even counting the cost revision in section 4.

## 6. Contracts, margin and liquidation (G4)

All 14 Rank 7 symbols appear as `https://www.coinbase.com/futures/<SYM>-20DEC30-CDE` in `sitemap-derivatives-en.xml`:
SLP, XPP, LCP, ZEC, HYP, AVE, LNP, NER, SUP, XLP, ENA, DOP, HEP and BNB. Other `-20DEC30-CDE` perps listed there are
BIP, ETP, BCP, AVP, ADP, POP, SHP, OND, PEP and PAU. Equity-index perps use `-19DEC30-CDE` (TEK, US5, AIP, DEF,
CHN). The sitemap is a website listing, not the API.

| Symbol | Contract size (CFM table) | CFM max leverage | Indicative IM long / short (clearing house, % of notional) | Hours |
|---|---|---:|---|---|
| SLP | 5 Solana | 5x | 29.30% / 44.83% | 24x7 |
| XPP | 500 XRP | 5x | 29.88% / 45.28% | 24x7 |
| LCP | 5 Litecoin | 4x | 29.43% / 42.39% | 24x7 |
| ZEC | 1 Zcash | 4x | 42.95% / 78.57% | 24x7 |
| HYP | 10 HYPE | 5x | 29.92% / 43.87% | 24x7 |
| AVE | 5 AAVE | 4x | 34.31% / 53.54% | 24x7 |
| LNP | 50 Chainlink | 5x | 25.77% / 35.15% | 24x7 |
| NER | 500 NEAR | 5x | 30.60% / 44.92% | 24x7 |
| SUP | 500 SUI | 4x | 30.93% / 45.46% | 24x7 |
| XLP | 5,000 Stellar | 4x | 22.43% / 30.99% | 24x7 |
| ENA | 5,000 Ethena | 4x | 30.86% / 45.59% | 24x7 |
| DOP | 5,000 Dogecoin | 4x | 41.58% / 73.12% | 24x7 |
| HEP | 5,000 Hedera | 4x | 31.50% / 49.04% | 24x7 |
| BNB | 1 BNB | 4x | 30.56% / 50.80% | 24x7 |

The margin-table caption, verbatim: "indicative maximum initial margin (IM) percentages … as provided by Nodal Clear,
which provides clearing services for Coinbase Derivatives", and "vary based on direction … do not factor in potential
offsets via portfolio margining … will fluctuate". "The rates below are estimated hedge rates." The page's dollar IM
column was deliberately not copied (see the header). The CFM page says "up to 10x for crypto contracts" in general;
the per-product column above is what applies to these 14.

**Liquidation (CFM).** Only the Advanced Trade schema definitions are available. `liquidation_threshold`: "When your
available funds for collateral drop to the liquidation threshold, some or all of your futures positions will be
liquidated". `liquidation_buffer_amount`: "If your liquidation buffer amount reaches 0, your futures positions and/or
open orders will be liquidated". Margin windows are `INTRADAY`, `OVERNIGHT`, `WEEKEND` and `TRANSITION`, with
separate `intraday_margin_rate` and `overnight_margin_rate` per product. The CFM liquidation procedure, the order
types it uses, and any auto-deleveraging are **unverified**: the customer agreement was not located and the help centre
is challenge-gated.

**Mechanism relevance.** These are CFTC-regulated, FCM-cleared futures. Liquidation is an FCM margin action on the
customer's account, not a venue-wide insurance-fund or ADL engine of the kind offshore perps use. Leverage is capped
at 4–5x on these altcoins. Hourly 10% price bands with 2-minute halts damp cascades. All three facts weaken the
"forced deleveraging" mechanism relative to offshore venues. This is a qualitative reading of the documents above, not
a tested claim.

## 7. Recommendations

1. **Do not add `[coinbase]` to `venue/sources.toml`.** It was not added, and no stanza is proposed. Automated
   capture of Coinbase API data for research needs a human decision under CLAUDE.md. That could mean written
   authorisation from Coinbase, or a CDE market data agreement under Rule 1003(b). A worker should not decide it.
2. **Retire Rank 7 as specified** (KILL on G3). If a variant is wanted, it must be one that does not need intraday OI:
   for example, daily OI changes against daily returns. Expect N_eff of about 60 per 90 days and recompute costs with
   the section 4 formula. Such a variant still needs G1 cleared first.
3. **Correct the Astra cost stack.** The "3–16 bp fixed-contract charges" figure holds only for contracts of about
   $1.9k–$10k notional. For nano contracts, fixed fees can be several times that.
4. **Flag for the coordinator.** The Astra Run 2 row says "Verified 14 relevant product listings and snapshot spreads
   of approximately 2.6–11.1 bp" and links the public product and book endpoints. If that verification was a live
   call during the run, it would have been an automated access of the kind section 2.1 restricts, made inside the
   forward window. This audit has no evidence either way. It only notes that the run's claim implies such access.

## 8. Limitations and remaining uncertainty

- Not read: the CFM futures customer agreement and fee disclosure, the help-centre perpetual-futures overview (403),
  the derivatives historical-data page (client-rendered, no text), and CDE Chapter 11 contract specifications ("[UNDER
  SEPARATE COVER]" in the rulebook). The hourly funding interval, the split of the $0.15 per contract, its per-side
  versus per-round-trip basis, and the CFM liquidation procedure all remain **unverified**.
- G3 rests on CDE exchange documents. The Advanced Trade `open_interest` field is undocumented and was not observed.
  It could in principle differ from exchange OI. Testing that needs an endpoint call that G1 blocks.
- HYP and BNB ticks are missing from the fetched Product Reference (dated 2026-03-02, before those listings).
- Whether an anonymous HTTP caller is bound by the CDP Terms' use-triggered acceptance is a legal question. This audit
  applies the conservative reading, as the Kalshi audit did.
- The CDP Terms define CDP Tools to include "accompanying or related documentation". This audit read documentation
  pages with an automated client. They were fetched under the licence to "access and use … underlying content
  available at https://cdp.coinbase.com", and `docs.cdp.coinbase.com` signals `ai-input=yes`. The bodies stay in
  scratch, and only hashes and short quotations are committed. The human may want to confirm that this use of the
  docs is acceptable going forward.
