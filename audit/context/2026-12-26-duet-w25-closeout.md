# Waves 23–25 · desktop acceptance and merge

2026-12-26 08:37 UTC (03:37 EST). Kevin approved the merge after desktop
acceptance. GPT-6.3 Astra checked GitHub heads against the fetched refs
and merged each PR with both parents intact, starting at `7fd426ad`.

| PR | Reviewed head | Merge on main |
|---|---|---|
| #51 | `19f187df` | `cb7c9f9a` |
| #52 | `2651a8aa` | `115b192f` |
| #49 | `a97754c4` | `55a03695` |
| #50 | `1d42ba9a` | `40e59a1d` |
| #53 | `2211eda4` | `d4a79eba` |

The tree of `d4a79ebac7182f206c3cc66e578ed04ed19b5f0e` equals both #53
and `80b3fbad08d737a106dfcc08daa7cfbde0414883`, the tested integration:
`64c5305edaa3f9b98877b4685e3687dca637e84a`. All five heads and the
three auxiliary work branches are ancestors of main. The integration
branch had only additional merge commits. All nine tips were backed up
in `.git/duet-w25-before-merge-20261226.bundle` (requires `7fd426ad`;
SHA-256 `1f671ababccd6e58531a1a018756a3cbbce0dccbcf9e31beb245b94328980dbd`).
Verified the bundle and all refs before atomic deletion with exact leases.
GitHub reported all five PRs merged and no remaining `duet/*` branches.

## Synthetic acceptance

On the final integration, `nix flake check --builders '' --cores 4
--max-jobs 2 --keep-going` passed on x86_64 Linux. Guard and Git diff
checks against `7fd426ad` passed on the integration and merged tree.
The [Duet handoff](../../wiki/systems/w25-handoff.md) records the
worker tests. Desktop checks on the final build:

- All 14 planted cases and four independent archive rehearsals matched:
  planted positive PASS, null KILL, unresolved rights and edited freeze
  HOLD with zero quote sessions read. The synthetic archive gave 235
  admissions on 136 dates, 220 with both baselines and 225 with a clock
  pool. Manifest `8536378e45181fc50c4b0b633fa9cb86e1a43bf1bf83cab304df7d6f45aa6a39`.
- Recomputed both CLI output hashes. Edited license, edited byte count,
  legacy JSON, lone manifest and foreign JSON were kept in plain, restart
  and resume modes. All seven files of a sealed freeze were also kept.
  When a foreign report or a sealed freeze appeared during a pipe read,
  normalization stopped without changing the arriving files.
- A valid synthetic seal allowed 137 planned requests. Six edits or
  missing hashes were refused before sealing, with no output. On two
  altered synthetic freezes whose outer identities and approvals reflected
  the edit, file-open traces showed plan, normalize, export and judge
  stopped before target input. No requests were sent.

A report without sealing said `ready` for a changed license. That
message describes source support only. Verify both output hashes before
relying on a source-only run; sealing and subsequent commands enforce
them. Hashes do not authenticate the writer. Use dedicated directories:
a concurrent writer can still collide with final removal or rename.
No real power cut or Kernel2 sub-flake run in this closeout.

No Bitcoin replay, IBIT observation, 2026 validation or return was
opened. [H-1](2026-12-15-hl-ibit-archive-h1.md) remains unjudged.
