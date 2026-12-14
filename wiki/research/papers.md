# Research subprojects and working papers

Working papers and proposed studies are stored under `subprojects/<slug>/` with project notes in `wiki/research/<slug>/`. Papers without lab results are proposals; synthetic probes test mechanics only and establish no real-world trading edge.

## Papers and proposals

| Study | Core question | Paper | Source | Key pre-spend gate |
|---|---|---|---|---|
| [Confirmation Wall](confirmation-wall/index.md) | How much evidence confirms an edge after search? | [52 pages](../../subprojects/confirmation-wall/whitepaper.pdf) | [TeX](../../subprojects/confirmation-wall/whitepaper.tex) | Complete Kernel2 implementation before Study 2 |
| [Agent Selection](agent-selection/index.md) | Does an agent select better than a rule given identical candidates? | [7 pages](../../subprojects/agent-selection/whitepaper.pdf) | [TeX](../../subprojects/agent-selection/whitepaper.tex) | Resolve `agy` attestation & independent seed custody |
| [A · Payroll revisions](payroll-revisions/index.md) | Do revision details predict 08:45–15:00 ET Treasury futures drift? | [7 pages](../../subprojects/payroll-revisions/whitepaper.pdf) | [TeX](../../subprojects/payroll-revisions/whitepaper.tex) | Reconstruct pre-08:45 vintages, consensus & ZT quotes |
| [B · Milestone delays](milestone-delays/index.md) | Do registry/SEC edits anticipate clinical timetable slippage? | [6 pages](../../subprojects/milestone-delays/whitepaper.pdf) | [TeX](../../subprojects/milestone-delays/whitepaper.tex) | Deploy prospective capture (`nix run .#capture-b`) |
| [C · Panama Canal](panama-canal/index.md) | Do canal delays predict importer return spreads? | [6 pages](../../subprojects/panama-canal/whitepaper.pdf) | [TeX](../../subprojects/panama-canal/whitepaper.tex) | Audit 60 importers blind to equity returns |
| [D · Weather markets](weather-markets/index.md) | Does forecaster prose improve temperature bracket probabilities? | [5 pages](../../subprojects/weather-markets/whitepaper.pdf) | [TeX](../../subprojects/weather-markets/whitepaper.tex) | Reopen only with calibrated `06Z–06Z` guidance & receipt logs |
| [E · Funding dispersion](funding-dispersion/index.md) | Does cross-venue predicted funding predict 15m relative returns? | [6 pages](../../subprojects/funding-dispersion/whitepaper.pdf) | [TeX](../../subprojects/funding-dispersion/whitepaper.tex) | Verify 3-venue overlap & Tardis mappings before spend |
| [F · Learned discovery](learned-discovery/index.md) | Can a small trained specialist beat a generalist at proposing formulas? | [5 pages](../../subprojects/learned-discovery/whitepaper.pdf) | [TeX](../../subprojects/learned-discovery/whitepaper.tex) | Certify exact subset targets beyond toy grammar |

Studies A–E originated as user-supplied Gemini Deep Research briefs (`2026-12-12`); Study F originated from a user-supplied Deep Research report (`2026-12-13`). See [survey provenance and verification limits](literature-receipts.md) and [proposal prompts](proposal-prompts.md). Before scoring any real-world hypothesis, require dated sources, licenses, content hashes, publication vs. receipt clocks, and a frozen protocol separating forecasts from execution.

## Building papers

Build a single paper PDF with `nix build .#whitepaper-<slug>` (for example `nix build .#whitepaper-agent-selection`) or build all PDFs under `result/` with `nix build .#whitepapers`.

Conventions enforced by Nix checks (`whitepapers` and `whitepaper-copies`):
- Keep each standalone `whitepaper.tex` and compiled `whitepaper.pdf` in `subprojects/<slug>/` and register the slug in `paperProjects` inside [`flake.nix`](../../flake.nix).
- Copy the preamble of [`subprojects/confirmation-wall/whitepaper.tex`](../../subprojects/confirmation-wall/whitepaper.tex) verbatim through `\title{` (verified at build time).
- Label proposals **Literature review and proposed study** on the title page and abstract, keep reported literature results distinct from lab checks, and inspect rendered pages before updating the committed `whitepaper.pdf`.
