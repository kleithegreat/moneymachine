# Wave 9 · source qualification, S4b accounting/power, and synthetic checks

2026-12-13, Gemini 4 Neon (High) via `agy` (empirical source review, read-only),
Claude Opus 5.5 (High) via `claude -p` (attestation probe, `funding-probe`, `s4b_cli`),
and Gemini 4 Neon (High) via `agy` (`ledger-audit`, `feed_health` tests, wiki MathML/tables).
No market outcomes, protected paths, or `[2026-11-01, 2027-01-31)` records read.

## 1. Empirical source qualification (W9-1)

1. **A · Payroll revisions (`FRED` / `ALFRED` API rejected):**
   - `api.stlouisfed.org/fred/series/observations` (`realtime_start`, `realtime_end`)
     and `vintagedates` have `YYYY-MM-DD` date granularity only; `fred/series`
     `last_updated` reflects only the latest update, not historical vintages.
   - **Intraday erratum counterexample:** an `08:30` ET release followed by an
     `09:12` ET correction after the `08:45` ET lock collapses onto one
     `realtime_start` date holding the post-`09:12` value. ALFRED also omits
     BLS Table B-1 text and response rates.
   - **Licensing blocker:** St. Louis Fed FRED® Services & API Terms of Use
     (`https://fred.stlouisfed.org/legal/`) explicitly prohibit AI/ML/LLM
     development or training and wholesale caching/archiving. Reject FRED/ALFRED
     API; use direct U.S. public-domain BLS (`bls.gov`) prospective `08:30–08:45`
     ET capture plus vendor pre-`08:30` consensus and CME `ZT` coverage samples.

2. **D · Weather markets (`KORD` observation-day and guidance windows):**
   - **NWSI 10-1004** (`CLI`) and **NCEI LCD** both define the `KORD`
     observation day as midnight–midnight **fixed CST (`06:00Z–06:00Z`) year-round**,
     ignoring Daylight Saving Time.
   - **NBM v4.2 (`core`/`qmd`/bulletins `NBS`/`NBE`) and GFS/NAM MOS (`X/N`)**
     provide 12-hour daytime `TMAX` (`12Z–00Z` = `06:00–18:00` CST), never
     24-hour `06Z–06Z` `TMAX` quantiles. **HRRR** is deterministic only.
   - **Counterexample:** a `02:00` CST cold front (`48 °F` at `00:05` CST,
     `29 °F` daytime `12Z–00Z`) yields a `19 °F` contract mismatch against `CLI`.
   - **GEFS v12 lead (`noaa-gefs-pds`):** `12Z` cycle `pgrb2sp25` 6-hour `TMAX`
     intervals (`f024`/`f030`/`f036`/`f042`) span `06Z–06Z` across 31 ensemble
     members (`gec00` + `gep01..30`) before `17:00` CST, but are raw uncalibrated
     `0.25°` NWP rather than NBM blended guidance. Keep NBM-based D0 stopped.

3. **B · Milestone delays (archives insufficient → prospective capture spec):**
   - `ClinicalTrials.gov` OpenAPI v2 serves only the latest version (`lastUpdatePostDate`
     date-only; legacy RSS deprecated; `/api/v2/version` gives `dataTimestamp`).
     AACT (`aact.ctti-clinicaltrials.org/snapshots`) requires auth and is a daily
     batch ETL unable to certify `< 10:00` NY Monday receipt.
   - SEC EDGAR `master.idx` is compiled nightly after `22:00` ET (`filingDate` only);
     Reg S-T Rule 13 (`17:30` ET cutoff) makes `acceptanceDateTime` diverge from
     public `getcurrent` Atom dissemination (post-`17:30` filings wait until
     `06:00` ET next business day; a `09:58` ET acceptance with 3-min lag
     disseminates at `10:01` ET).
   - **Prospective capture plan:** poll `/api/v2/version` + `LastUpdatePostDate`
     sweeps (incl. Monday `09:45` ET pre-cutoff) and EDGAR `getcurrent` Atom
     every `60s` (`05:55–22:05` ET) + nightly `master.idx`, storing `zstd` raw
     blobs by `sha256_raw` with NTP UTC `lab_fetch_start_utc_ns` /
     `lab_receipt_complete_utc_ns` and explicit `UNCHANGED`/`MODIFIED`/`MISSING_OR_WITHDRAWN`
     ledger rows (~150–450 MB/month compressed after ~1.5–2.5 GB initial baseline).

4. **E · Funding dispersion (`Binance USDⓈ-M` & `funding-probe`):**
   - Direct fetch of `developers.binance.com` remains blocked (HTTP 202 / 0 bytes).
     Indexed Binance docs & FAQs indicate `@markPrice@1s` `r` and REST
     `/fapi/v1/premiumIndex` `lastFundingRate` are live predicted upcoming rates,
     while `/fapi/v1/fundingRate` and `data.binance.vision` store settled rates
     only. `/fapi/v1/fundingInfo` omits baseline 8h/default-cap symbols, lacks
     effective-time history, and has no WebSocket stream.
   - **`nix run .#funding-probe`:** 23 gate reports audited, 77 checks, 0 failures.
     Reproduces the §3 `+1.0 bp/h` stale-peer/forward-fill jump and `8h -> 4h`
     interval-scaling counterexamples, verifies decoupled quote-age (`< 2s` / `< 1s`)
     vs funding-delay (`+0.5/+2/+10s` symmetric, `+5s` Bybit) attrition, and
     confirms zero-lookahead causal outages (`>= 5s` silence -> `60s` recovery).

## 2. S4b attestation probe & power sizing (`nix run .#readiness -- --power`)

- **Claude Code JSON attestation probe (`claude -p --model claude-opus-5-5 --effort high --no-session-persistence --output-format json`):**
  returned `session_id`, `uuid`, `total_cost_usd` (`0.1051128`), `usage`
  (`input_tokens`, `output_tokens`, `cache_creation_input_tokens`,
  `cache_read_input_tokens`), and `modelUsage["claude-opus-5-5"].{canonicalModel,provider,costUSD,costBasis}`.
  *(Operational note: both Anthropic first-party and `agy` third-party Claude Opus 5.5
  pools hit 5-hour rate limits during Wave 9.)*
- **`readiness --power` (1,000 dev packets/stratum, two-sided `α=0.05`, 80% power, `z=2.801585`):**

| Contrast | Subset | Paired SD | N=40 (SE / MDE) | N=80 (SE / MDE) | N=120 (SE / MDE) | N=200 (SE / MDE) |
|---|---|---:|---:|---:|---:|---:|
| `screen-base` | `all` | `0.10765` | `0.01702 / 0.04768` | `0.01204 / 0.03372` | `0.00983 / 0.02753` | `0.00761 / 0.02132` |
| `screen-base` | `missing-driver` (`0.6N`) | `0.13725` | `0.02802 / 0.07849` | `0.01981 / 0.05550` | `0.01617 / 0.04532` | `0.01253 / 0.03510` |
| `screen-fixed` | `missing-driver` (`0.6N`) | `0.13736` | `0.02804 / 0.07855` | `0.01983 / 0.05554` | `0.01619 / 0.04535` | `0.01254 / 0.03513` |
| `oracle-screen` | `missing-driver` (`0.6N`) | `0.13328` | `0.02720 / 0.07622` | `0.01924 / 0.05389` | `0.01571 / 0.04400` | `0.01217 / 0.03409` |
| `diverse-screen` | `all` | `0.05046` | `0.00798 / 0.02235` | `0.00564 / 0.01580` | `0.00461 / 0.01290` | `0.00357 / 0.009996` |
