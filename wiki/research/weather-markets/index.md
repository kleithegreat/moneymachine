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
quantiles. This is a product mismatch, not evidence about reader skill
or the other 96 days. Reopen only with documented compatible guidance,
revision coverage, rights and a timing convention. Modelled latency
cannot certify receipt. No market data or outcomes used.

Build from the root: `nix build .#whitepaper-weather-markets`.
