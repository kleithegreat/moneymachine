# Historical IBIT desktop handoff (H-1 source-only run)

`ibit_handoff` runs every source-side stage of the historical IBIT experiment (H-1) over hourly Hyperliquid archive files and stops before any target. It reads no quote, return or outcome. Its verdict, `ready_for_target_join` or `hold`, says only whether the source side is adequate to be judged later. It is not evidence about returns. The code is in [`pods/ocaml/ibit_handoff/`](../../pods/ocaml/ibit_handoff/ibit_handoff.mli). The governing text is the [parent specification](../../audit/context/2026-12-15-astra-p2-hl-ibit-bip.md) with the H-1 overrides from the desktop's local registration.

One run does these steps in order:

1. **Witness:** reconciles both legs of every fill of the chosen coin, and decodes direction from `dir` without using `side` (`Ibit_witness`).
2. **Replay:** streams fills and books through the registered detector, its strict-check trace and the shadow trace (`Ibit_replay`).
3. **Inventory and admissions:** builds the complete-day inventory against the registered 137/50/87/29 counts, then causal block admissions (`Ibit_admit`).
4. **Grids and matching:** the B0 and B1 one-second grids and policies; the shadow cohort, which `Ibit_match` selects and checks against the replay's own shadow trace; then B0, B1 and R matching (`Ibit_match`).
5. **Gates:** the slow-era quality and source-support gates (`Ibit_support`).
6. **Freeze:** writes an [`Ibit_manifest`](../../pods/ocaml/ibit_manifest/ibit_manifest.mli) of every source-side output, to be frozen before the target join.

Any machinery fault, rights or coverage gap, or support shortfall is a HOLD. This stage never asks an economic question.

## Commands

Run these from a clean checkout at the commit under review:

```bash
nix build .#checks.x86_64-linux.pod-experiments     # synthetic checks, including ibit_handoff
nix build .#mmpods                                  # result/bin/ibit_handoff
git status --porcelain                              # must print nothing
./result/bin/ibit_handoff \
  --root "$ROOT" --sessions "$SESSIONS" --out "$OUT" \
  --rev "$(git rev-parse HEAD)" --target .#mmpods --license "$TAG"
```

Use a dedicated, empty `--out` directory outside the repository. The tool clears previous reports and manifests there before scanning. The optional flags are:

| Flag | Meaning |
|---|---|
| `--coin` | Coin to keep, default `BTC`. |
| `--lag-ms` | Injected source lag ℓ in K = max(event, receipt) + ℓ, default 0. Use other values only for the parent's lag diagnostic. |
| `--documented` | Retransmitted blocks for the witness. |
| `--reuse` | Documented tid reuse for the detector's identity table. |
| `--dirty` | Declares uncommitted changes. The run is then refused, because a dirty tree has no code identity. |

| Exit | Meaning |
|---|---|
| 0 | `ready_for_target_join`; `report.json` and `manifest.txt` written |
| 3 | HOLD; both written, one `hold KIND: DETAIL` line per reason on stdout |
| 2 | Bad arguments, option files, layout or options; nothing written |
| 1 | The run could not finish (a boundary or file error, or an input that changed between reads); nothing written |

## Inputs

The tool does not decompress. Decompress each archive hour object into this layout first, keeping its bytes unchanged:

```text
$ROOT/fills/YYYYMMDD/HH.jsonl    node_fills_by_block, one block per line
$ROOT/books/YYYYMMDD/HH.jsonl    l2Book archive lines for the coin
```

- **Names:** day directories may be named `YYYYMMDD` or `YYYY-MM-DD`, and hour files `H.jsonl` or `HH.jsonl`. Use a stable, read-only staging tree. The scan refuses duplicate hours, symlinks in the archive layout and nonregular hour files.
- **Days outside the interval:** a day directory outside [2026-04-03, 2026-11-01) UTC is skipped by name. It is never listed or opened, and the report lists it under `skipped`. Other entries that are not day directories or hour files are skipped and listed the same way.
- **Complete days:** a UTC date counts as complete for fills, or for books, only when all 24 of its hour files are present.
- **Hour boundary:** every record in an hour file must be known no earlier than that hour's start. A record known earlier stops the run, with exit 1.

**Fills** use one JSON object per line: `local_time` and `block_time` (ISO-8601 UTC), `block_number`, and `events`, a list of `[user, fill]` pairs. Each fill has `coin`, `px`, `sz`, `side` (`B` or `A`), `time` (integer UTC milliseconds), `dir`, `crossed`, `oid`, `tid` and `hash`.

- **Exact text:** the witness keeps every field as recorded, so `"100.0"` and `100` are different prices.
- **Receipts:** a receipt is `local_time` with sub-millisecond fractions rounded up. A line without `local_time` gives legs that were never known; no receipt is imputed.
- **Event times:** must be whole milliseconds. A fractional `time` refuses the line.
- **Protected window:** any fill time, of any coin, or a `local_time` or `block_time` at or after 2026-11-01 drops the whole line from both the replay and the witness.
- **Witness strictness:** the witness refuses a line whose fill of the chosen coin lacks any of these fields. That is a HOLD (`witness_rejected_lines`), even when the detector could parse the line.

**Books** use one JSON object per line, `{"time": ISO receipt, "ver_num": n, "raw": {"channel": "l2Book", "data": {"coin", "time", "levels": [bids, asks]}}}`. Each level is `{"px", "sz", "n"}`. The detector needs five valid levels per side.

The three option files ignore blank lines and lines starting with `#`:

| File | One line per entry |
|---|---|
| `--sessions` | `YYYY-MM-DD`. Full NYSE sessions with shortened sessions removed. The tool has no half-day calendar. |
| `--documented` | `block_number<TAB>block_time`, text as recorded |
| `--reuse` | `coin<TAB>event_ms<TAB>tid` |

## Outputs

**`report.json`** has schema `mm-ibit-handoff/1`. Its top-level keys are:

| Key | Contents |
|---|---|
| `complete` | Always `true` |
| `stage` | `ready_for_target_join` or `hold` |
| `holds` | A list of `{kind, detail}` objects |
| `options` | The coin, lag, option-file sizes, license, `rev` and `target` |
| `files` | Fill and book file counts and total bytes |
| `inventory` | Complete fill and book days; sessions, fast, slow and weeks; `registered`; dropped candidates with their reasons |
| `witness_rejected_lines` | Refused lines by reason |
| `witness` | Legs, matches, buys, sells, dates, eras, explained retransmissions, other actions, tid reuse, order pairs across blocks, discrepancies by kind, verdict |
| `replay` | Days, signals, records never known, records crossing midnight, peak buffer, ingest tally, validity issues, pending-trigger fates for both traces |
| `admissions` | Confirmations, buys in the mask, admitted, removed by the cap, zero-event sessions, overlaps, refusals by kind |
| `slow_quality` | Accepted slow triggers, timely fresh checks, slow admissions, admissions meeting J |
| `shadow` | Retained S and R checks, drops by reason, and `disagreement` between the two shadow implementations |
| `matching` | Sessions, S events, and matched, earlier, later and unmatched counts for B0, B1 and R |
| `policies` | B0 and B1 grid points, admitted, removed by the cap |
| `support` | Verdict, hold names, per-endpoint n, dates, weeks and slow dates |
| `manifest` | The digest and each section's digest |
| `skipped` | Paths skipped by name, with reasons |

The HOLD kinds are:

| Kind | Raised when |
|---|---|
| `witness_rejected_lines` | The witness refused one or more fill lines |
| `witness_outside_archive` | A leg is dated outside the archival interval |
| `witness_hold` | Unexplained discrepancies, or a witness criterion falls short |
| `replay_invalid` | Conflicts, embargoed or malformed lines, or the trace disagrees with the detector |
| `inventory_mismatch` | The inventory is not the registered 137/50/87/29. Diagnostics then continue on the sessions found. |
| `admission_error` | Admission refused its input |
| `shadow_disagreement` | The two shadow implementations retained different checks |
| `session_error` | A session's tape, grid or matching failed |
| `policy_error` | A B0 or B1 policy failed |
| `support_hold` | Any source-support or slow-era gate failed |
| `manifest_error` | The manifest could not be built |

**`manifest.txt`** is the canonical `Ibit_manifest` rendering. It has nine sections:

- **code and inputs:** one row per hour file, with its path, SHA-256 of the bytes read, size, license and hour span.
- **config:** detector, witness and matching conventions, documented retransmissions, reuse.
- **calendar:** candidates, complete days, sessions with era and week.
- **events:** every signal with its trace, and every admission.
- **policies:** per-session grid tallies and policy admissions.
- **matches:** the shadow cohort, and each S event's B0, B1 and R pairing with its funnel.
- **exclusions:** dropped candidates, rejected lines, witness discrepancies, replay issues, refusals, shadow drops.
- **design:** per-event support flags, the slow-era measurement, endpoint support.

Freeze this manifest before any target join. The join must call `Ibit_manifest.verify` against it, which names any section that changed.

## Resources and restart

- **Two reads:** the run reads each hour file once, and reads the fill files of registered sessions a second time to build each session's taker tape. A second read that differs from the first stops the run.
- **Replay memory:** the replay holds one hour of lines, plus records known after their hour.
- **Witness memory:** the witness holds every leg of the chosen coin in memory, so peak memory grows linearly with the archive's fill count. It has not been measured. Run one week first under `/usr/bin/time -v` and read the peak resident size before a full run. The [witness memory plan](ibit-witness-memory.md) gives the command, the decision rule and a streaming design.
- **Session memory:** each session's tape and grid points are held while that session is matched. Grid points for the B0 and B1 policies are kept for the whole run.
- **No resume:** the tool keeps no state between runs and has no checkpoint. Every invocation first deletes `report.json` and `manifest.txt` (and their `.tmp` files) in `--out`. Outputs are renamed into place only after the run finishes, manifest first. An interrupted run therefore leaves no report. Rerun the same command; identical inputs and flags give byte-identical outputs.

## Known limitations

- **Hashes:** the manifest hashes the decompressed bytes the tool read, not the archive objects. Keep the archive objects' own hashes in the source record.
- **Complete days:** "complete" means all 24 hour files are present. Gaps inside a file are not detected. Compare `inventory.fill_days` and `inventory.book_days` with the desktop's 212 and 200.
- **Tape scope:** a session's taker tape reads only that UTC date's fill files. A record from an earlier file date that becomes known inside the session is left out of the tape, though the detector sees it. `replay.cross_midnight` counts such records.
- **Coin filter:** the witness keeps only legs of `--coin`. Other coins' times are still checked against the protected window. Whether H-1 wants all coins witnessed is open.
- **Witness strictness:** the witness adapter refuses lines that the detector's parser accepts (for example, a missing `hash`). Each refusal is a HOLD.
- **Open conventions:** the matching defaults (`All_s_holdings`, check-anchored shadow cooldown, all-sign policy cooldown) and the questions raised on the detector, coverage and grid-domain pull requests are recorded in the manifest's config section, not settled here.
- **Not covered:** the tool builds no quote labels, costs, inference or economic verdict. Those come after the target join, against the frozen manifest.
