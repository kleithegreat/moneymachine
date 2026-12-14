# D · Weather markets

[Paper](../../../subprojects/weather-markets/whitepaper.pdf) · [LaTeX](../../../subprojects/weather-markets/whitepaper.tex) · [Proposal](proposal.md) · [Weather probe](../../../pods/ocaml/weather.ml) · [Survey record](../literature-receipts.md)

Does reading a National Weather Service forecaster's Area Forecast Discussion (`AFD`) improve next-day high-temperature bracket probabilities beyond numerical guidance and a mechanical text baseline?

`nix run .#weather` tests synthetic clock and lock controls on one invented station-day: an eligible correction arriving before its original, a newer blend arriving inside the 60-second response window too late for the snapshot, and later retractions that cannot rewrite locked citations (seven of ten constructed responses fall back to the mechanical forecast). Scorer controls read the outcome only after forecasts lock. No reading skill or market return follows.

## Chicago O'Hare (`KORD`) · stopped at the metadata gate

The [frozen coverage protocol](../../../audit/context/2026-12-12-weather-coverage.md) requires the first current Chicago forecast office (`LOT`) discussion in `[17:00, 23:00)` fixed Central Standard Time (`CST`), a prior discussion and observation, compatible numerical guidance, and a verifiable midnight-to-midnight daily high.

- **Why the NBM design stopped:** National Weather Service Daily Climate Reports (`CLI`) and National Centers for Environmental Information Local Climatological Data (`LCD`) both settle on fixed CST (`06:00–06:00 UTC`) year-round, whereas National Blend of Models (`NBM`) and Model Output Statistics (`MOS`) `TMAX` fields cover daytime hours (`12:00–00:00 UTC`) only ([four probes](../../../audit/context/2026-12-12-wave8-results.md#d0); [Wave 9 review](../../../audit/context/2026-12-13-wave9-sources.md)), and the High-Resolution Rapid Refresh (`HRRR`) model is deterministic (no ensemble spread).
- **Candidate alternative (`GEFS`):** Only raw uncalibrated 31-member Global Ensemble Forecast System (`GEFS`, `12Z` cycle `f024–f042`) spans `06:00–06:00 UTC` before `17:00 CST`. [Wave 10 `.idx` probes](../../../audit/context/2026-12-13-wave10-probes.md#1-study-d--aws-noaa-gefs-pds-idx--license-probe-pre-2026-11-01-dates) confirmed HTTP 200 on `148/148` pre-`2026-11-01` `.idx`/`.grb2` files on AWS `noaa-gefs-pds` (`gec00` + `gep01..30` on `20261015`, plus `20260715`/`20260115`), 6-hour `TMAX` records with S3 `Last-Modified` around `09:54–10:09 CST`, and open reuse under NOAA Open Data Dissemination (`NODD`). Keep the NBM-based study stopped; reopening requires a calibration plan for raw GEFS output and client receipt logging (S3 `Last-Modified` is server write time, not client receipt). No market data or outcomes were accessed.

Build the paper PDF from the repository root with `nix build .#whitepaper-weather-markets`.
