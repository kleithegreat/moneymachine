# Agent Selection

[Working paper](../../../subprojects/agent-selection/whitepaper.pdf) · [LaTeX](../../../subprojects/agent-selection/whitepaper.tex) · [Experiment commands](../experiments.md)

Given a fixed list of candidate formulas, does an AI agent select a better candidate—or abstain more wisely—than a deterministic statistical rule? All markets here are synthetic. The earlier [Confirmation Wall](../confirmation-wall/index.md) studied combined search and selection; these experiments isolate selection and candidate proposal.

| Study | Evidence | Decision |
|---|---|---|
| Separate ranking vs. entry (`S1`) | [Factorial experiment](../../../subprojects/agent-selection/factorial.ml) ([replay command](../experiments.md#agent-selection--formula-discovery)), `a641060` | Complexity penalties save money on noise by abstaining, but hurt ranking on majority signals. |
| Compare selectors (`S2`) | [Protocol, four locked vectors, and hashes](../../../audit/context/2026-12-12-selector.md) | Both main vectors matched the Bayesian posterior exactly; CLI requested Neon high without backend attestation. |
| Prior-shift value (`S3a`) | [Design and results](../../../audit/context/2026-12-12-shift.md), `05e3ea4` | Fitted mixture weights captured most of the gain; even the oracle mix fell below the `0.005` spending bar. Stop here. |
| Candidate expansion (`S4a`) | [Freeze](../../../audit/context/2026-12-12-proposer.md), [results](../../../audit/context/2026-12-12-proposer-results.md), `5cf8b88` | A cheap 4-slot screen recovered `97.8%` of the gain from adding missing pairs; all design gates passed. |
| Proposal development gate (`S4b`) | [Freeze](../../../audit/context/2026-12-12-s4b-readiness.md), [results](../../../audit/context/2026-12-12-wave8-results.md#s4b), `05b7a83` | Screening beat a fixed 4-formula baseline by `0.12513` per round and trailed an oracle by `0.09900`. All 4 gates passed; no judged model calls yet. |

Replay locally with `nix run .#factorial`, `nix run .#pilot`, `nix run .#shift`, and `nix run .#proposer` (see [experiments](../experiments.md)). Build the paper PDF with `nix build .#whitepaper-agent-selection`.

## Proposed S4b feasibility pilot

`nix run .#readiness` replays the 5,000-packet development calibration; `nix run .#readiness -- --test` checks packet generation ([`blind.ml`](../../../subprojects/agent-selection/blind.ml)), reply parsing ([`slots.ml`](../../../subprojects/agent-selection/slots.ml)), and the custody-separated CLI ([`s4b_cli.ml`](../../../subprojects/agent-selection/s4b_cli.ml) with `--prepare`, `--lock`, `--grade`, `--power`) using public dummy keys.

The pilot gives each model 40 common packets (8 per stratum), showing all 296 discovery sums, and allows four candidate slots with zero extra evaluator calls, comparing against screening and a deterministic diversity rule. Power sizing on missing-driver packets (paired standard deviation `0.13736` for `screen - fixed`): 24 missing-driver packets yield standard error (`SE`) `0.02804` and 80%-power minimum detectable effect (`MDE`) `0.07855`; 120 missing-driver packets (`200` total) yield `SE = 0.01254` and `MDE = 0.03513`.

**Before any judged model spend:**
1. Run a budgeted dry run of `agy 1.5.21` (`--output-format json --json-schema`) to verify exact JSON attestation fields (served model, token usage, cost) and session-persistence behavior.
2. Establish independent custody for the seed and timestamped digests, and freeze packet count, spending cap, and stopping rule.

### Offline proposal lock

`nix run .#readiness -- --test` runs [`proposal_lock.ml`](../../../subprojects/agent-selection/proposal_lock.ml) offline with an all-zero dummy seed and two mock models. The plan digest binds the protocol ID, ordered model names, seed commitment, and 40 prompt hashes. The registrar takes no seed, requires one attempt per model and packet (unique IDs, matching prompt hashes, nonnegative tokens/cost, zero extra evaluator calls), and locks all 320 slots including timeouts, errors, duplicates, and invalid replies into a second digest. The evaluator verifies both digests and regenerates prompts before drawing selection rows and replaying `Base`, `Fixed`, `Random`, `Screen`, and `Diverse`. This checks internal consistency only; it cannot independently attest provider charges or prevent a seed holder from drawing selection early.

### Exploratory diversity control

Sorted eligible additions are filtered so the first four chosen have absolute pairwise correlation $< 0.5$ with earlier **additions** (not against `Base`, which would exclude every majority rule) across the 256 sign states. On the development packets (`nix run .#readiness -- --diversity`), this changed `365/1,000` negative-pair sets ($+0.00724 \pm 0.00156$ per round), changed `720/1,000` majority sets ($-0.02245 \pm 0.00255$), and lost `0.00489` equally weighted across the three missing families ([full strata](../../../audit/context/2026-12-12-wave8-results.md#exploratory-diversity-control)). Overlap can supply useful substitutes, so keep both `Screen` and `Diverse` as comparators.
