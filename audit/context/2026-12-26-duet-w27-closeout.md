# Waves 26–27 · desktop acceptance and merge

2026-12-26 22:14 UTC (17:14 EST). Kevin approved merging the five
reviewed heads and planning [Wave 28](../../wiki/research/wave28.md).
GPT-6.3 Astra verified the GitHub heads and merged them in order from
`2b7fea41`. GitHub confirms all five merges.

| PR | Head | Merge |
|---|---|---|
| #54 | `b94b2294` | `8b34919d` |
| #55 | `22bf835b` | `d4016f51` |
| #56 | `69a87497` | `0818c79b` |
| #57 | `683d5d0a` | `fcd8f0dd` |
| #58 | `33ede946` | `a3fedbe8` |

Only `wiki/systems/index.md` conflicted (#56 and #57). Preserved every
reviewed row. Main `a3fedbe8d0fa036f76bac97d0d19af2f8e194a80` and
integration `8ca7aa0cff36cdf7f1523b847410482ff2870561` share tree
`89ee01ffba655585a946cd8576584957f141b5af`. The obsolete `f6e0a836`
was excluded. No audit diff in the five merges.

## Independent checks

The root x86_64-linux Nix flake passed on integration. Guard and
`git diff --check` passed there and on the assembled tree against main's
prior tip. Focused Nix-shell tests passed for plan terms, plan evaluation,
tenders, payoff and feasibility (361 feasibility checks). The
[handoff](../../wiki/systems/w27-handoff.md) maps earlier defects to repairs.
Kernel2 sub-flake, other platforms, local pytest and real filings were
outside this acceptance.

- Synthetic October launches stayed in the offer count. October 23 expiry
  fit the assumed five weekdays; October 29 settlement, November 4 expiry
  and October 30 launch triggered distinct exclusions. The direct protected
  row was refused. Zero retained events with exclusions yielded insufficient
  evidence. An unknown expiry stayed unpriced.
- The October 30 dividend's exit was excluded. Adding a missing event to
  the coverage declaration changed a synthetic impossibility finding to
  insufficient evidence.
- In `gentender 1035 230`, all 50 IDs kept their order and matched entry
  prices and expiries. Seven later expiries and 41 acceptance rates went
  to the separate review. None of those 50 stated a proration rule.
  A fresh prospective clause was recognized and a historical one ignored.

Local evidence: `~/.local/state/moneymachine/w27-accept/20261226-8ca7aa0c/`,
verified `CHECKSUMS` SHA-256
`03371a8137cedc80ff0c6f029375550120906f2baba423eacf8c1cfcf5d12276`.
Calendar gaps, later extensions and actual source coverage remain open.
No market or profitability conclusion follows.
