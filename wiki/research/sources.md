# What data would make each study possible?

The [feed plan](../operations.md#poll-coverage) counts endpoints, not
independent sources. Of 644 configured feeds, 607 are rates/DDP. The live
recorder at `d8bbc35` has 642. [Canada and Brazil](../architecture.md#daily-central-bank-snapshots)
have dated sample checks but have not been deployed. No license or purchase
is implied by a source lead.

| Study | Acquire first | Decision clock and reason to stop |
|---|---|---|
| [D · Weather](weather-markets/index.md) | NOAA NBM inventories, LOT discussion versions, KORD observations and daily resolution metadata. Check each archive's reuse terms. | **Stopped at metadata.** Sampled maximum interval and distribution do not meet the fixed-CST day contract. No substitute guidance or exchange feed. |
| [B · Milestones](milestone-delays/index.md) | ClinicalTrials.gov version history, EDGAR filing bytes and dated sponsor links including delistings. Verify history retention, access rules and crosswalk rights. | [Public interfaces alone fail the Monday clock](../../audit/context/2026-12-13-milestone-sources.md). Need receipt logs and withdrawal coverage; AACT retention unverified. |
| [C · Panama](panama-canal/feasibility.md) | Canal Authority advisories, licensed manifests, independent transit evidence and dated ownership links. | Audit 60 importers blind to returns. Defer equity data if route or ownership ambiguity changes exposure, or too few independent shocks remain. |
| [E · Funding](funding-dispersion/feasibility.md) | Binance, OKX and Bybit instrument rules, raw predicted-rate messages and book updates. Check venue and vendor rights separately. | [Partial field verification](../../audit/context/2026-12-13-funding-fields.md). Require warm-up, comparable intervals, original funding age and quotes younger than two seconds. An unrelated ticker update cannot establish freshness. |
| [A · Payroll](payroll-revisions/feasibility.md) | Dated BLS releases and pre-lock consensus snapshots. Request quote and roll coverage statistics before any purchase. | Verify receipt before the New York decision. Keep restricted CME data kernel-only under the [source registry](../../venue/sources.toml); no quote access for agents. |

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
