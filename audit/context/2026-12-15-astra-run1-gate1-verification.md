# Astra Run 1 · Gate 1 Primary-Source Verification (Top-3 Finalists)

- **Timestamp:** `2026-12-15 04:53–04:58 UTC` (`2026-12-14 23:53–23:58 EST`)
- **Base revision:** `bbdbd4c7`
- **Scope:** Read-only primary documentation and SEC EDGAR Form 497 fetches covering Astra Run 1 Phase 1 Top-3 finalists:
  - **F1:** Sell-program exhaustion (US equity pairs)
  - **F2:** Persistent options demand $\to$ underlying (OPRA + US equities)
  - **F3:** Late leveraged-ETF reset surprise (single-stock leveraged ETFs)
- **Zero spend, zero VPN/proxy, zero protected data accessed:** Did **not** download `nvdl_holdings_file_20261211.xls` or any post-`2026-10-31` holdings/market payloads (`data/holdout/`, `~/embargo/`, `[2026-11-01, 2027-01-31)` kept strictly sealed).

---

## 1. Retrieval Log (Direct HTTP Captures)

| Key | URL | Retrieved (UTC) | HTTP | Bytes | SHA-256 |
|---|---|---|---:|---:|---|
| `ibkr_stocks` | `https://www.interactivebrokers.com/en/pricing/commissions-stocks.php` | `2026-12-15T04:53:54Z` | **200** | `603,680` | `9c8ef00101f50b5f9d88a2390aa7894669e8b52fc127eaf5fcc56af1843cbd83` |
| `alpaca_pricing` | `https://alpaca.markets/pricing` | `2026-12-15T04:53:55Z` | 404 | `64,804` | `24d99be2e933f41c2ef290c9b2af0b5ea479955e905d449b3959d6b46e130f33` |
| `alpaca_commissions` | `https://docs.alpaca.markets/docs/trading-fees` | `2026-12-15T04:54:40Z` | 404 | `160,061` | `1a28ec20c94e95f947f997bcf4d109e0f4f4f36f1541928dcd64cec80d196ca0` |
| `alpaca_md_about_md` | `https://docs.alpaca.markets/docs/about-market-data-api.md` | `2026-12-15T04:55:30Z` | **200** | `8,781` | `c0e8772cd0b5c8b2f162f77ba69547dbe72b8955de3745b9a01f95207684387d` |
| `alpaca_stock_ws_md` | `https://docs.alpaca.markets/docs/streaming-market-data.md` | `2026-12-15T04:55:32Z` | **200** | `13,198` | `a0d29acf6189bfc89d0d02625acc93f4063b17b79dc151d7b163ece4163a3d0f` |
| `alpaca_stock_rt_md` | `https://docs.alpaca.markets/docs/real-time-stock-pricing-data.md` | `2026-12-15T04:55:34Z` | **200** | `22,654` | `486f43c54a87aaf26b5e57ef61b0805e12dd0a76d04eca36b842d35764d1f6dc` |
| `alpaca_option_rt_md` | `https://docs.alpaca.markets/docs/real-time-option-data.md` | `2026-12-15T04:55:36Z` | **200** | `5,738` | `29ec5efd99247ba07b6b92f66c60bbedebc93a62c2264dd9a704bf0de5433f55` |
| `alpaca_md_faq_md` | `https://docs.alpaca.markets/docs/market-data-faq.md` | `2026-12-15T04:55:38Z` | **200** | `34,729` | `b6d9225409d2211b60cfeed72e8716fc1e05f2d7593ffed6dc120a0b5ebaef13` |
| `alpaca_reg_fees_md` | `https://docs.alpaca.markets/docs/regulatory-fees.md` | `2026-12-15T04:55:40Z` | **200** | `2,172` | `aeff2db23179252aa76a6a8b6c1f4c65634f434869685f8b282d3918aad14b56` |
| `alpaca_margin_md` | `https://docs.alpaca.markets/docs/margin-and-short-selling.md` | `2026-12-15T04:55:42Z` | **200** | `13,048` | `ee25d16e48bff089243da3c5b344bc479fed7b7a7cfd1ccb9aac62d993d0913b` |
| `alpaca_disclosures` | `https://alpaca.markets/disclosures` | `2026-12-15T04:58:04Z` | **200** | `194,362` | (local HTML in `/tmp/gate1_fetch/alpaca_comm_sched.html`) |
| `databento_pricing` | `https://databento.com/pricing` | `2026-12-15T04:53:58Z` | **200** | `17,876` | `644dea1383cadb095978ad9871bb5e43c98e518b4435e7545370f55f060c1a57` |
| `databento_datasets` | `https://databento.com/docs/venues-and-datasets` | `2026-12-15T04:53:59Z` | **200** | `352,226` | `5e25186f6b62000d205de65e3253fde64ba9dc2abf90436df8d7ed919c17ebf2` |
| `sec_graniteshares_497` | `https://www.sec.gov/Archives/edgar/data/1689873/000149315225019490/form497.htm` | `2026-12-15T04:54:08Z` | **200** | `4,021,994` | `24e074ff995403b6410a113c80548986643741bdea969117134484ae0c627fa5` |
| `sec_direxion_497` | `https://www.sec.gov/Archives/edgar/data/1424958/000119312524083669/d820246d497.htm` | `2026-12-15T04:54:20Z` | **200** | `3,301,986` | `dc173d5d5449681f89a00c27e08ce046375973281e67621fbe3ad63aa0e05581` |
| `gs_nvdl` | `https://graniteshares.com/institutional/us/en-us/etfs/nvdl/` | `2026-12-15T04:54:28Z` | **200** | `422,616` | `3076e5d2e36c929abe0b5c4e92643b94b2db50a5c2b6ea1cb4d91d368a89561f` |
| `dir_home` | `https://www.direxion.com/etfs?filter=single-stock` | `2026-12-15T04:54:55Z` | **200** | `1,526,377` | `33410e49a53d16723924fa3b028d80c0796d9d110fcf2a063c9d90cad8c6e40b` |

*(Note: Old Direxion `/product/nvda-bull-bear-2x-1x-etfs` and `/product/tsla-bull-bear-etfs` slugs returned HTTP 404.)*

---

## 2. Verified Facts by Domain

### A. Shared US Equity Execution, Shorting & Regulatory Fees (F1, F2, F3)

- **IBKR Pro US Stocks (`ibkr_stocks`):**
  - **IBKR Pro Fixed:** `USD 0.005`/share (`$1.00` minimum on 100 sh @ `$25`, `$5.00` on 1,000 sh @ `$25`, `0.5%` max per order; `$2.50` on 1,000 sh @ `$0.25`).
  - **IBKR Pro Tiered ($\le$ 300,000 shares/mo):** `USD 0.0035`/share base commission + pass-through third-party fees:
    - SEC Transaction Fee: `USD 0.0000206 * Value of Aggregate Sales`
    - FINRA Trading Activity Fee (TAF): `USD 0.00 * Quantity Sold` (per IBKR page footnote 5)
    - FINRA Consolidated Audit Trail (CAT) Fee: `USD 0.000003 * Quantity`
    - NSCC / DTC Clearing Fees: `USD 0.00020` per share
    - NYSE Pass-Through: `Commissions * 0.000175`; FINRA Pass-Through: `Commissions * 0.00056`
    - *(Plus exchange add/remove liquidity fees or rebates under Tiered.)*
  - **IBKR Lite:** `$0.00` US residents only (subject to payment for order flow / SmartRouting exclusions).
- **Alpaca Trading API Margin, Intraday & Shorting (`alpaca_margin_md`, `alpaca_reg_fees_md`):**
  - **Intraday leverage cost:** `"if you deposited $10,000 and bought $15,000 worth of stock that you liquidated the same day, you would not incur any interest expense."` Margin interest (`6.75%` non-elite / `5.25%` elite annual `/ 360`) applies only to end-of-day settlement-date debit balances.
  - **Easy-to-Borrow (ETB):** `5,000+` ETB securities with **`$0` locate and `$0` borrow fees** for Trading API users.
  - **Hard-to-Borrow (HTB):** Single-use, non-refundable locates in 100-share round lots + daily borrow fee (`3` days charged over Friday settlement).
  - **Regulatory fees (`alpaca_reg_fees_md`):** Equities incur FINRA TAF (sells only) + FINRA CAT (buys and sells), accrued intraday and **rounded up to `$0.01` at EOD** (exact rate table lives in linked PDFs on `alpaca.markets/disclosures`).

### B. US Equities SIP & OPRA Market Data Feeds (F1, F2)

- **Alpaca Market Data Trading API Plans (`alpaca_md_about_md`, `alpaca_stock_ws_md`, `alpaca_stock_rt_md`, `alpaca_option_rt_md`):**
  - **Scope:** Trading API plans apply `"For individual traders using Alpaca's trading platform directly"` (personal trading app; Broker API commercial platform plans start at `$500–$2,000/mo` + `$1,000/mo` options).
  - **Basic (Free):** Real-time **IEX only** (max **30** equity symbols) and **Indicative** options feed (max **200** quotes); historical SIP queries restricted on the latest 15 minutes; `200` historical API calls/min.
  - **Algo Trader Plus (`$99 / month`):**
    - **Equities SIP (`wss://stream.data.alpaca.markets/v2/sip`):** All US Stock Exchanges (CTA + UTP consolidated tape), **Unlimited** WebSocket symbol subscriptions, historical since 2016 with **no 15-minute restriction**, `10,000` calls/min.
      - Trade schema: `T="t"`, `S`, `i` (trade ID), `x` (exchange), `p`, `s`, `c` (`array<string>` trade conditions), `t` (RFC-3339 nanosecond), `z` (tape `A`/`B`/`C`); automatic `T="c"` corrections and `T="x"` cancels (`"C"`/`"E"`).
      - Quote schema: `T="q"`, `S`, `ax`/`ap`/`as`, `bx`/`bp`/`bs` (round lots), `c`, `t`, `z`.
    - **Options OPRA (`wss://stream.data.alpaca.markets/v1beta1/opra`):** Direct OPRA feed, **MsgPack-only** (`Content-Type: application/msgpack`), **1,000 quotes WebSocket subscription limit** (`*` wildcard disallowed with error `413`; >1,000 returns error `405`). Astra's 960-contract budget fits *inside* the 1,000-quote cap on 1 connection (standard connection limit = 1 per endpoint unless higher subscription).
    - **OPRA Trade Condition Codes (`alpaca_md_faq_md` lines 383–418):** Explicitly separates single-leg electronic/ISO from multi-leg & stock-option spreads in `c`:
      - Canceled/Late: `A`–`G` (`A` Canceled, `B` Late/Out of Sequence, `C` Last & Canceled, `D` Late, `E` Opening & Canceled, `F` Opening/Late/Out of Sequence, `G` Only Trade & Canceled).
      - Single-leg clean: `I` (Automatic Execution), `S` (Intermarket Sweep Order), `a` (Single Leg Auction Non ISO), `b` (Single Leg Auction ISO), `c` (Single Leg Cross Non ISO), `d` (Single Leg Cross ISO), `e` (Single Leg Floor).
      - **Multi-leg / Stock-Options:** `f` (Multi Leg auto-electronic), `g` (Multi Leg Auction), `h` (Multi Leg Cross), `i` (Multi Leg floor), `j` (Multi Leg auto-electronic vs single leg(s)), `k` (Stock Options Auction), `l` (Multi Leg Auction vs single leg(s)), `m` (Multi Leg floor vs single leg(s)), `n` (Stock Options auto-electronic), `o` (Stock Options Cross), `p` (Stock Options floor), `q` (Stock Options auto-electronic vs single leg(s)), `r` (Stock Options Auction vs single leg(s)), `s` (Stock Options floor vs single leg(s)).
- **Databento (`databento_datasets`, `databento_pricing`):** Confirms `OPRA` and `Databento US Equities` / venue-level feeds (`Nasdaq TotalView-ITCH`, `NYSE Integrated`, `MEMX`, `Cboe`, etc.) exist; exact per-GB/subscription USD pricing on `databento.com/pricing` is JS-rendered and not in static HTML.

### C. Single-Stock Leveraged ETF Filings & Holdings Disclosures (F3)

- **GraniteShares Form 497 (`0001689873/000149315225019490/form497.htm`):**
  - NAV determined daily as of close of regular NASDAQ trading (`"ordinarily 4:00 p.m., Eastern time"`).
  - Creation/Redemption orders: `"Notwithstanding the foregoing, the Trust may, but is not required to, permit Orders until 4:00 p.m., Eastern time, or until the market close (in the event the Exchange closes early or there is an earlier order window cut-off time)."` Earlier cut-off times, if any, live in the private Participant Agreement / order form (also notes federal funds on settlement date due by `2:00 p.m. or 3:00 p.m. Eastern time`).
  - Custodian publishes Portfolio Deposit / Fund Securities via NSCC `"immediately prior to the opening of business on the Exchange (currently 9:30 a.m. Eastern time)"`.
  - Fixed Creation/Redemption Transaction Fee: up to `$300` + variable up to `5%`.
  - Daily holdings file link present on `graniteshares.com/institutional/us/en-us/etfs/nvdl/` (`href="/media/.../nvdl_holdings_file_YYYYMMDD.xls"` — file itself not fetched to respect `[2026-11-01, 2027-01-31)` embargo).
- **Direxion Form 497 (`0001424958/000119312524083669/d820246d497.htm`):**
  - Creation Unit = `25,000` shares.
  - NAV uses NASDAQ Official Closing Price (`NOCP`, as of `4:00:02 p.m. Eastern Time`); swaps are ASC 820 Level 2/3 fair-valued `"based on the closing value of the underlying reference instrument"`.
  - Rebalancing & counterparty risk: `"At the close of the markets each trading day, the Adviser rebalances the Fund's portfolio so that its exposure to [underlying] is consistent with the Fund's investment objective."` Also explicitly discloses swap counterparty early-termination risk on extreme intraday moves (`>50%`).
  - AP Creation/Redemption order cutoff: `"must be received in good order by the transfer agent by 4:00 p.m. Eastern Time or earlier if the relevant Exchange or any relevant bond market closes earlier than normal"`.
  - Portfolio Deposit / Redemption Securities published via NSCC `"immediately prior to the opening of business on the Exchange or the night before"` (`T+1` settlement effective May 28, 2024).
  - Fixed Transaction Fee: `$250` NSCC (`up to 300%` outside NSCC) + variable up to `2%`.

---

## 3. Explicit `[STILL UNVERIFIED / GAP]` Items (Passed to Astra Phase 2)

1. **Actual live spreads, queue depth, and slippage (F1, F2, F3):** Not verifiable from documentation; must be measured prospectively on live SIP/OPRA quotes.
2. **Exact Alpaca brokerage regulatory fee cents/share & OPRA exchange-fee pass-throughs:** `alpaca.markets/disclosures` links external PDFs (`06302026 PUBLIC Alpaca Securities SoFC.pdf`, etc.) not parsed here; IBKR Pro Tiered exchange add/remove fee schedules vary by venue.
3. **Databento OPRA / US equities pricing:** JS-rendered on `databento.com/pricing`.
4. **Live OPRA condition-code completeness & quote-vs-trade clock alignment (F2):** Whether every options exchange tags multi-leg (`f`–`m`) vs. single-leg (`I`, `S`) reliably on `wss://stream.data.alpaca.markets/v1beta1/opra`, and exact OPRA-to-SIP clock skew/jitter under burst load.
5. **Exact IBKR/Alpaca HTB borrow rates & ETB status for specific target tickers (F1, F2, F3):** Dynamic intraday/daily borrow lists; intraday shorts closed before EOD still avoid overnight margin/debit interest on Alpaca, while HTB locate rules must be checked per ticker.
6. **Intraday AP creation/redemption activity & swap-counterparty hedging window (F3):** SEC Form 497 filings establish daily NSCC pre-open basket publication and a `4:00 p.m. ET` (or private Participant Agreement earlier) AP order cutoff, but do **not** disclose whether swap counterparties receive AP notice or begin hedging before `15:45 ET`, nor whether GraniteShares/Direxion publish intraday shares-outstanding changes before `T+1` morning. Exact current Direxion daily CSV download URLs also remain unverified after `/product/*` 404s.
