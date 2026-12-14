# Wave 11 · Empirical source terms, Tardis docs, GEFS `.idx` probe, & SEC Exhibit 21 schema

2026-12-14 (`05:33:18` to `05:35:22 UTC`, `00:33:18` to `00:35:22 EST`), Worker W6.
Read-only public documentation/policy probes and offline synthetic OCaml verification only.
Zero spend, zero VPNs/proxies, zero `[2026-11-01, 2027-01-31)` market outcomes or recordings,
zero `data/holdout/` or `~/embargo/` access, zero equity return data accessed.

---

## 1. Study A · `bls.gov` site terms & `robots.txt` check

Fetched directly at `2026-12-14 05:33:18–05:33:20 UTC` (`00:33:18–00:33:20 EST`) with
`User-Agent: moneymachine-research-probe contact@example.com` (`Accept-Encoding: identity`):

| URL | Retrieved (UTC) | HTTP | Bytes | SHA-256 |
|---|---|---:|---:|---|
| `https://www.bls.gov/bls/linksite.htm` | `2026-12-14T05:33:18Z` | **200** | `46,844` | `4083120d2f633012b0822a57d324a69a35a9dfa2ae02b74376efea9234f6f835` |
| `https://www.bls.gov/developers/termsOfService.htm` | `2026-12-14T05:33:19Z` | **200** | `53,178` | `0467acdb7a5a86f77f97d053a5e58a3df890908bf61a8e34752dd122b9283747` |
| `https://www.bls.gov/robots.txt` | `2026-12-14T05:33:19Z` | **200** | `491` | `42bec9ceaee5b4929ce2a132fff866c5d66e395195825a77996d9d59e78686df` |
| `https://www.bls.gov/bls/pss.htm` | `2026-12-14T05:33:20Z` | **200** | `56,397` | `b3a93be91cd77a108e368a084cc4465d292f1f0e5f7eca90e004d58d4b31cc12` |
| `https://www.bls.gov/opub/copyright-information.htm` | `2026-12-14T05:33:20Z` | **200** | `47,336` | `d0930ab10ad1d4c150617171b4ab9be43f62e56d6cb206a5284857bcb8a065ee` |

- **`robots.txt` (`Last-Modified: Fri, 27 Jan 2023 01:38:36 GMT`):**
  Under `User-agent:*`, the only `Disallow` directives are `/scripts`, `/crs`, `/_private`, `/iisadmin`,
  `/srchadm`, `/advisory/members/`, `/idcf`, and `/*print*`. **`/news.release/` is not disallowed.**
- **Public-domain status (`linksite.htm` and `copyright-information.htm`, verbatim):**
  > "The Bureau of Labor Statistics (BLS) is a Federal government agency and everything that we publish, both in hard copy and electronically, is in the public domain, except for previously copyrighted photographs and illustrations. You are free to use our public domain material without specific permission, although we do ask that you cite the Bureau of Labor Statistics as the source."
- **Automated retrieval policy (`pss.htm`, "Automated retrieval program (robot) activity", verbatim):**
  > "The BLS is committed to providing data promptly and according to established schedules. Automated retrieval programs (commonly called "robots" or "bots") can cause delays and interfere with other customers' timely access to information. Therefore, excessive robot activity on BLS websites is prohibited. BLS will block robots that access the website in any way that BLS considers excessive or malicious, including robots that attempt to access or download survey information multiple times per second with resulting degradation of service to others. BLS also reserves the right to block robots that do not contain information that can be used to contact the owner. Blocking may occur in real time."
  > "NOTE: Robots using a specific IP address (for example, 146.142.xx.xx) instead of an official BLS URL (such as www.bls.gov or data.bls.gov) are at risk of not receiving data promptly at prescribed times."
- **General BLS.gov Terms of Service (`termsOfService.htm`, verbatim):**
  > "All of the content, documentation, code and related materials made available to users through BLS.gov is subject to these terms. Access to or use of BLS.gov services or its content constitutes acceptance to this Agreement."
  > "Data accessed through BLS.gov do not, and should not, include controls over its end use."
  > "Users must clearly state that “BLS.gov cannot vouch for the data or analyses derived from these data after the data have been retrieved from BLS.gov.”"
  > "Users may not modify or falsely represent content accessed through BLS.gov and still cite the source as BLS.gov."
- **Registry action:** Because `bls.gov` explicitly places published release HTML in the public domain, does not disallow `/news.release/` in `robots.txt`, and permits non-excessive automated retrieval carrying owner contact information via official BLS URLs, a compliant `[[bls.terms]]` entry for `www.bls.gov/news.release/` was added to [`venue/sources.toml`](../../venue/sources.toml) with `retrieval = false` (matching `api.bls.gov/publicAPI/v2/` and `www.bls.gov/schedule/` until scheduled capture is explicitly enabled).

---

## 2. Study D · Offline GEFS `.idx` parser, provenance separation, & synthetic calibration probe

Implemented in [`pods/ocaml/gefs_probe.ml`](../../pods/ocaml/gefs_probe.ml) and wired into
[`pods/ocaml/dune`](../../pods/ocaml/dune) (`gefs-probe` executable + `--test` in `runtest`):

- **`.idx` byte-range parser:** Parses 7-field colon-delimited `noaa-gefs-pds` `.idx` lines matching the
  Wave 10 observed format (`13:6067456:d=2026101512:TMAX:2 m above ground:18-24 hour max fcst:ENS=low-res ctl`),
  extracts `TMAX:2 m above ground` byte offsets and lengths (`next_offset - tmax_offset`) across all four
  6h forecast hours (`f024`, `f030`, `f036`, `f042`) spanning the full `06Z–06Z` CST day, and formats exact
  HTTP `Range: bytes=<start>-<end>` headers.
- **Window & provenance gates:**
  - Rejects incomplete windows (e.g., missing `f042`) and daytime-only NBM-like `12Z–00Z` partial windows (`f030`+`f036`).
  - Strictly enforces `client_receipt_utc > s3_last_modified_utc` and `client_receipt_utc < decision_lock_utc`
    (`17:00 CST` = `23:00 UTC` / `18:00 EST` / `19:00 EDT`), rejecting missing receipts, equal timestamps (`client_receipt_utc = s3_last_modified_utc`),
    inverted timestamps, and post-lock receipts.
- **Synthetic 31-member calibration check (zero real weather outcomes):**
  - Generates 180 train / 180 out-of-sample synthetic station-days with 31 underdispersed, cold-biased raw GEFS members
    and 6 exhaustive `2°F` brackets.
  - Compares raw empirical member frequencies against a causally fit EMOS / variance-inflated Gaussian
    ($\mu = a + b \bar{x}$, $\sigma^2 = c + d s^2$); verifies probability simplex normalization and strict
    out-of-sample Brier score and Log score (NLL) improvement under EMOS.

---

## 3. Study E · Tardis public documentation check (zero spend, zero sealed data)

Fetched directly from `docs.tardis.dev` at `2026-12-14 05:34:07–05:34:27 UTC` (`00:34:07–00:34:27 EST`):

| URL | Retrieved (UTC) | HTTP | Bytes | SHA-256 |
|---|---|---:|---:|---|
| `https://docs.tardis.dev/sitemap.xml` | `2026-12-14T05:34:07Z` | **200** | `206` | `adee9c34ffecc01fabdeec3553ca225917c40ffabd9099f8e2ff80fd94dd4fde` |
| `https://docs.tardis.dev/downloadable-csv-files` | `2026-12-14T05:34:07Z` | **200** | `785,169` | `d42ec589cd277a62344103a499423b2037ccc45d0bdf21469b0a377071332baa` |
| `https://docs.tardis.dev/downloadable-csv-files/data-types` | `2026-12-14T05:34:26Z` | **200** | `1,337,782` | `7af1f133ff57219bfbc32debf4b7ccde061360e75d6c70479f5ae6140fd2d0dd` |
| `https://docs.tardis.dev/historical-data-details/binance-futures` | `2026-12-14T05:34:08Z` | **200** | `759,589` | `85da56817cb4659f2bc0a69722d11adef86f71ee8367bd3c15df4407271b782b` |
| `https://docs.tardis.dev/historical-data-details/okex-swap` | `2026-12-14T05:34:09Z` | **200** | `776,908` | `d41313313c97cccdcbefc512bba8971c30685658aac8cb76286e93bd53aa0ee8` |
| `https://docs.tardis.dev/historical-data-details/bybit` | `2026-12-14T05:34:09Z` | **200** | `721,373` | `f4f7164c10bc766e6dfbbbc63d548d61d4b5714b5f2aca545cf31ec62b091201` |
| `https://docs.tardis.dev/faq` | `2026-12-14T05:34:27Z` | **200** | `1,329,382` | `0dd5384c1fb9dff8d0d717b148cda9b187a6ecdde49f879ee8fe6e0a78d827ef` |

### (a) `predicted_funding_rate` vs `funding_rate` across Binance, OKX, Bybit

From `https://docs.tardis.dev/downloadable-csv-files/data-types` (verbatim):
- > "Funding fields describe upcoming funding events relative to the message timestamp. `funding_timestamp` is the next funding event time: the immediately upcoming event, not a previously settled funding time. `funding_rate` is the rate for that next event and can change until the event occurs. `predicted_funding_rate`, when present, estimates the following funding event."
- > "`funding_rate`: funding rate for the next funding event — this value can fluctuate until the event occurs, and the last value before `funding_timestamp` can differ from the rate the exchange settles. Empty if exchange does not provide one"
- > "`predicted_funding_rate`: estimated funding rate for the following funding event after the next one, empty if exchange does not provide one"

Implication for Study E:
- Tardis `derivative_ticker.funding_rate` is the **upcoming (in-flight / live predicted) funding rate** for the immediately next settlement at `funding_timestamp`, **not** a settled historical rate.
- `predicted_funding_rate` is for the *cycle after next* (e.g., BitMEX-style indicative next-cycle rate), and is left empty if the exchange does not publish a two-cycles-ahead estimate (as already observed on OKX where `nextFundingRate=""` on `549/549` live USDT SWAPs in Wave 10).
- **Remaining unknown:** The public docs do not publish a per-exchange field mapping table confirming whether Binance `@markPrice@1s` `r`, OKX `funding-rate.fundingRate`, and Bybit V5 `tickers.fundingRate` all populate `funding_rate` (with `predicted_funding_rate` blank) identically in practice; verifying this on a pre-`2026-11-01` free first-of-month CSV sample remains required before paid spend.

### (b) Forward-filling in `derivative_ticker` CSV and `local_timestamp` vs `timestamp`

From `https://docs.tardis.dev/downloadable-csv-files/data-types` (verbatim):
- > "Anytime any of the tracked values has changed data was added to final dataset."
- > "`timestamp`: timestamp provided by exchange in microseconds since epoch - if exchange does not provide one `local_timestamp` value is used as a fallback"
- > "`local_timestamp`: message arrival timestamp in microseconds since epoch"
- **Confirmed forward-filling behavior:** The documented 11-column schema (`exchange, symbol, timestamp, local_timestamp, funding_timestamp, funding_rate, predicted_funding_rate, open_interest, last_price, index_price, mark_price`) carries **no** per-field update timestamp. In Tardis's own preview rows (`bitmex ETHUSD`), when `index_price`/`mark_price` change (`133.14 -> 133.12`, `133.15 -> 133.13`), unchanged `funding_rate` (`0.0001`), `predicted_funding_rate` (`0.001654`), `open_interest`, and `last_price` are **carried forward** onto the new row with the new `timestamp` and `local_timestamp`.
- **Consequence for Study E's 120s funding-age gate:** In normalized `derivative_ticker` CSVs, neither `timestamp` nor `local_timestamp` separates the age of `funding_rate` from higher-frequency `mark_price` / `index_price` / `last_price` updates (e.g., OKX `mark-price` 200ms / `tickers` 100ms vs `funding-rate` 30–90s; Bybit V5 `tickers` 100ms delta updates). Measuring true funding publication age strictly requires **raw WebSocket streams** (e.g., OKX `funding-rate`, Binance `@markPrice@1s`, Bybit V5 `tickers` delta fields) rather than forward-filled normalized CSVs alone.

### (c) Historical `fundingInterval` / `fundingCap` rule changes in `derivative_ticker` vs raw streams

- **`derivative_ticker` CSV:** The 11-column normalized schema **omits** `fundingInterval`, `fundingCap`, `fundingFloor`, and instrument rule-change events completely. Historical interval/cap changes **cannot** be read from `derivative_ticker` alone.
- **Raw WebSocket / generated REST channels documented by Tardis:**
  - **Binance USDS-M Futures (`binance-futures`):**
    - `markPrice`: `"Mark price and funding metrics stream. Subscribed as @markPrice@1s. The 1s update speed has been available since 2020-02-13; before that the default (3s) speed was used."`
    - `fundingInfo` (**generated channel, available since `2026-03-17`**): `"Generated funding info snapshots fetched from the REST funding info endpoint every minute. Stored as "stream":"<symbol>@fundingInfo" with "generated":true; the payload uses the REST response format. Binance returns only symbols with adjusted funding cap, floor, or interval."`
    - `premiumIndex` (**generated channel, available since `2026-04-11`**): REST snapshots every ~6s (adds `interestRate`).
    - `fundingRate` (**generated channel, available since `2026-10-16`**): hourly settled history snapshots.
    - **Critical constraint:** Before `2026-03-17`, Tardis has **no** recorded Binance `fundingInfo` channel, so point-in-time interval/cap history prior to `2026-03-17` cannot be reconstructed from Tardis Binance streams alone (beyond inferring `N` from consecutive settlement spacing, which is post-hoc at a transition).
  - **OKX Swap (`okex-swap`, API v5 since `2021-12-23`):**
    - `funding-rate`: `"Funding rate updates with upcoming funding time (30s cadence; updates can be up to 90s apart)"` (carries `nextFundingTime - fundingTime`, `minFundingRate`, `maxFundingRate`, `formulaType` per Wave 10 live probe).
    - `instruments`: `"Instrument state updates (listing, suspension, parameter changes)"`.
    - `status`: `"Exchange status and maintenance notifications"`.
  - **Bybit Derivatives (`bybit`, V5 since `2023-04-05`):**
    - `tickers` (`since 2023-04-05`): `"Ticker snapshots and deltas with 24h stats and reference prices"`.
    - Legacy `instrument_info` was only captured `until 2023-04-05`; Tardis documents **no** separate V5 `instruments-info` REST polling channel for Bybit.
    - **Remaining unknown:** Whether Bybit V5 `tickers` snapshots/deltas in Tardis raw streams include `fundingIntervalHour` / `fundingCap` fields or whether Bybit interval/cap changes require an external instrument-metadata record.

---

## 4. Study C · SEC 10-K Exhibit 21 blind-audit schema note

Public SEC EDGAR documentation check:
- `https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data` — retrieved `2026-12-14T05:35:22Z`, HTTP **200**, `80,107` bytes, SHA-256 `442926331635460c1b7af74aad6526c83304331d01c04de5d6ac81d3468688a9`.
- Combined with Wave 10's SEC EDGAR Atom probe (`audit/context/2026-12-13-wave10-probes.md` §3, confirming `-05:00` second-precision `<updated>` timestamps vs date-only `Filed:` summaries) and [`wiki/research/panama-canal/feasibility.md`](../../wiki/research/panama-canal/feasibility.md), **zero equity return data** was accessed.

### Public SEC EDGAR Exhibit 21 filing structure & required blind-audit fields (60 importers)

Under SEC Regulation S-K Item 601(b)(21), public registrants file a list of significant subsidiaries as **Exhibit 21** (EDGAR document type `EX-21`, `EX-21.1`, etc.) attached to Form `10-K` (or `10-K/A`, `20-F` Exhibit 8 for foreign private issuers). Because Exhibit 21 is unstructured HTML/TXT (not XBRL-tagged) and can be omitted by reference to a prior year's `10-K` or omit subsidiaries that in the aggregate do not constitute a "significant subsidiary" (Rule 1-02(w) of Regulation S-X), a blind audit of 60 importers must record the following fields per filing and per subsidiary row:

| Field | Type / Format | Point-in-Time & Audit Invariant |
|---|---|---|
| `cik` | 10-digit zero-padded string | Canonical registrant identifier (never ticker-only, to survive ticker changes/delistings). |
| `accession_number` | `0000000000-YY-NNNNNN` | Unique EDGAR submission key; links to immutable index (`<acc>-index.htm`) and raw exhibit bytes. |
| `form_type` | `10-K` / `10-K/A` / `20-F` | Distinguish original annual filings from amendments (`10-K/A`); record incorporated-by-reference target accession if Exhibit 21 points to an earlier `10-K`. |
| `exhibit_doc_type` & `filename` | e.g., `EX-21.1`, `ex21-1.htm` | Exact EDGAR document type and filename; store raw byte count and SHA-256 hash. |
| `filing_date` | `YYYY-MM-DD` (date only) | **Not sufficient for PIT gating** (Reg S-T `17:30 ET` cutoff can differ from intraday release). |
| `acceptance_dissemination_ts` | ISO-8601 with `-05:00`/`-04:00` offset (e.g., `YYYY-MM-DDTHH:MM:SS-05:00`) | Sourced from EDGAR submission header `ACCEPTANCE-DATETIME` / Atom `<updated>`. Must be **strictly before Tuesday `16:30:00` New York time** (`< 16:30:00 ET`) to enter that week's consignee roster; keep separate from `client_receipt_utc`. |
| `subsidiary_legal_name` | Verbatim string | Exact legal entity name as listed in Exhibit 21 (plus any disclosed DBA / trade names if stated in the exhibit). |
| `jurisdiction` | Verbatim string (state / country) | State or other jurisdiction of incorporation or organization as disclosed in Exhibit 21. |
| `parent_ownership_notes` | Verbatim footnote / `%` / tier | Ownership percentage if `<100%`, indirect parent chain if indented/footnoted, or joint-venture / variable-interest-entity status. |
| `interim_ownership_delta` | Structured flag + `8-K`/`10-Q` accession + `-05:00` timestamp | Checks subsequent `8-K` (Item 2.01 acquisition/disposition) and `10-Q` footnotes filed strictly before Tuesday `16:30:00` NY time to drop divested subsidiaries and add newly acquired ones (preventing the Wave 10/feasibility "divested subsidiary" error). |
| `omission_or_ref_flag` | Enum (`FULL_LIST`, `INCORP_BY_REF`, `OMITTED_INSIGNIFICANT`) | Flags registrants that omit smaller importing subsidiaries under the S-X 1-02(w) significance threshold, which creates unmatched consignee risk in manifest linkage. |
| `blind_audit_guard` | Boolean (`equity_returns_accessed = false`) | Enforces that all 60-importer linkage, route-precision, and bound-width Go/Defer gates are frozen and evaluated prior to any equity-return data purchase or inspection. |
