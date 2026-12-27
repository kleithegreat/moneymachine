# Research subprojects and working papers

Working papers and proposed studies are stored under `subprojects/<slug>/` with project notes in `wiki/research/<slug>/`. Papers without lab results are proposals; synthetic probes test mechanics only and establish no real-world trading edge.

## Papers and proposals

| Study | Core question | Paper | Source | Key pre-spend gate |
|---|---|---|---|---|
| [Confirmation Wall](confirmation-wall/index.md) | How much evidence confirms an edge after search? | [52 pages](../../subprojects/confirmation-wall/whitepaper.pdf) | [TeX](../../subprojects/confirmation-wall/whitepaper.tex) | Complete Kernel2 implementation before Study 2 |
| [Agent Selection](agent-selection/index.md) | Does an agent select better than a rule given identical candidates? | [7 pages](../../subprojects/agent-selection/whitepaper.pdf) | [TeX](../../subprojects/agent-selection/whitepaper.tex) | Resolve `agy` attestation & independent seed custody |
| [A · Payroll revisions (Parked)](payroll-revisions/index.md) | Do revision details predict 08:45–15:00 ET Treasury futures drift? | [7 pages](../../subprojects/parked/payroll-revisions/whitepaper.pdf) | [TeX](../../subprojects/parked/payroll-revisions/whitepaper.tex) | Parked (2026-12-14): event scarcity (~3/90d) |
| [B · Milestone delays (Parked)](milestone-delays/index.md) | Do registry/SEC edits anticipate clinical timetable slippage? | [6 pages](../../subprojects/parked/milestone-delays/whitepaper.pdf) | [TeX](../../subprojects/parked/milestone-delays/whitepaper.tex) | Parked (2026-12-14): delay $\ne$ return; 150d clock |
| [C · Panama Canal (Parked)](panama-canal/index.md) | Do canal delays predict importer return spreads? | [6 pages](../../subprojects/parked/panama-canal/whitepaper.pdf) | [TeX](../../subprojects/parked/panama-canal/whitepaper.tex) | Parked (2026-12-14): 0–3 independent shocks/90d |
| [D · Weather markets](weather-markets/index.md) | Does forecaster prose improve temperature bracket probabilities? | [5 pages](../../subprojects/weather-markets/whitepaper.pdf) | [TeX](../../subprojects/weather-markets/whitepaper.tex) | Conditional pivot only: executable Kalshi `TMAX` P&L |
| [E · Funding dispersion (Parked)](funding-dispersion/index.md) | Does cross-venue predicted funding predict 15m relative returns? | [6 pages](../../subprojects/parked/funding-dispersion/whitepaper.pdf) | [TeX](../../subprojects/parked/funding-dispersion/whitepaper.tex) | Parked (2026-12-14): no lawful US execution leg |
| [F · Learned discovery](learned-discovery/index.md) | Can a small trained specialist beat a generalist at proposing formulas? | [5 pages](../../subprojects/learned-discovery/whitepaper.pdf) | [TeX](../../subprojects/learned-discovery/whitepaper.tex) | Certify exact subset targets beyond toy grammar |

Studies A–E originated as user-supplied Gemini Deep Research briefs (`2026-12-12`); Study F originated from a user-supplied Deep Research report (`2026-12-13`). See [survey provenance and verification limits](literature-receipts.md) and [archived proposal prompts](https://github.com/kleithegreat/moneymachine/blob/013d07f84d1c947d7452b9ef754ecbd0c2d4f37e/wiki/research/proposal-prompts.md). Before scoring any real-world hypothesis, require dated sources, licenses, content hashes, publication vs. receipt clocks, and a frozen protocol separating forecasts from execution.

## Building papers

Build a single paper PDF with `nix build .#whitepaper-<slug>` (for example `nix build .#whitepaper-agent-selection`) or build all PDFs under `result/` with `nix build .#whitepapers`.

Conventions enforced by Nix checks (`whitepapers` and `whitepaper-copies`):
- Keep each standalone `whitepaper.tex` and compiled `whitepaper.pdf` in `subprojects/<slug>/` (or `subprojects/parked/<slug>/` for parked proposals) and register its path in `paperProjects` inside [`flake.nix`](../../flake.nix).
- Copy the preamble of [`subprojects/confirmation-wall/whitepaper.tex`](../../subprojects/confirmation-wall/whitepaper.tex) verbatim through `\title{` (verified at build time).
- Label proposals **Literature review and proposed study** on the title page and abstract, keep reported literature results distinct from lab checks, and inspect rendered pages before updating the committed `whitepaper.pdf`.
