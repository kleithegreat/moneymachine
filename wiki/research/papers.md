# Research subprojects

## Working papers

| Question | Project | Paper | Source |
|---|---|---|---|
| How much evidence does it take to confirm an edge after a search? | [Confirmation Wall](confirmation-wall/index.md) | [52 pages](../../subprojects/confirmation-wall/whitepaper.pdf) | [TeX](../../subprojects/confirmation-wall/whitepaper.tex) |
| Does an agent choose better than a rule given the same information? | [Agent Selection](agent-selection/index.md) | [7 pages](../../subprojects/agent-selection/whitepaper.pdf) | [TeX](../../subprojects/agent-selection/whitepaper.tex) |

## Literature reviews and proposed studies

| Question | Project and feasibility | Paper | Source |
|---|---|---|---|
| Do revision details predict release-day drift? | [A · Payroll revisions](payroll-revisions/index.md) | [7 pages](../../subprojects/payroll-revisions/whitepaper.pdf) | [TeX](../../subprojects/payroll-revisions/whitepaper.tex) |
| Do public edits anticipate timetable slippage? | [B · Milestone delays](milestone-delays/index.md) | [6 pages](../../subprojects/milestone-delays/whitepaper.pdf) | [TeX](../../subprojects/milestone-delays/whitepaper.tex) |
| Do shipping delays predict importer returns? | [C · Panama Canal](panama-canal/index.md) | [6 pages](../../subprojects/panama-canal/whitepaper.pdf) | [TeX](../../subprojects/panama-canal/whitepaper.tex) |
| Does forecaster prose improve bracket probabilities? | [D · Weather markets](weather-markets/index.md) | [5 pages](../../subprojects/weather-markets/whitepaper.pdf) | [TeX](../../subprojects/weather-markets/whitepaper.tex) |
| Does funding dispersion predict relative returns? | [E · Funding dispersion](funding-dispersion/index.md) | [6 pages](../../subprojects/funding-dispersion/whitepaper.pdf) | [TeX](../../subprojects/funding-dispersion/whitepaper.tex) |
| Can a small specialist beat a general reasoner at proposing formulas? | [F · Learned discovery](learned-discovery/index.md) | [5 pages](../../subprojects/learned-discovery/whitepaper.pdf) | [TeX](../../subprojects/learned-discovery/whitepaper.tex) |

[Survey identities and verification limits](literature-receipts.md).
These papers report proposals. Synthetic examples test mechanics only.

## Building and reviewing papers

Keep each `whitepaper.tex` and `whitepaper.pdf` in `subprojects/<slug>/`.
Keep the project page, proposal and feasibility notes in `wiki/research/<slug>/`.
Build one from the repository root
with `nix build .#whitepaper-agent-selection` or `nix build .#whitepaper-confirmation-wall`.
`nix build .#whitepapers` puts named PDFs under `result/`.

Use the [Gemini Deep Research prompts](literature-prompts.md) for
the literature pass. Claude Code integrates one reviewed survey at a time.
Keep proposals as `proposal.md`; label a paper without lab results
**Literature review and proposed study** on the title page and in the
abstract. Keep reported results, our evidence and proposed tests distinct.

Use [Confirmation Wall](../../subprojects/confirmation-wall/whitepaper.tex) as the typesetting
reference. Copy everything before `\title{` verbatim (checked at build time).
Use `\maketitle`, an abstract, numbered sections with labels, captioned
`booktabs` tables, equation references and `\cite` with `thebibliography`.
Credit only documented contributors. Keep the provenance, checks and
replay commands on the project page. Register the directory name in
`paperProjects` in [flake.nix](../../flake.nix), add the standalone source to Git,
build its target, inspect the rendered pages, copy the PDF alongside the
source and link both here. Shared infrastructure lives in the
[data fabric](../architecture.md).

## Proposals from the Gemini web session

| Pod | Forecast | What to check before spending |
|---|---|---|
| [A · Payroll revisions](payroll-revisions/proposal.md) | Release-day two-year Treasury futures drift | Can we reconstruct vintages, expectations and quotes by the deadline? |
| [B · Milestone delays](milestone-delays/proposal.md) | Public guidance slippage within 90 days | Does the registry lead filings, and can silence be distinguished from missing coverage? |
| [C · Panama Canal](panama-canal/proposal.md) | 20-day importer return spread | Can manifests establish which firms actually use the canal? |
| [D · Weather markets](weather-markets/proposal.md) | Daily high-temperature bracket probabilities | Can forecasts be locked on time, and does local prose add to numerical guidance? |
| [E · Funding dispersion](funding-dispersion/proposal.md) | 15-minute relative perpetual returns | Are the three venues' predicted rates comparable and fresh? |

These are edited research briefs from the five **user-supplied Gemini
web results** of December 12, 2026. Each separates the web design from
the lab review. The prompts supplied the questions; the web replies
selected specific instruments, mechanisms, gates and budgets. Source
links are leads, not independent verification. Prices, rights, power and
coverage estimates are provisional. Nothing here authorizes spending or
opens the protected interval. No project has registered or scored a claim.

For every brief, require a dated source and license, content hash, publication
and actual receipt before use. A correction supersedes a version only when
known. Keep forecasts distinct from observations. Historical agent replays
are exploratory; freeze judged designs before fresh evidence. A failed
feasibility check, inadequate precision and evidence against the hypothesis
are different outcomes. Execution requires its own test.

### Background

`git show ff4aa41:docs/future-work.md` recovers five research themes:
macro revisions, biotech disclosures, supply chains, prediction markets
and microstructure. See the [web prompts](proposal-prompts.md).
The [architecture roadmap](library/fabric-blueprint.md)
uses “A” for a different, numeric ingestion test. The original Gemini web
conversation is the reference for additional ideas and attribution.
