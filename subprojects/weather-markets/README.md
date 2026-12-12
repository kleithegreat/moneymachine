# D · Weather markets

[Paper](whitepaper.pdf) · [LaTeX](whitepaper.tex) · [Proposal](proposal.md) ·
[Weather probe](../../pods/ocaml/weather.ml) · [Survey record](../../docs/literature-receipts.md)

Does a forecaster's discussion improve next-day high-temperature bracket
probabilities beyond blended guidance and a mechanical text rule?

`nix run .#weather` tests one invented station-day. The first eligible
correction arrives before its original. A newer blend arrives during the
60-second response window, too late for the snapshot. A later retraction
and edit cannot rewrite the lock or citations. Seven of ten constructed
responses fall back to the mechanical forecast. Scorer controls use the
outcome only after forecasts lock. No reader skill or market result follows.

Next choose one station, observation day and issuance window. Freeze
coverage criteria before checking whether dated discussions, NBM cycles
and station highs can be joined. Distinguish modelled archive latency from
measured receipt. The weather-only check requires no exchange data.

Build from the root: `nix build .#whitepaper-weather-markets`.
