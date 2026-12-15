# Kalshi · Gate 1 primary-source audit (terms, fees, API, weather and tennis settlement rules)

2026-12-15 (`05:17:28` to `05:24:18 UTC`, i.e. `00:17:28` to `00:24:18 EST`), worker W13 (Claude Opus 5.5).
Read-only fetches of public policy documents, robots.txt files, API documentation, public S3 bucket listings and
contract-rule PDFs. It serves Astra Run 1 Rank 7 (tennis feasible-score portfolios), Rank 9 (Study D weather pivot) and
Astra Run 2's event-market candidates.

**What was not done.** No request was sent to any Trade API endpoint (`api.elections.kalshi.com/trade-api/...` or
`external-api.kalshi.com/trade-api/...`), REST or WebSocket. Section 2.1 explains why: the Developer Agreement says
that using the API at all counts as accepting it. No market, price, orderbook, trade, outcome or settlement data was
fetched. This session falls inside the forward window `[2026-11-01, 2027-01-31)`. `data/holdout/` and `~/embargo/` were
not accessed. There was no spend, no VPN or proxy, no login, and no attempt to get past the Vercel bot checkpoint on
`kalshi.com`.

Every request carried `User-Agent: moneymachine-research-probe contact@example.com` and `Accept-Encoding: identity`,
and `curl -L` followed redirects (none happened). Hashes are SHA-256 of the response body as received. The bodies sit
in the job scratch directory and are **not committed**. PDF text was extracted with `pdftotext -layout` (nixpkgs
`poppler-utils`).

## 0. Verdicts

| # | Question | Verdict | Basis |
|---|---|---|---|
| G1 | Automated read-only polling of the public REST API as a research source (`venue/sources.toml` `[kalshi]`) | **BLOCK** | The Developer Agreement binds anyone who accesses the API. It requires membership, limits use to "a members own trading", and bans storing data except for that purpose (section 2.1). The Data Terms add bans on robots and AI use. The docs' "no authentication required" quick start grants no licence and conflicts with the Agreement. **`venue/sources.toml` was left untouched.** |
| G2 | WebSocket market data | **BLOCK** | Every WebSocket connection needs an authenticated handshake, which needs an API key and so a Kalshi account (section 3.3). |
| G3 | Exact current fee schedule (maker/taker formulas, volume tiers, series schedules) | **BLOCKED (not retrievable)** | `kalshi.com/docs/kalshi-fee-schedule.pdf` returns HTTP 429 from a Vercel challenge. Only partial primary evidence was found: the OpenAPI fee-type definitions and the 2022 CFTC fee filing (section 4). The current formula, maker multiplier base and per-series multipliers are **unverified**. |
| G4 | Rank 9 weather pivot settlement rule | **BLOCK as specified; fixable** | `CHIHIGH` settles on the NWS Daily Climate Report for **Chicago Midway**, not O'Hare (KORD). The Phase 1 plan's KORD-specific framing is wrong. The day is midnight-to-midnight local standard time, which for Chicago is exactly 06Z–06Z all year (section 5). Not verified: that the live `KXHIGHCHI` series points to `CHIHIGH`. |
| G5 | Rank 7 tennis cross-contract guarantee | **BLOCK for "guaranteed" framing; Conditional otherwise** | The retirement rules differ across the three contracts. SETSCORE settles to **last fair price**. GAMEDIFF and TOTALGAMES settle on a **minimum-further-games completion** basis where they can, and to last fair price otherwise. TOTALGAMES contradicts itself. Walkovers go to last fair price in all three. So the identity "2–0 ⇒ total + differential ≥ 24" fails exactly when legs settle at Exchange-discretionary prices (section 6). |

## 1. Fetch log

| URL | Retrieved (UTC) | EST | HTTP | Bytes | SHA-256 |
|---|---|---|---:|---:|---|
| `https://kalshi.com/robots.txt` | `2026-12-15T05:17:28Z` | `2026-12-15T00:17:28-05:00` | 429 | 25,209 | `8afc3ff66cc5774186499b2c7dea7658a61a8a5b3be51fb2368e492e14a50f42` |
| `https://docs.kalshi.com/robots.txt` | `2026-12-15T05:17:30Z` | `2026-12-15T00:17:30-05:00` | 200 | 171 | `caf935fad851d553682d0cf6a33eebce7a8915dd723b1db13df04bca9012e536` |
| `https://api.elections.kalshi.com/robots.txt` | `2026-12-15T05:17:31Z` | `2026-12-15T00:17:31-05:00` | 404 | 0 | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` |
| `https://trading-api.readme.io/robots.txt` (legacy docs host) | `2026-12-15T05:17:32Z` | `2026-12-15T00:17:32-05:00` | 200 | 25 | `efdb5938a9736727f5cce2b60355588e4fa541d19d022d222d8a09b8efd5dcce` |
| `https://kalshi-public-docs.s3.amazonaws.com/Kalshi-Developer-Agreement.pdf` | `2026-12-15T05:17:34Z` | `2026-12-15T00:17:34-05:00` | 200 | 125,685 | `9d3e33685c0f0a88d23895685107975b0745283aac96f8bf7d202f5ae4dc1fa6` |
| `https://kalshi-public-docs.s3.amazonaws.com/kalshi-data-terms-of-service.pdf` | `2026-12-15T05:17:35Z` | `2026-12-15T00:17:35-05:00` | 200 | 52,287 | `d19a0f94ffd65aa51eccb80cc8c9a06fb842478c5bf4cbd5a31ec51dd0a3966f` |
| `https://kalshi.com/docs/kalshi-fee-schedule.pdf` | `2026-12-15T05:17:36Z` | `2026-12-15T00:17:36-05:00` | 429 | 25,209 | `f3da03d7a487eb7aa51f29c1318244bca37bfb15d50492395a5e4cec98050831` |
| `https://kalshi-public-docs.s3.amazonaws.com/contract_terms/TENNISSETSCORE.pdf` | `2026-12-15T05:17:37Z` | `2026-12-15T00:17:37-05:00` | 200 | 32,129 | `fe3db1bb45fa52dc3433e3297250a664152bcc77f8e138d1fb1451e012c658b4` |
| `https://assets.kalshi.com/contract_terms/TENNISGAMEDIFF.pdf` | `2026-12-15T05:17:39Z` | `2026-12-15T00:17:39-05:00` | 200 | 45,658 | `9cc75b20872a3be8b4bb81c201523d04c36acad0f022d7d073e9a3d1e13ff9bc` |
| `https://kalshi-public-docs.s3.amazonaws.com/contract_terms/TENNISTOTALGAMES.pdf` | `2026-12-15T05:17:40Z` | `2026-12-15T00:17:40-05:00` | 200 | 33,532 | `5c50bbe09f6832900d73eaaac9c0601d2fc88c175bd3cba0184d6a6a072799a4` |
| `https://docs.kalshi.com/llms.txt` | `2026-12-15T05:18:22Z` | `2026-12-15T00:18:22-05:00` | 200 | 82,830 | `889cdd587ed5795a1ab47b42817c5890db283d110edc42829771bf95f39aad08` |
| `https://docs.kalshi.com/sitemap.xml` | `2026-12-15T05:18:24Z` | `2026-12-15T00:18:24-05:00` | 200 | 45,267 | `e39cd0e9dc0595fd35909f550f0c091fc27d4272bbbb0e1c52e0b275524e2b3e` |
| `https://docs.kalshi.com/getting_started/rate_limits.md` | `2026-12-15T05:18:32Z` | `2026-12-15T00:18:32-05:00` | 200 | 16,026 | `4f82e39dcabe405d51a98f3161df3fca4f8e64422386559993fab73dc3ebe843` |
| `https://docs.kalshi.com/getting_started/fee_rounding.md` | `2026-12-15T05:18:33Z` | `2026-12-15T00:18:33-05:00` | 200 | 4,490 | `58c87b739de6e64bb6a6cce8acff13d5c0f2fc1a4e6a314339edaae2f1ad0e18` |
| `https://docs.kalshi.com/getting_started/quick_start_market_data.md` | `2026-12-15T05:18:34Z` | `2026-12-15T00:18:34-05:00` | 200 | 9,444 | `433af9d6b8695433605075c7da8694385cdb79c6feb6e58ca42554c4ff5a42c2` |
| `https://docs.kalshi.com/getting_started/quick_start_websockets.md` | `2026-12-15T05:18:36Z` | `2026-12-15T00:18:36-05:00` | 200 | 19,850 | `3255ffb4a579eddd0c7ddaac1e5ae8e0c58c77782d080396477367d0fcb73540` |
| `https://docs.kalshi.com/getting_started/historical_data.md` | `2026-12-15T05:18:37Z` | `2026-12-15T00:18:37-05:00` | 200 | 6,679 | `0b99865be89ed158e8614c1b5a5c9eac30df4398d233f44fa8a889169c090ded` |
| `https://docs.kalshi.com/getting_started/quick_start_authenticated_requests.md` | `2026-12-15T05:18:38Z` | `2026-12-15T00:18:38-05:00` | 200 | 8,263 | `31e453f33241267b6c7688e22dd69412ec1a151b6e79f3a04fa7da25a32f80f2` |
| `https://kalshi-public-docs.s3.amazonaws.com/?list-type=2&max-keys=1000` (bucket listing, page 1) | `2026-12-15T05:19:03Z` | `2026-12-15T00:19:03-05:00` | 200 | 276,978 | `f77c6b7f03e0058955a9a9a47cbee61f22dda15e51b71fca86a5a6992074459a` |
| `https://docs.kalshi.com/openapi.yaml` (Trade API manual endpoints, `version: 3.40.0`) | `2026-12-15T05:19:05Z` | `2026-12-15T00:19:05-05:00` | 200 | 546,017 | `331216b0c0587e505d235e87b0490fcf6ed6e9e32fa316621590351d7d04c03c` |
| `https://docs.kalshi.com/asyncapi.yaml` | `2026-12-15T05:19:07Z` | `2026-12-15T00:19:07-05:00` | 200 | 262,371 | `0e23f347fb50a477a6a4efe8eeac8640caa8a02a89bc2a15f677b8c59647ba39` |
| `.../contract_terms/HIGH.pdf` (2021 NYC-only contract) | `2026-12-15T05:20:21Z` | `2026-12-15T00:20:21-05:00` | 200 | 28,321 | `ab06efae28402e752f828b6fb1938e5ee8e21a26a57861ac24eb55c0ea24eb26` |
| `.../contract_terms/HIGHTEMP.pdf` | `2026-12-15T05:20:22Z` | `2026-12-15T00:20:22-05:00` | 200 | 15,700 | `32fad59c30f24c4a93eb615bfb40f0bed88a169c8aced6537e670dc6a96c62cc` |
| `.../contract_terms/TEMP.pdf` (GISS annual; not relevant) | `2026-12-15T05:20:24Z` | `2026-12-15T00:20:24-05:00` | 200 | 44,609 | `7fd0e33f7a918cb17f6fe01bf83e6d13b1aa48b461d0934d7f9eace507f4f9e9` |
| `https://kalshi-public-docs.s3.amazonaws.com/kalshi-member-agreement_v1.2.pdf` (2021) | `2026-12-15T05:20:25Z` | `2026-12-15T00:20:25-05:00` | 200 | 154,408 | `b9f84464c7825146521c8416a5790be049a5958993131281168352122e3710f0` |
| `...?list-type=2&prefix=rulebook` / `Kalshi%20Rulebook` / `kalshi-rule` (all empty) | `05:20:27Z`–`05:20:30Z` | `00:20:27`–`00:20:30-05:00` | 200 | 257 / 264 / 260 | `00c781db…` / `2361521d…` / `b218f89d…` |
| `.../contract_terms/CHIHIGH.pdf` | `2026-12-15T05:21:11Z` | `2026-12-15T00:21:11-05:00` | 200 | 29,210 | `dbf3f29cd7b41f4de527e7892117cd0131b0efe9652afcc709b8170816e78d22` |
| `.../contract_terms/AUSHIGH.pdf` | `2026-12-15T05:21:12Z` | `2026-12-15T00:21:12-05:00` | 200 | 26,477 | `d280b70d00b93d972fcf739e07fd5712f32d08de9151f3abf03c2ce723c0bb94` |
| `.../contract_terms/DENHIGH.pdf` | `2026-12-15T05:21:13Z` | `2026-12-15T00:21:13-05:00` | 200 | 39,689 | `8bb2704826d66fb7d6b21380c7c2c92c57d595aa9398af90c1d163711f01dfa0` |
| `.../contract_terms/HOUHIGH.pdf` | `2026-12-15T05:21:15Z` | `2026-12-15T00:21:15-05:00` | 200 | 28,318 | `29c905bc878a46352bfdcbeef7330f7dad5f2153ff8ced9c6a50aca8f41fea0b` |
| `.../contract_terms/LAHIGH.pdf` (first try: TCP reset, no body) | `2026-12-15T05:21:16Z` | `2026-12-15T00:21:16-05:00` | — | — | — |
| `.../contract_terms/LAXHIGH.pdf` | `2026-12-15T05:21:17Z` | `2026-12-15T00:21:17-05:00` | 200 | 27,728 | `1f18a7e590a5afcb8b38bca89c1190afd1d50b9e11258c5fcad39b1cb9a19ab7` |
| `.../contract_terms/MIAHIGH.pdf` | `2026-12-15T05:21:19Z` | `2026-12-15T00:21:19-05:00` | 200 | 26,472 | `3e23a434b78491903d7a9e857b2c9f08a555a347861245e04d5d7e62984298d0` |
| `.../contract_terms/PHILHIGH.pdf` | `2026-12-15T05:21:20Z` | `2026-12-15T00:21:20-05:00` | 200 | 39,222 | `d5ac970f6ab185ec47287de6592d1a263ad55af7cb57d05f71a0843d64ee2649` |
| `.../contract_terms/NHIGH.pdf` | `2026-12-15T05:21:22Z` | `2026-12-15T00:21:22-05:00` | 200 | 29,193 | `3e30bc0319800051b17db6a7887dbcb5765349539237acedb792b2f69df86684` |
| `.../contract_terms/NHIGHD.pdf` | `2026-12-15T05:21:23Z` | `2026-12-15T00:21:23-05:00` | 200 | 29,921 | `2b515c2cf521ffffa895f306bad589b026a7f916fa375c7d097448c660e02590` |
| `.../contract_terms/USHIGH.pdf` | `2026-12-15T05:21:24Z` | `2026-12-15T00:21:24-05:00` | 200 | 37,435 | `16e9e44cd4655832c78e488e68721ae3b19b4b1fd507cbb41ae3f51d435a61cb` |
| `.../contract_terms/CITYTEMP.pdf` | `2026-12-15T05:21:26Z` | `2026-12-15T00:21:26-05:00` | 200 | 39,255 | `f6cba1af6e90bb4367e78c7fae8f2f0362bad518c47793e7f821556a6b1a9dde` |
| `.../contract_terms/MAXTEMP.pdf` | `2026-12-15T05:21:27Z` | `2026-12-15T00:21:27-05:00` | 200 | 26,103 | `f9dc6ae36999b7471d24a4bc5b8af16304d4686199f8708ddeef9e48d4a92a1e` |
| `.../contract_terms/LOCALTEMPERATURE.pdf` | `2026-12-15T05:21:29Z` | `2026-12-15T00:21:29-05:00` | 200 | 33,818 | `47aa723de050ece6aad8267a0584c5025fb4fe41c3ad454e6815d2f9fd2d1938` |
| `.../contract_terms/CITYLOW.pdf` (first try: TCP reset, no body) | `2026-12-15T05:21:30Z` | `2026-12-15T00:21:30-05:00` | — | — | — |
| `.../contract_terms/LAHIGH.pdf` (retry) | `2026-12-15T05:21:37Z` | `2026-12-15T00:21:37-05:00` | 200 | 25,664 | `c2473744199463037a0b3812507c0fe85a156dc1cdc9a6e87312a46bfe07adc4` |
| `.../contract_terms/CITYLOW.pdf` (retry) | `2026-12-15T05:21:41Z` | `2026-12-15T00:21:41-05:00` | 200 | 25,821 | `c8341814b137a422495a89d75aa22e55cbd53e2e5bc6a34f464ee518a59db691` |
| `https://www.weather.gov/media/directives/010_pdfs/pd01010004curr.pdf` (NWSI 10-1004, June 5 2025) | `2026-12-15T05:22:18Z` | `2026-12-15T00:22:18-05:00` | 200 | 1,484,794 | `4d26e5f914a9062274aa3d3cfe8473448c20a9136645c632568e3307cbdb5ebe` |
| `https://www.kalshi.com/robots.txt` | `2026-12-15T05:22:20Z` | `2026-12-15T00:22:20-05:00` | 429 | 25,202 | `b86689a5196322d240d3715375efbd970b43e9764925995603f9f094a7b13280` |
| `https://kalshi-public-docs.s3.amazonaws.com/kalshi-member-agreement.pdf` (S3 `LastModified` 2025-10-10) | `2026-12-15T05:23:32Z` | `2026-12-15T00:23:32-05:00` | 200 | 197,914 | `70b3bdaea91879e650713600eb65f6f3353c0e27511768e0d579fb21945ed699` |
| `.../regulatory/product-certifications/CHIHIGH.pdf` (2021 self-certification) | `2026-12-15T05:24:01Z` | `2026-12-15T00:24:01-05:00` | 200 | 175,217 | `473beb8ab33841295e8252a14c67e440d88ebab7a674c203ff37c37b58e77a4b` |
| `.../regulatory/notices/Kalshi%20Fee%20Schedule%20Filing%20for%20Posting.pdf` (PDF created 2022-09-09) | `2026-12-15T05:24:11Z` | `2026-12-15T00:24:11-05:00` | 200 | 989,601 | `254ad33c665d3a2105632bfb8d2fdf52fbd5020fc0c0b9dffc7c74fc0f0afce3` |
| `.../regulatory/notices/CHIHIGH%20amendments.pdf` | `2026-12-15T05:24:14Z` | `2026-12-15T00:24:14-05:00` | 200 | 188,278 | `728d771c92e994871924cbb112e09d7ff64028b53b7740fdf4f87f661659a4e5` |
| `.../regulatory/notices/CHIHIGH%20Time%20Amendment%20for%20posting.pdf` | `2026-12-15T05:24:16Z` | `2026-12-15T00:24:16-05:00` | 200 | 253,214 | `048758531af6438e5ede32db2c42757bcbfded8df778b10576bd0e4f617a12de` |
| `.../regulatory/notices/Data%20Feed%20Program%20Amendment.pdf` (filed 2026-10-14) | `2026-12-15T05:24:18Z` | `2026-12-15T00:24:18-05:00` | 200 | 188,850 | `8f7fbcc5120948ed00112b7307469063b09c7a2e2d2b299a30d2f0a5ed9dfdfe` |

`...` and `.../` stand for `https://kalshi-public-docs.s3.amazonaws.com/`.

Unlogged S3 `ListObjectsV2` requests: metadata only (key, `LastModified`, ETag, size), sent about one a second. They
filled the gaps between logged fetches, from about `05:19:10Z` to `05:24:00Z` (`00:19:10` to `00:24:00 EST`).
Their bodies were not hashed:

- 25 prefix listings between `05:19:10Z` and `05:20:20Z`. Prefixes: `contract_terms/{HIGH,KXHIGH,TENNIS,TEMP,WEATHER}`,
  `fee`, `Fee`, `kalshi-fee`, `Kalshi-Fee`, `Kalshi Fee`, `Kalshi_Fee`, `docs/`, five member-agreement and five terms
  spellings, and four rulebook spellings. One `kalshi-rulebook` request was reset and was not retried.
- 7 pages of `prefix=contract_terms/`, covering all 6,059 keys.
- 1 root listing with `delimiter=/`.
- Listings of `regulatory/`, `exchange_info/`, `ruleset/`, `specs/` and `product-info/`.
- Listings of `regulatory/{rulebook,agreement,notices,product-certifications}/`. The `product-certifications/` listing
  covers its first 1,000 keys only.

The bucket allows anonymous listing.

**Integrity cross-checks.** The MD5 of every rule PDF fetched from `contract_terms/` matches the S3 ETag in the listing.
That holds for `TENNISGAMEDIFF.pdf` too, although it was fetched from `assets.kalshi.com`: the ETag is
`f35be7ea93b7eda2ef5ff190f1dca789`, so that host serves the same object. The same check holds for
`Kalshi-Developer-Agreement.pdf` (`f6e7ba5b…`). S3 `LastModified` of the rule PDFs relied on below: `TENNISSETSCORE`
2026-01-28T21:22:07Z, `TENNISGAMEDIFF` 2026-11-18T21:47:27Z, `TENNISTOTALGAMES` 2026-11-18T22:05:48Z, `CHIHIGH`
2026-10-05T15:30:17Z. `Kalshi-Developer-Agreement.pdf` has `Last-Modified: Thu, 09 Nov 2023 22:19:38 GMT`;
`kalshi-data-terms-of-service.pdf` has `Wed, 11 Sep 2024 16:17:13 GMT`.

## 2. Terms

### 2.1 Developer Agreement (v1.1, `Kalshi-Developer-Agreement.pdf`), verbatim

> "1. Acceptance of this Agreement — Accessing or using Kalshi's API shall be considered a binding acceptance of this
> Agreement. […] This Agreement is effective as of the first date that you use the API."

> "3. Prohibitions — Use of Kalshi APIs is expressly limited to facilitating a members own trading on the Exchange;
> all other usages are disallowed and may result in account suspension.
> The following are all explicitly prohibited:
> 3.1. Collecting, caching, aggregating, or storing data or content accessed via the API except for purposes of
> facilitating your own trading on Kalshi. You may not share such data or content with third parties in any manner
> without prior written authorization from Kalshi. […]
> 3.5. Accessing the API for purposes of monitoring the availability, performance, or functionality of any of Kalshi's
> services or for any other benchmarking or competitive purposes."

> "4.1 Registration — In order to use the API, you are required to: 4.1.1. You must be a Member of Kalshi's Exchange
> and comply with Kalsh's Rulebook. 4.1.2. Review and accept this Kalshi Developer Agreement. 4.1.3. Provide contact
> information (email and phone number) […]"

> "4.3 API Best practices — […] Retry with exponential backoff, not immediately. ● Retry a bounded number of times
> […]"

> "6.4. Public Statements. You must obtain prior written approval from Kalshi prior to releasing any statements,
> written media releases, public announcements and public disclosures, […] relating to Kalshi, the Kalshi Marks,
> Kalshi Services, Kalshi API, or this Agreement."

**Reading.** The Agreement attaches to the act of access ("Accessing or using"), not to signing up, and its operative
limit is membership plus own trading. An unauthenticated research poller would breach it in three ways: it is not a
member (4.1.1), it is not facilitating its own trading (3), and it stores data (3.1). No clause carves out
unauthenticated public endpoints. The docs say "Kalshi provides several public endpoints that don't require API keys"
and suggest "Build real-time market monitoring tools" (section 3.1). Read conservatively, the docs describe what is
technically possible and are not a licence. Where they conflict, the signed-by-access Agreement governs. Whether the
Agreement can bind an anonymous caller at all is a legal question this audit does not settle. Either way, the terms
**do not explicitly permit** automated read-only polling, which is the bar for `[kalshi]`. For the same reason no
Trade API endpoint was called in this session.

### 2.2 Kalshi Data Terms of Use (`kalshi-data-terms-of-service.pdf`), verbatim

> "You may access content only for your personal use for non-commercial purposes. Non-commercial use does not include
> the use of Kalshi Data without prior written consent from Kalshi in connection with: (1) the development of any
> software program, including, but not limited to, training a machine learning or artificial intelligence system; or
> (2) providing archived or cached data sets containing Kalshi Data to another person or entity."

> "Unless Kalshi gives you prior written permission, use of any Web browsers (other than generally available
> third-party browsers), engines, scripts, software, spiders, robots, avatars, agents, tools or other devices or
> mechanisms […] to navigate, access, copy in bulk, retrieve, harvest, index, search or analyze any portion of the
> Website is strictly prohibited."

> "For the avoidance of doubt and to the fullest extent permitted by law, use of any Kalshi Data (including associated
> metadata) in any manner for any machine learning and/or artificial intelligence, including without limitation for
> the purposes of training, coding, or development of artificial intelligence technologies, tools, or solutions or
> machine learning language models, or otherwise for the purposes of using or in connection with the use of such
> technologies, tools, or models to generate any information, material, data, derived works, content, or output is
> expressly prohibited."

"Kalshi Data" is defined as content "on the kalshi.com website", including "volume, bid-ask prices, […] settlement
prices, […] market descriptions". **Tension for agent research:** the AI clause would bar an agent pipeline from using
Kalshi prices even if they were obtained legitimately. Contract rule PDFs are CFTC self-certification filings hosted
on S3 and docs hosts, not on `kalshi.com`. This audit reads them only to judge compliance and settlement mechanics, and
it fetched no prices or volumes. Whether "market descriptions" reaches the S3 rule filings is flagged for the human,
not decided here.

### 2.3 Member Agreement

The current copy (`kalshi-member-agreement.pdf`, S3 2025-10-10) was fetched and searched for
API/automation/data-licence terms. The only API-relevant passage concerns system availability: "or cancel orders, and
see market data" (line 48). The Agreement incorporates other documents by reference, and the website copies of those
could not be fetched. The 2021 v1.2 copy was also fetched and is superseded.

### 2.4 robots.txt

- `kalshi.com` and `www.kalshi.com`: **not retrievable**. The response was HTTP 429 with the title
  `Vercel Security Checkpoint` and headers `server: Vercel` and `x-vercel-mitigated: challenge`. No attempt was made
  to solve the challenge. This host also serves the Terms of Service, Privacy Policy and fee schedule, so none of them
  were read from their canonical URL.
- `docs.kalshi.com` (complete):
  ```
  User-agent: *
  Content-Signal: ai-train=yes, search=yes, ai-input=yes
  Disallow: /cdn-cgi/
  Allow: /_next/image
  Disallow: /_next/
  Sitemap: https://docs.kalshi.com/sitemap.xml
  ```
  The documentation site explicitly signals `ai-input=yes`. That covers the docs pages only, not market data.
- `api.elections.kalshi.com/robots.txt`: 404, empty body. This was a request to the host's robots path and did not
  touch the Trade API.
- `trading-api.readme.io` (legacy docs): `User-agent: *` / `Disallow: /`.

## 3. API surface (from documentation only; no endpoint called)

### 3.1 REST hosts and authentication

`quick_start_market_data.md`, verbatim:

> "Kalshi provides several public endpoints that don't require API keys. These endpoints allow you to access market
> data directly from our production servers at `https://external-api.kalshi.com/trade-api/v2`."
> "The production Trade API is also served at `https://api.elections.kalshi.com/trade-api/v2`. Despite the
> "elections" subdomain, both hosts provide access to ALL Kalshi markets"
> "Market data responses such as `GET /markets` and `GET /markets/{ticker}` are cached for a short time, so prices,
> sizes and status can lag the exchange by several seconds, and filtered listings can lag longer than a read of a
> single market."

`openapi.yaml` (v3.40.0) has no global `security`. The following GET operations carry **no** `security` requirement,
so they are public by schema: `/exchange/status`, `/exchange/schedule`, `/series`, `/series/{series_ticker}`,
`/series/fee_changes`, `/events`, `/events/{event_ticker}`, `/events/{event_ticker}/metadata`, `/events/fee_changes`,
`/markets`, `/markets/{ticker}`, `/markets/{ticker}/orderbook`, `/markets/orderbooks`, `/markets/trades`,
`/markets/candlesticks`, `/series/{s}/markets/{t}/candlesticks`, `/historical/cutoff`, `/historical/markets…`,
`/milestones…`, `/live_data/…`, including `/live_data/weather/{city}`. The last is the "Kalshi-computed city
temperature index: the canonical minute-resolution series behind hourly temperature markets".

Secured GETs other than portfolio and account include `/historical/fills`, `/historical/orders`,
`/historical/positions` and `/series/{s}/events/{t}/forecast_percentile_history`. Servers listed:
`external-api.kalshi.com`, `api.elections.kalshi.com`, and the demo hosts `external-api.demo.kalshi.co` and
`demo-api.kalshi.co`.

The `Series` schema carries `contract_url` ("direct link to the original filing of the contract"),
`contract_terms_url`, `fee_type`, `fee_multiplier`, `additional_prohibitions`, `volume_fp` and `last_updated_ts`. A
single `GET /series/KXHIGHCHI` would settle the series-to-rule mapping in section 5, but it was not made (section 2.1).

### 3.2 Rate limits (`rate_limits.md`), verbatim extracts

> "Every authenticated request costs **tokens**. Your tier sets your **budget** […] Most requests cost the default of
> **10 tokens**."
> "Unauthenticated public requests are subject to separate limits. Authenticate requests where supported and back off
> on `429`."
> "Public endpoints charge your IP address's budget first, even on signed requests"
> "Publicly cacheable responses (`Cache-Control: public`), which include most market data, carry none of these
> headers"
> "429 responses carry the rate limit headers below, but not `Retry-After`. There is no penalty or cooldown."

Predictions read and write budgets in tokens per second: Basic 200/100, Advanced 300/300, Expert 600/600, Premier
1,200/1,200, Paragon 2,400/2,400, Prime 4,800/4,800, Prestige 12,000/9,600. At 10 tokens a request, Basic Read allows
20 requests a second. WebSocket concurrent connections per user: 200 on Basic, Advanced and Expert; 500 Premier; 750
Paragon; 1,000 Prime; 2,000 Prestige. **The unauthenticated per-IP limit is not published.** These tiers are API rate
tiers, not fee tiers.

### 3.3 WebSocket (`quick_start_websockets.md`), verbatim

> "WebSocket connections require authentication during the connection handshake."
> "Public market-data channels (no additional channel-level auth): `ticker`, `trade`, `market_lifecycle_v2`,
> `multivariate_market_lifecycle`, `cover_market_lifecycle`"
> "In other words, even channels that carry public market data still use the authenticated WebSocket session"

### 3.4 Historical partition (`historical_data.md`)

Settled markets, candlesticks and trades move from the live endpoints to `/historical/*` after cutoffs published at
`GET /historical/cutoff`. Quoted: "Old **Events** and **Series** will always still be available through their original
endpoints."

## 4. Fees

**The canonical schedule (`kalshi.com/docs/kalshi-fee-schedule.pdf`) is BLOCKED: HTTP 429 from the Vercel challenge.**
It is not in the public S3 bucket under any `fee` prefix or at the top level. Partial primary evidence:

- **OpenAPI `Series.fee_type`**, verbatim: "Fee structures can be found at
  https://kalshi.com/docs/kalshi-fee-schedule.pdf. 'quadratic' is described by the General Trading Fees Table,
  'quadratic_with_maker_fees' is described by the General Trading Fees Table with maker fees described in the Maker
  Fees section, 'quadratic_with_combo_maker_fees' is the same maker-fee structure with a 0.5 maker multiplier instead
  of 0.25, 'flat' is described by the Specific Trading Fees Table." The enum is `[quadratic,
  quadratic_with_maker_fees, quadratic_with_combo_maker_fees, flat]`. `fee_multiplier` is "a floating point multiplier
  applied to the fee calculations". `GET /series/fee_changes` and `/events/fee_changes` publish scheduled per-series
  and per-event overrides.
- **2022 CFTC fee filing** (`regulatory/notices/Kalshi Fee Schedule Filing for Posting.pdf`; PDF created 2022-09-09,
  uploaded 2024-07-24), verbatim: "Trading fees are only charged for orders that are immediately matched with orders
  sitting on the orderbook." "fees = round up(0.07 x C x P x (1-P))" with "round up = rounds to the next cent". For
  the index markets: "fees = round up(0.035 x C x P x (1-P))". Also: "There is no settlement fee." "There is a $2 fee
  for all withdrawals". **This filing is superseded at least in part.** Maker fees now exist, per the OpenAPI enum, and
  rounding has changed (next bullet).
- **Fee rounding (`fee_rounding.md`)**, verbatim: "Fees are six-decimal dollar amounts (`$0.000001` granularity)"
  and "`trade_fee = ceil_6dp(model_fee)`". "Direct member balances are aligned to `$0.0001` (`0.01c`)" and
  "Non-direct member balances are aligned to `$0.01` (`1c`)". A per-order accumulator rebates rounding overpayment.

**Not verified:** the current general taker coefficient (0.07 in 2022); what the 0.25 and 0.5 maker multipliers apply
to; the `fee_multiplier` and `fee_type` of the tennis and weather series; and whether event contracts have any
volume-based fee tiers. Perps have fee tiers (`margin-rest/fees/get-fee-tier-rates`), which are out of scope. The
Phase 1 cost stacks (Rank 7 "5.25 fees", Rank 9 "2 fee") therefore stay **unverified assumptions**. A plausibility
check, not a verification: at P = 0.50, 0.07 × 0.25 = 1.75¢ per contract before rounding, so three taker legs at
mid-range prices come to about 5.25¢.

## 5. Weather settlement rules (Rank 9, Study D pivot)

### 5.1 Chicago: `CHIHIGH.pdf`, verbatim

> "Underlying: The Underlying for this Contract is the maximum temperature recorded for the specified <date> published
> in the National Weather Service's ("NWS") Daily Climate Report for **Chicago Midway, Illinois**. Revisions to the
> Underlying made after Expiration will not be taken into account."
> "[…] select "Chicago Midway, IL". Specifically, it is in the section labeled "Temperature" in a column titled
> "Observed Value" and row titled "Maximum". […] The exchange will use the most recent Daily Climate Report available
> for the location for the data from <date> […] Revisions made during the statistical period or the period between
> the Last Trading Date and Time and Expiration Date and Expiration time may be taken into account in settling the
> contract."
> "Payout Criterion: […] strictly <greater than/less than/between> <degrees>. If […] "between", […] greater than or
> equal to the lower value […] and less than or equal to the greater value"
> "Last Trading Date: The Last Trading Date shall be <date> and the Last Trading time will be 11:59 PM ET."
> "Expiration Date: The Expiration Date of the Contract shall be the sooner of the first 7:00 or 8:00 AM ET following
> the release of the data for <date>, or one week after <date>."
> "Contingencies: […] as outlined in Rule 7.2 of the Rulebook, if any event or any circumstance which may have a
> material impact on the reliability or transparency of a Contract's Source Agency or the Underlying […] arises,
> Kalshi retains the authority to designate a new Source Agency and Underlying […]"

The station is Midway in the 2021 self-certification (`regulatory/product-certifications/CHIHIGH.pdf`: "Daily Climate
Report for Chicago Midway, Illinois"), in both CHIHIGH amendment notices and in the current rule PDF. **No Kalshi
document fetched names O'Hare or KORD.** Phase 1 Rank 9 assumes "KORD-specific timing" and "lake-front timing errors".
That premise is wrong for this contract, and the station should be **KMDW** (Midway CLI, WFO LOT).

**Not verified:** that the live series ticker `KXHIGHCHI` uses `CHIHIGH`. The bucket has no `KX`-named weather rule.
The docs only say `KXHIGHNY` "tracks the highest temperature recorded in Central Park", which matches `NHIGH`. The
series' `contract_url` would settle it, but reading it means calling the API.

### 5.2 Day boundary: LST, which is 06Z–06Z for Chicago

The rule PDFs say nothing about the clock. They defer to "the Daily Climate Report […] for <date>". NWS Instruction
10-1004 (June 5 2025), §4.1.2, verbatim: "The first mandatory issuance will be between 12:30 a.m. and 5:00 a.m. local
time to capture the previous calendar day's (midnight-to-midnight Local Standard Time [LST]) data." §4.2: "All data
are for midnight to midnight LST except where otherwise noted."

So the settlement day is the **local-standard-time** calendar day, kept through DST: 01:00–01:00 local daylight time
in summer. For Chicago (CST = UTC−6) that is exactly **06Z–06Z all year**, so Phase 1's "06Z–06Z maxima" is correct for
Chicago. It is wrong for any non-Central city:

| Contract | Station (rule text) | LST day in UTC | Notes |
|---|---|---|---|
| `CHIHIGH` | Chicago Midway, IL | 06Z–06Z | |
| `AUSHIGH` | Austin Bergstrom | 06Z–06Z | |
| `HOUHIGH` | Houston-Hobby, TX | 06Z–06Z | |
| `DENHIGH` | Denver, CO | 07Z–07Z | Adds: "Determination will be delayed until 11AM ET in the case of either (1) High temperature is not consistent with 6-hr or 24-hr highs reported by METAR or (2) the Final report high is lower than earlier report(s)." |
| `NHIGH` | Central Park, New York | 05Z–05Z | the docs tie `KXHIGHNY` to it |
| `PHILHIGH` | Philadelphia, PA | 05Z–05Z | same delayed-determination clause as DENHIGH |
| `MIAHIGH` | Miami, FL | 05Z–05Z | |
| `LAHIGH` | Downtown Los Angeles, CA | 08Z–08Z | |
| `LAXHIGH` | Los Angeles Airport, CA | 08Z–08Z | different expiry: last trading 11:59 PM **PT**, expiration time 10:00 AM ET |
| `CITYLOW` | generic `<city>`, NWS CLI minimum | per station | 2024 rule |

These are the city-specific daily NWS-CLI high rules found among the 6,059 `contract_terms/` keys. Generic or other
temperature rules: `HIGHTEMP` (`<station>`, highest temperature over a period); `MAXTEMP` and `LOCALTEMPERATURE`
(`<geography>`/`<area>`, with Source Agency `<source>` set at listing); `CITYTEMP` (The Weather Company, multi-city
period extremes); `USHIGH` (national high). `HIGH.pdf` is the retired 2021–2023 NYC contract. **The set of *currently
listed* recurring daily-temperature series could not be listed** without the API or `kalshi.com`. The table shows
which rules exist, not which markets are live.

## 6. Tennis settlement rules (Rank 7)

Verbatim retirement, walkover and cancellation clauses:

**TENNISSETSCORE** (S3 2026-01-28): "If a match is won by walkover (i.e. a player does not appear for the match and no
points are played), the market shall resolve to the last fair price." "If <player> retires due to injury or other
circumstance during the match, all markets affected by the retirement of <player> will resolve to the last fair price
as determined at the sole discretion of the Exchange. Contracts able to be unconditionally settled prior to the point
of retirement shall be." It also says: "A match that is suspended and later resumed will be resolved based on the set
score when the match is completed (or abandoned). If abandoned permanently after play began, the sets where play began
are counted." Note *began*, not *completed*. That conflicts with the clause that the set score is "determined on the
basis of sets that have been completed, not merely started".

**TENNISGAMEDIFF** (S3 2026-11-18): "If <player> retires due to injury or other circumstance during the match,
Contracts able to be unconditionally determined from the games completed together with the minimum number of further
games that would have been required to reach the uninterrupted completion of <scope> shall be settled on that basis.
Contracts that cannot be unconditionally settled will resolve to the last fair price […]". The same wording applies
when the opponent retires. "If <player> or <player>'s opponent wins <scope> or <tennis match> by walkover, default, or
disqualification before play begins, all markets shall resolve to the last fair price […]". If it ends that way "after
play begins, all markets able to be unconditionally determined shall be settled accordingly, and all other markets
will resolve to the last fair price". Tiebreaks, including 10-point match tiebreaks, count as one game. A "deciding
set" that is a tiebreak with no full games settles to last fair price.

**TENNISTOTALGAMES** (S3 2026-11-18), which contradicts itself:
- The `<game>` definition: "Where there is a retirement, default, or abandonment, the number of <game>s in <scope> shall
  be determined as the games completed together with the minimum number of further games that would have been
  required to reach the uninterrupted completion of <scope> […]. All markets able to be unconditionally determined on
  that basis shall be settled accordingly, and all other markets will resolve to the last fair price".
- Additional clarification: "If a player retires due to injury or other circumstance during the match, all markets on
  that player will resolve to the last fair price as determined at the sole discretion of the Exchange. Contracts able
  to be unconditionally settled prior to the point of retirement shall be."

  The first is a completion-based rule. The second freezes at the point of retirement. Its phrase "markets on that
  player" also fits poorly with a total-games market, which is not on either player.
- Games "awarded by the chair umpire […] due to code violations, time penalties, or defaults, are included as games."

All three rules share these terms: Source Agencies are the governing body and then the host tournament; revisions after
Expiration are ignored; a 24-hour data-delay wait is followed by last fair price; format changes may go to last fair
price; latest expiration is 48 hours after the scheduled match at 10:00 AM ET; Position Accountability is $25,000 per
strike per Member.

**Consequence for the Rank 7 portfolio** (NO A-wins-2–0 + YES total > 20.5 + YES A-differential > 3.5):

| Event | SETSCORE leg | TOTALGAMES leg | GAMEDIFF leg | Guarantee holds? |
|---|---|---|---|---|
| Normal completion | rule-settled | rule-settled | rule-settled | yes (subject to fees and legging) |
| Walkover or withdrawal before play | LFP | LFP | LFP | **no**: three discretionary prices |
| Retirement mid-match | LFP unless already decided | completion-basis *or* LFP (internal conflict) | completion-basis, else LFP | **no**: legs settle on different bases |
| Cancellation after first set begins | LFP for undecided markets | completion-basis, else LFP | completion-basis, else LFP | **no** |
| Abandonment after play began | sets *begun* counted (SETSCORE) | completion basis | completion basis | **no**: SETSCORE counts a set that was only begun, the other two count a completed set |

LFP means last fair price at the Exchange's sole discretion. The summed-ask inequality (Phase 1: "<92.02¢") is a valid
arbitrage bound **only on the completion branch**. Any test must price an explicit exception-branch loss, bounded by
the worst LFP combination, not merely "1.2¢ exception/legging stress". It must also condition on a retirement and
walkover base rate taken from pre-window tournament data. **Verdict: BLOCK the "guaranteed" framing. Conditional** on
reframing as a positive-expectation trade with modelled LFP tail risk.

## 7. Recommendations

1. **Do not add `[kalshi]` to `venue/sources.toml`.** It was not added. Kalshi data access for research needs a human
   decision, or written authorisation from Kalshi: membership, the Developer Agreement, and an explicit carve-out for
   research storage and AI use. Under CLAUDE.md that is the human's call, not a worker's.
2. **Rank 9:** change the station from KORD to **KMDW** (Midway CLI, WFO LOT). Keep the 06Z–06Z day, which equals CST
   midnight to midnight. For any other city, use that city's LST offset from the table in section 5.2. Before trading,
   confirm `KXHIGHCHI`'s `contract_url` through an authorised channel.
3. **Rank 7:** recast as a risk trade, not a guarantee. Add the per-contract LFP branches above to the synthetic
   fixtures.
4. **Fees:** get the current fee schedule PDF through a channel that legitimately clears the Vercel checkpoint. A human
   using a normal browser is one option. Record its hash before Run 1 or Run 2 cost stacks are frozen.

## 8. Limitations and remaining uncertainty

- The website Terms of Service, Privacy Policy, fee schedule and robots.txt on `kalshi.com` were **not read**, because
  of the bot checkpoint. The terms analysis rests on the Developer Agreement, Data Terms and Member Agreement as hosted
  on S3. These may differ from the website copies. The Developer Agreement on S3 dates from 2023-11-09.
- The DCM Rulebook v1.32 (`regulatory/rulebook/Kalshi DCM Rulebook v.1.32.docx.pdf`, S3 2026-11-20) was located but
  not fetched. It holds Rules 7.1 and 7.2 (outcome review and source changes) and the fee rule 3.6, cited by the
  contracts.
- The tennis amendment notices of 2026-08-04 (`regulatory/notices/TENNIS{GAMEDIFF,TOTALGAMES,TOTALSETS} Amendment`)
  were not fetched. The rule PDFs quoted are the later 2026-11-18 versions.
- The KX-series-to-rule mapping and the list of live weather series are unverified (section 5.1).
- Whether an anonymous HTTP caller is bound by the Developer Agreement's "accessing … shall be considered a binding
  acceptance" clause is a legal question. This audit applies the conservative reading.
- The Data Terms' AI clause may reach "market descriptions". This audit read rule filings only to assess compliance.
  The human should decide whether even that is acceptable going forward.
