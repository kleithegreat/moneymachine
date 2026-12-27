# Historical IBIT freeze, target join and verdict (H-1)

This page covers what happens after [`ibit_handoff`](ibit-handoff.md) finishes: explaining the frozen source side, deciding whether quotes may be requested at all, joining them, and reaching a verdict. It has run on synthetic data only. The governing texts are the [H-1 registration](../../audit/context/2026-12-15-hl-ibit-archive-h1.md) and its [parent specification](../../audit/context/2026-12-15-astra-p2-hl-ibit-bip.md).

**H-1 is stopped at step 1.** Its source run ended in a [verified HOLD](../../audit/context/2026-12-26-h1-source-hold.md) on 2026-12-26, so there is no sealed record and no quote may be requested. The steps and commands below describe the tools and are not next steps.

| Step | Tool | Reads | Stops when |
|---|---|---|---|
| 1. Freeze | `ibit_handoff` | archive hours | any source gate fails |
| 2. Seal | `ibit_freeze_report` | its three files, the request configuration, the cost choices | any gate fails, or the files disagree |
| 3. Approve | a person writes `approval.json` | the sealed record | |
| 4. Plan | `ibit_sip plan` | the sealed files and the approval | they [no longer match](#one-identity-before-any-quote) |
| 5. Fetch | nothing in this repository | | needs human review first |
| 6. Normalize | `ibit_sip normalize` | the same, then saved responses | the same, or [anything undocumented](ibit-sip.md#holds) |
| 7. Audit | a person writes `audit.json` | the two files of step 6, which hold no price | |
| 8. Export | `ibit_sip export` | the same and the audit, then saved responses | the same, or the responses don't give the audited files |
| 9. Judge | `ibit_judge` | the same and the audit, then exported quotes | the same; then [tiers](#verdict) |

## Commands

```bash
nix build .#mmpods
./result/bin/ibit_freeze_report --manifest "$OUT/manifest.txt" --report "$OUT/report.json" \
  --source "$OUT/source.json" --config "$CONFIG" --no-additions --out "$FREEZE"
sha256sum "$FREEZE/pretarget.json"      # the identity to approve; write approval.json
./result/bin/ibit_sip plan --freeze "$FREEZE" --approval "$APPROVAL" --out "$PLAN"
./result/bin/ibit_sip normalize --freeze "$FREEZE" --approval "$APPROVAL" \
  --log "$LOG" --pages "$PAGES" --out "$NORMALIZED" --rev "$(git rev-parse HEAD)" \
  --target .#mmpods --license "$TAG" --supplement "$SUPPLEMENT"
sha256sum "$NORMALIZED/report.json" "$NORMALIZED/provenance.txt"    # to audit; write audit.json
./result/bin/ibit_sip export --freeze "$FREEZE" --approval "$APPROVAL" \
  --log "$LOG" --pages "$PAGES" --out "$NORMALIZED" --rev "$(git rev-parse HEAD)" \
  --target .#mmpods --license "$TAG" --supplement "$SUPPLEMENT" \
  --audit "$AUDIT" --events "$EVENTS"
./result/bin/ibit_judge --freeze "$FREEZE" --approval "$APPROVAL" --normalized "$NORMALIZED" \
  --audit "$AUDIT" --quotes "$EVENTS" --out "$RESULT/judge.json"
```

Pass `--addition LABEL=BP` instead of `--no-additions` when a verified extra cost applies. The choice is sealed with the rest, and `ibit_judge` has no option for it. Without `--source`, `--config` and a cost choice, `ibit_freeze_report` only explains a run and seals nothing.

Give every step its own directory. A command that would write where it shouldn't exits 2 and changes nothing:

- **Freezes:** no later step writes into a directory that holds `pretarget.json`, `freeze.json` or `freeze.md`, by any path or link and whatever that entry is. `ibit_freeze_report` replaces its own explanation until the freeze is sealed.
- **Other files:** a command replaces only its own whole output. The judge's and `normalize`'s files, `freeze.json` and `freeze.md` end with the SHA-256 of everything before it, so an edited, cut or combined one counts as someone else's. The hash finds accidents. Anyone can compute it, so it is no protection against tampering. A file from a version before this rule counts as someone else's too: move it away. `plan` replaces only the same bytes, and `export` nothing. The handoff's `report.json` and `source.json` end with the same hash, which [sealing and every later step check](#one-identity-before-any-quote).
- **During a run:** reading the inputs can take hours, so the whole directory is checked again right before anything is removed or published. Each name must be free or hold the very bytes that were there at the start. If a freeze or any other file arrived meanwhile, even another run's genuine output, nothing is removed and the run stops with exit 1.

Another program that writes the same name between that last check and the removal or rename can still lose its file.

| `ibit_judge` exit | Meaning |
|---|---|
| 0 | ARCHIVE PASS, for independent review only |
| 3, 4, 5 | HOLD, ARCHIVE KILL, INCONCLUSIVE HOLD. A HOLD for a record that doesn't match lists its reasons under `refused` |
| 2, 1 | Bad arguments; the run could not finish |

## One identity before any quote

`pretarget.json` holds everything decided before a quote is asked for: the hashes of `manifest.txt`, `report.json`, `source.json` and the configuration; the witness counts and replay validity; each gate; the sessions and requests; the costs; and the label and placebo-pool conventions. Its SHA-256 is the identity. [`Ibit_pretarget`](../../subprojects/bitcoin-ibit/ibit_pretarget/ibit_pretarget.mli) builds the record again from the files at the start of every later command. A command that finds other bytes, or no approval of those bytes, exits 3 and reads no log, saved page or quote file.

The witness counts and the replay's validity are rows of the manifest too, so a report with an edited count is refused even when every gate would still pass.

The manifest holds only part of what `report.json` and `source.json` say, so both must also still end with the SHA-256 of their whole text (`output_sha256`). `ibit_freeze_report` checks this before it writes anything, and every later command before it uses the record. A missing or wrong hash exits 3. A freeze sealed earlier keeps its identity and approval if its two files are whole. One sealed over an edited file stops, and so does one whose files come from `ibit_handoff` before December 24, 2026, which wrote no hash: run `ibit_handoff` again, then seal and approve again. Like the other hashes it finds edits and accidents, not someone who computes it again. Without sealing, `ibit_freeze_report` explains an edited report as it stands.

**Two records are a person's.** The tools never write them, and cannot check who did. Each needs exactly these fields:

```json
{"schema": "mm-ibit-approval/1", "pretarget_sha256": "…", "decision": "approved",
 "rights_resolved": true, "rights_reference": "where the data rights are recorded",
 "approved_by": "…", "approved_at": "2027-03-01T00:00:00Z"}
{"schema": "mm-ibit-blind-audit/1", "pretarget_sha256": "…", "report_sha256": "…",
 "provenance_sha256": "…", "decision": "passed", "signed_by": "…", "signed_at": "2027-03-03T00:00:00Z"}
```

- **Approval:** covers one identity. A log whose first request was sent before `approved_at` is refused before its pages are read.
- **Audit:** covers the exact `report.json` and `provenance.txt`. `provenance.txt` records the hash of each session's quote file without its prices. `export` repeats the normalization and writes files only if it gives the audited provenance byte for byte, and `ibit_judge` refuses a quote file with any other hash.

This protects against edits, stale files and mixed-up runs. Someone who can rewrite every file and both records can still make a consistent set, so keep the identity and the two records somewhere the run can't write.

## What the freeze holds

`ibit_handoff` appends these rows to the manifest's design section, through [`Ibit_design`](../../subprojects/bitcoin-ibit/ibit_design/ibit_design.mli). The join reads nothing else about the source side.

| Row | Contents |
|---|---|
| `x`, `x_missing` | The ten controls of parent §7.4 for each S event and its replenished control |
| `pair`, `design_rank`, `design_scales`, `design_singular_values` | Each pair's leverage and intercept weight; rank, condition, extrapolation |
| `pool` | The clock-placebo seconds of each S event (§11.2) |
| `sell_admitted` | Sell shocks under the same admission rule (§11.3) |
| `j` | The slow-era quality flag of each S event (§3.3) |
| `source_stage`, `source_hold`, `design_config` | Whether the run was ready, why not, and the conventions used |

Reading a manifest back re-derives admissions, sell admissions, support, the session list and the design's factorization from the frozen control vectors, and refuses a row that disagrees. It cannot re-derive what needs the archive: the control values themselves, pool volatility bins, baseline admissions, fast-era `j` flags, slow-era trigger counts and `source_hold` rows. For those the only protection is the [approved identity](#one-identity-before-any-quote).

**Session identities.** The registered sessions are now an exact list of 137 dates, built from H-1's own rule: weekdays from April 3 to October 31, less five closures, less the nine weekdays with a missing book hour. Before this, any 137 dates with the same 50/87/29 split passed.

## The freeze report

`freeze.json` (`mm-ibit-freeze/1`) and `freeze.md` give every source gate with its value, rule and margin; confirmations refused by reason; matching by era, by earlier and later control and by reason unmatched; the cells where S, B0 and B1 act together or alone; independent dates and weeks; planning effective sample sizes; the design's leverage; and pool sizes. A gate table that disagrees with `Ibit_support` is an error, not a report.

Two things it shows have no registered gate:

- **Leverage:** one pair can dominate the adjusted regression. On the synthetic market the largest leverage was 0.80 against a mean of 0.08, and the design still passed.
- **Unmatched events:** the share lost to each caliper or missing input. It says which rule limits support.

## Before any quote

Sealing needs a ready source stage, the exact sessions, adequate support, full design rank, and clock pools for at least 95% of S events. `ibit_judge` checks these again and needs a receipt-causal clock. If any fails, no request is planned and no quote file is opened. The plan covers every registered session, so the request does not reveal which have events.

## Verdict

[`Ibit_judge`](../../subprojects/bitcoin-ibit/ibit_judge/ibit_judge.mli) holds one session's quotes at a time, reduces them to the frozen marks, and gives the evidence to the [verdict tiers](ibit-rehearsal.md). `judge.json` (`mm-ibit-judge/1`) leaves every economic field empty unless the economics tier was reached. Controls decided before and after S are also reported apart, as H-1 asks.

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
- The nearest-control matching is retrospective. An independent check found that on a market with no drift it makes S look 2 to 6 bp better than B0 and B1, so their lower bounds clear zero in 5% to 22% of null studies instead of 2.5%. The policy comparison does not have this bias. How much weight the matched differences should carry needs a decision.
- No gate looks for weeks that resemble the week before. In the same check, a week-to-week correlation of 0.6 raised false positives from 2.5% to about 8% or 12%.
- The 95% coverage rule assumes that missing outcomes are random. If the missing 5% are the worst ones, the lower bound clears zero in about 21% of null studies.
