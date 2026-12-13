# D · Weather markets

[Paper](../../../subprojects/weather-markets/whitepaper.pdf) · [LaTeX](../../../subprojects/weather-markets/whitepaper.tex) · [Proposal](proposal.md) ·
[Weather probe](../../../pods/ocaml/weather.ml) · [Survey record](../literature-receipts.md)

Does a forecaster's discussion improve next-day high-temperature bracket
probabilities beyond blended guidance and a mechanical text rule?

`nix run .#weather` tests one invented station-day. The first eligible
correction arrives before its original. A newer blend arrives during the
60-second response window, too late for the snapshot. A later retraction
and edit cannot rewrite the lock or citations. Seven of ten constructed
responses fall back to the mechanical forecast. Scorer controls use the
outcome only after forecasts lock. No reader skill or market result follows.

## KORD · stopped at the metadata gate

The [frozen inventory](../../../audit/context/2026-12-12-weather-coverage.md)
requires the first current LOT discussion in [17:00, 23:00) fixed CST,
a prior discussion and observation, compatible guidance and a separately
verifiable midnight-to-midnight high. In all [four probes](../../../audit/context/2026-12-12-wave8-results.md#d0)
the sampled NBM maximum covered only 06:00–18:00 and lacked daily
quantiles. [Wave 9 source checks](../../../audit/context/2026-12-13-wave9-sources.md)
confirmed NWSI 10-1004 (`CLI`) and NCEI LCD both use fixed CST (`06Z–06Z`)
year-round, NBM/MOS `TMAX` covers daytime `12Z–00Z` only, and HRRR is
deterministic; only raw uncalibrated 31-member GEFS (`12Z` `f024–f042`)
spans `06Z–06Z` before `17:00` CST. [Wave 10 `.idx` probes](../../../audit/context/2026-12-13-wave10-probes.md#1-study-d--aws-noaa-gefs-pds-idx--license-probe-pre-2026-11-01-dates)
confirmed HTTP 200 on `148/148` pre-2026-11-01 `.idx`/`.grb2` checks (`gec00`+`gep01..30`
on `20261015`, plus sample `20260715`/`20260115`), `TMAX` 6h records at ~`09:54–10:09 CST`
S3 `Last-Modified`, and open NOAA NODD reuse. Keep NBM-based D0 stopped; GEFS
is uncalibrated NWP and S3 `Last-Modified` does not replace client receipt logging.
No market data or outcomes used.

Build from the root: `nix build .#whitepaper-weather-markets`.
