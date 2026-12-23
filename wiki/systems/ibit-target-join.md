# Historical IBIT freeze, target join and verdict (H-1)

This page covers what happens after [`ibit_handoff`](ibit-handoff.md) finishes: explaining the frozen source side, deciding whether quotes may be requested at all, joining them, and reaching a verdict. It has run on synthetic data only. The governing texts are the [H-1 registration](../../audit/context/2026-12-15-hl-ibit-archive-h1.md) and its [parent specification](../../audit/context/2026-12-15-astra-p2-hl-ibit-bip.md).

| Step | Tool | Reads | Stops when |
|---|---|---|---|
| 1. Freeze | `ibit_handoff` | archive hours | any source gate fails |
| 2. Explain | `ibit_freeze_report` | `manifest.txt`, `report.json` | the two contradict each other |
| 3. Plan | `ibit_sip plan` | the manifest and its recorded digest | the freeze is not cleared |
| 4. Fetch | nothing in this repository | | needs human review first |
| 5. Normalize | `ibit_sip normalize` | saved responses | [anything undocumented](ibit-sip.md#holds) |
| 6. Judge | `ibit_judge` | the manifest, then quote events | see [tiers](#verdict) |

## Commands

```bash
nix build .#mmpods
./result/bin/ibit_freeze_report --manifest "$OUT/manifest.txt" --report "$OUT/report.json" --out "$FREEZE"
DIGEST=$(jq -r .identity.manifest_digest "$FREEZE/freeze.json")   # record it, with a date, before step 3
./result/bin/ibit_sip plan --config "$CONFIG" --manifest "$OUT/manifest.txt" \
  --frozen-digest "$DIGEST" --rights-resolved --out "$PLAN"
./result/bin/ibit_sip normalize --config "$CONFIG" --sessions "$PLAN/sessions.txt" \
  --log "$LOG" --pages "$PAGES" --out "$AUDIT" --rev "$(git rev-parse HEAD)" --target .#mmpods \
  --license "$TAG" --source-manifest "$DIGEST" --supplement "$SUPPLEMENT"
# after the blind audit is signed, the same command with --events "$EVENTS", then:
./result/bin/ibit_judge --manifest "$OUT/manifest.txt" --frozen-digest "$DIGEST" \
  --quotes "$EVENTS" --rights-resolved --no-additions --out "$RESULT/judge.json"
```

`--rights-resolved` states that a person has recorded the approvals H-1 requires. The tools cannot check it. Pass `--addition LABEL=BP` instead of `--no-additions` when a verified extra cost applies. The frozen manifest does not hold this choice, although H-1 asks for costs to be frozen before targets: record it with the digest. `judge.json` lists the costs used.

| `ibit_judge` exit | Meaning |
|---|---|
| 0 | ARCHIVE PASS, for independent review only |
| 3, 4, 5 | HOLD, ARCHIVE KILL, INCONCLUSIVE HOLD |
| 2, 1 | Bad arguments; the run could not finish |

## What the freeze holds

`ibit_handoff` appends these rows to the manifest's design section, through [`Ibit_design`](../../pods/ocaml/ibit_design/ibit_design.mli). The join reads nothing else about the source side.

| Row | Contents |
|---|---|
| `x`, `x_missing` | The ten controls of parent §7.4 for each S event and its replenished control |
| `pair`, `design_rank`, `design_scales`, `design_singular_values` | Each pair's leverage and intercept weight; rank, condition, extrapolation |
| `pool` | The clock-placebo seconds of each S event (§11.2) |
| `sell_admitted` | Sell shocks under the same admission rule (§11.3) |
| `j` | The slow-era quality flag of each S event (§3.3) |
| `source_stage`, `source_hold`, `design_config` | Whether the run was ready, why not, and the conventions used |

Reading a manifest back re-derives admissions, sell admissions, support, the session list and the design's factorization from the frozen control vectors, and refuses a row that disagrees. It cannot re-derive what needs the archive: the control values themselves, pool volatility bins, baseline admissions, fast-era `j` flags, slow-era trigger counts and `source_hold` rows. For those the only protection is the digest recorded before any target request: a file edited consistently, with its own new digest given as the frozen one, would be joined.

**Session identities.** The registered sessions are now an exact list of 137 dates, built from H-1's own rule: weekdays from April 3 to October 31, less five closures, less the nine weekdays with a missing book hour. Before this, any 137 dates with the same 50/87/29 split passed.

## The freeze report

`freeze.json` (`mm-ibit-freeze/1`) and `freeze.md` give every source gate with its value, rule and margin; confirmations refused by reason; matching by era, by earlier and later control and by reason unmatched; the cells where S, B0 and B1 act together or alone; independent dates and weeks; planning effective sample sizes; the design's leverage; and pool sizes. A gate table that disagrees with `Ibit_support` is an error, not a report.

Two things it shows have no registered gate:

- **Leverage:** one pair can dominate the adjusted regression. On the synthetic market the largest leverage was 0.80 against a mean of 0.08, and the design still passed.
- **Unmatched events:** the share lost to each caliper or missing input. It says which rule limits support.

## Before any quote

`ibit_sip plan` and `ibit_judge` share one gate. It needs a ready source stage, the exact sessions, attested rights, the recorded digest, a receipt-causal clock, adequate support, full design rank, and clock pools for at least 95% of S events. If any of these fails, no request is planned and no quote file is opened. The plan covers every registered session, so the request does not reveal which have events.

## Verdict

[`Ibit_judge`](../../pods/ocaml/ibit_judge/ibit_judge.mli) holds one session's quotes at a time, reduces them to the frozen marks, and gives the evidence to the [verdict tiers](ibit-rehearsal.md). `judge.json` (`mm-ibit-judge/1`) leaves every economic field empty unless the economics tier was reached. Controls decided before and after S are also reported apart, as H-1 asks.

Where the text leaves room, the code takes one reading and names it:

| Question | Reading used | Alternative |
|---|---|---|
| Label clock | Documented availability required | The SIP timestamp alone ([decision needed](ibit-sip.md#decision-needed-the-label-clock)) |
| Placebo pool spacing | One second in every 60 (`--pool-step-ms` of `ibit_handoff`) | Every second: about 5 hours on one core instead of 5 minutes |
| "Same direction" in a pool | The trade's direction, always long | Also require rising momentum |
| Coverage of S minus a control | Both legs complete | The control's leg alone |
| Coverage cells | Every arm × comparison × latency × era cell | Each key on its own |
| Policy comparison | All 274 session blocks, zero when a strategy stands aside | |
| Wrong-sign support | Blocks holding both a buy and a sell shock | Days holding both |

## Limits

- One unresolved exit among all required marks blocks a PASS (parent §5.8). A single locked or stale quote at an exit is enough.
- The judge applies the 2 s age limit to times rounded up to a millisecond, so a quote can be under 1 ms older than it looks. `Ibit_sip.label` uses exact nanoseconds.
- The nearest-control matching is retrospective. An independent check found that on a market with no drift it makes S look 2 to 6 bp better than B0 and B1, so their lower bounds clear zero in 5% to 22% of null studies instead of 2.5%. The policy comparison does not have this bias. How much weight the matched differences should carry needs a decision.
- No gate looks for weeks that resemble the week before. In the same check, a week-to-week correlation of 0.6 raised false positives from 2.5% to about 8% or 12%.
- The 95% coverage rule assumes that missing outcomes are random. If the missing 5% are the worst ones, the lower bound clears zero in about 21% of null studies.
