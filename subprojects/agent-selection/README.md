# Agent Selection

[Working paper](whitepaper.pdf) · [LaTeX](whitepaper.tex) · [Experiment commands](../../pods/README.md)

When the candidate list is fixed, does an agent improve the choice or the
decision to abstain? All markets here are synthetic. The original
[Confirmation Wall](../confirmation-wall/README.md) studied a different
question involving both search and selection.

| Experiment | Evidence | Decision |
|---|---|---|
| S1 · separate ranking and entry | [Factorial experiment](../../docs/future-work.md), `a641060` | Penalizing complexity reduces entry on noise but hurts ranking on majority signals. |
| S2 · compare selectors | [Protocol, four locked vectors and replay hashes](../../audit/context/2026-12-12-selector.md) | Both main vectors matched the posterior exactly. The Gemini CLI requested Neon high; the text response did not attest the backend. |
| S3a · shift the prior | [Design and results](../../audit/context/2026-12-12-shift.md), `05e3ea4` | Fitted mixture weights recovered most of the benefit. The known mix missed the spending threshold. Stop here. |

Replay `nix run .#factorial`, the [locked pilot grade](../../pods/README.md)
at `a554b87`, and `nix run .#shift` at `05e3ea4`. The table values are
rounded; use the protocols above for grade hashes and the uncertainty units.
Build from the repository root with `nix build .#whitepaper-agent-selection`.
Claude Code (Opus 5.5 high) reformatted the paper to match Confirmation
Wall in Wave 7. The [literature review](../../docs/literature-prompts.md#s-agent-selection)
is pending.
For the next comparison, vary the proposer and hold selection fixed.
