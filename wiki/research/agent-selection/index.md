# Agent Selection

[Working paper](../../../subprojects/agent-selection/whitepaper.pdf) · [LaTeX](../../../subprojects/agent-selection/whitepaper.tex) · [Experiment commands](../experiments.md)

When the candidate list is fixed, does an agent improve the choice or the
decision to abstain? All markets here are synthetic. The original
[Confirmation Wall](../confirmation-wall/index.md) studied a different
question involving both search and selection.

| Experiment | Evidence | Decision |
|---|---|---|
| S1 · separate ranking and entry | [Factorial experiment](../agenda.md), `a641060` | Penalizing complexity reduces entry on noise but hurts ranking on majority signals. |
| S2 · compare selectors | [Protocol, four locked vectors and replay hashes](../../../audit/context/2026-12-12-selector.md) | Both main vectors matched the posterior exactly. The Gemini CLI requested Neon high; the text response did not attest the backend. |
| S3a · shift the prior | [Design and results](../../../audit/context/2026-12-12-shift.md), `05e3ea4` | Fitted mixture weights recovered most of the benefit. The known mix missed the spending threshold. Stop here. |
| S4a · add missing candidates | [Freeze](../../../audit/context/2026-12-12-proposer.md), [results](../../../audit/context/2026-12-12-proposer-results.md), `5cf8b88` | A cheap four-slot screen recovered 97.8% of the expansion gain on pairs. All gates passed for designing S4b. |
| S4b · development | [Freeze](../../../audit/context/2026-12-12-s4b-readiness.md), [results](../../../audit/context/2026-12-12-wave8-results.md#s4b), `05b7a83` | Screen beat Fixed by .12513 and trailed Oracle by .09900 on missing drivers. All four gates passed; no judged calls. |

Replay `nix run .#factorial`, the [locked pilot grade](../experiments.md)
at `a554b87`, and `nix run .#shift` at `05e3ea4`. The table values are
rounded; use the protocols above for grade hashes and the uncertainty units.
Build from the repository root with `nix build .#whitepaper-agent-selection`.
Claude Code (Opus 5.5 high) reformatted the paper to match Confirmation
Wall in Wave 7 and integrated the [literature review](../literature-receipts.md).
Replay the non-agent S4a comparison with `nix run .#proposer`. Hold
selection fixed and match search effort in the next, separately frozen test.

## S4b · proposed feasibility pilot

`nix run .#readiness` repeats the 5,000-packet development run.
`nix run .#readiness -- --test` checks the [packet generator](../../../pods/ocaml/blind.ml),
[reply parser](../../../pods/ocaml/slots.ml) and custody-separated CLI
([`s4b_cli.ml`](../../../pods/ocaml/s4b_cli.ml)) with public dummy keys.
Use `--prepare`, `--lock`, `--grade` and `--power` for separate seed custody,
optional `attestation` binding and balanced-stratum MDE sizing (`N=40..200`;
[Wave 9 power & Claude JSON attestation probe](../../../audit/context/2026-12-13-wave9-sources.md)).
Proposed: 40 common packets per model, eight per stratum. Show all 296
discovery sums, allow four slots and zero extra evaluator calls. Compare
with screening, including a deterministic diversity rule to distinguish
overlap avoidance from structural inference. Failed and duplicate slots
count. With only 24 missing-driver packets a paired SD of 0.13736 (`screen-fixed`)
gives SE 0.02804 and 80% MDE 0.07855; 120 missing-driver (200 total) packets
give SE 0.01254 and MDE 0.03513. Do not interpret a small gap as equivalence.

The libraries are not a trial runner. Before calls freeze a new seed
commitment, matched baselines, budget, power and stop rules. Keep selection
inaccessible until every proposal locks. The earlier `agy` JSON probe returned
token usage without attesting served model or cost; `agy 1.5.21 --help` exposes
`--output-format json` and `--json-schema` (no `--no-session-persistence`),
leaving JSON attestation fields unverified until a budgeted dry run. Resolve
accounting and identity before spending.

### Offline proposal lock

`nix run .#readiness -- --test` runs the
[handoff](../../../pods/ocaml/proposal_lock.ml) with an all-zero dummy seed,
two mock models and no network access. The first digest binds the protocol
identifier, ordered model names, seed commitment and 40 prompt hashes.
The registrar takes no seed. It requires one attempt per model and packet,
unique request IDs, matching prompt hashes, nonnegative token counts and
costs, and zero external evaluator calls. It locks all 320 slots in packet
and model order, including timeouts, errors, duplicates and invalid replies.
The second digest includes the reply hashes and accounting fields.

The evaluator checks both digests and regenerates the prompts before
drawing selection rows. It replays Base, Fixed, Random, Screen and Diverse
on the same packets. Mock replies reproducing Fixed must earn exactly its
net; failed packets get Base. Reordered receipts replay identically.
Missing, retried, altered or misattributed attempts fail the controls.

This tests consistency only. A judged run needs independent custody of
the seed and timestamped digests, provider evidence for the served model
and charges, and a frozen protocol covering code, spending and stopping.
The library cannot attest its inputs or prevent someone with the seed
from drawing selection early.

### Development control: avoid redundant additions

Exploratory, after observing the calibration. Sort eligible additions
by discovery score as in Screen. Take the first four whose absolute
pairwise correlation with earlier **additions** is below ½ over the
256 sign states. This avoids a formula and its negative or two highly
overlapping majorities. Do not compare to Base here: doing so would
exclude every majority. Use only the same discovery sums and public
grammar. Report changes to the four-slot set and paired net versus
Screen by stratum on the original development packets. No new gate.

`nix run .#readiness -- --diversity` changed 365/1,000 negative-pair
sets and gained .00724 ± .00156 per fresh round, but changed 720/1,000
majority sets and lost .02245 ± .00255. On the three missing families
equally weighted it lost .00489. Overlap can provide useful substitutes.
Keep both comparators. [All strata and replay hash](../../../audit/context/2026-12-12-wave8-results.md#exploratory-diversity-control).
