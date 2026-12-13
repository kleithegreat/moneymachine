# What data would make each study possible?

The [feed plan](../operations.md#poll-coverage) counts endpoints, not
independent sources. Of 644 configured feeds, 607 are rates/DDP. The live
recorder at `d8bbc35` has 642. [Canada and Brazil](../architecture.md#daily-central-bank-snapshots)
have dated sample checks but have not been deployed. No license or purchase
is implied by a source lead.

| Study | Acquire first | Decision clock and reason to stop |
|---|---|---|
| [D · Weather](weather-markets/index.md) | NOAA NBM inventories, LOT discussion versions, KORD observations and daily resolution metadata. Check each archive's reuse terms. | **Stopped at metadata.** NWS CLI and NCEI LCD use fixed CST (`06Z–06Z`) year-round; NBM/MOS `TMAX` covers daytime `12Z–00Z` only; HRRR is deterministic. Only raw uncalibrated 31-member GEFS (`12Z` `f024–f042`) aligns on `06Z–06Z` pre-`17:00` CST. |
| [B · Milestones](milestone-delays/index.md) | ClinicalTrials.gov version history, EDGAR filing bytes and dated sponsor links including delistings. Verify history retention, access rules and crosswalk rights. | [Public interfaces alone fail the Monday clock](../../audit/context/2026-12-13-milestone-sources.md). CT.gov v2 serves latest only; AACT is behind auth and daily batch ETL; EDGAR `master.idx` is nightly and `acceptanceDateTime` != dissemination. Prospective capture (~150–450 MB/mo) specified in [Wave 9 review](../../audit/context/2026-12-13-wave9-sources.md). |
| [C · Panama](panama-canal/feasibility.md) | Canal Authority advisories, licensed manifests, independent transit evidence and dated ownership links. | Audit 60 importers blind to returns. Defer equity data if route or ownership ambiguity changes exposure, or too few independent shocks remain. |
| [E · Funding](funding-dispersion/feasibility.md) | Binance, OKX and Bybit instrument rules, raw predicted-rate messages and book updates. Check venue and vendor rights separately. | [Wave 9 review](../../audit/context/2026-12-13-wave9-sources.md): `r`/`lastFundingRate` are live predicted rates while `data.binance.vision` holds settled rates only; `/fapi/v1/fundingInfo` omits defaults, lacks history and has no WS stream. `nix run .#funding-probe` passes synthetic counterexamples and causal outages; live/raw capture still required. |
| [A · Payroll](payroll-revisions/feasibility.md) | Direct `bls.gov` release bytes, pre-lock consensus snapshots and quote/roll coverage samples. Reject FRED/ALFRED API. | **ALFRED No-Go** ([Wave 9 review](../../audit/context/2026-12-13-wave9-sources.md)): `realtime_start` is date-only (collapsing `08:30` releases and post-`08:45` errata) and FRED Terms of Use prohibit AI/ML/LLM development and wholesale caching. Keep restricted CME data kernel-only under [the source registry](../../venue/sources.toml). |

For every candidate record source version, rights, raw hash, observation
period, issue and receipt, supersession and gaps. Keep inferred historical
availability separate from measured receipt.

## An edition code is not a release

OECD (2026), [STES CL_EDITION 1.0](https://sdmx.oecd.org/public/rest/v1/codelist/OECD.SDD.STES/CL_EDITION/1.0),
accessed 2026-12-13 UTC. HTTP 200, SDMX structure XML 2.1, agency
`OECD.SDD.STES`, 70,366 bytes, SHA-256
`e39165167d101a2b81622118f17af0a9e668ec4c5137989b0c23fca6b6ef7fb9`.
The 359 codes span `199902`–`202812`, including future editions. The list
describes allowed values. Reject the proposed daily release detector.
Reconsider a bounded vintage query with actual publication and revision
evidence after reviewing the [registered terms](../../venue/sources.toml).
