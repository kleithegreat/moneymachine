# Historical IBIT desktop handoff (H-1 source-only run)

**[Stopped at the unsealed source report](../../audit/context/2026-12-26-h1-source-hold.md).** The December 26 authorization covered the completed run only. No replay, sealing, target access or quote requests.

`ibit_handoff` runs every source-side stage of the historical IBIT experiment (H-1) over hourly Hyperliquid archive files, compressed or not, and stops before any target. It reads no quote, return or outcome. Its verdict, `ready_for_target_join` or `hold`, says only whether the source side is adequate to be judged later. It is not evidence about returns. The code is in [`subprojects/bitcoin-ibit/ibit_handoff/`](../../subprojects/bitcoin-ibit/ibit_handoff/ibit_handoff.mli). The governing text is the [parent specification](../../audit/context/2026-12-15-astra-p2-hl-ibit-bip.md) with the H-1 overrides from the desktop's local registration.

One run does these steps in order:

1. **Witness:** reconciles both legs of every fill of the chosen coin, and decodes direction from `dir` without using `side` ([`Ibit_witness`](ibit-witness-memory.md), in bounded memory).
2. **Replay:** streams fills and books through the registered detector, its strict-check trace and the shadow trace (`Ibit_replay`).
3. **Inventory and admissions:** builds the complete-day inventory against the registered 137/50/87/29 counts, then causal block admissions (`Ibit_admit`).
4. **Grids and matching:** the B0 and B1 one-second grids and policies; the shadow cohort, which `Ibit_match` selects and checks against the replay's own shadow trace; then B0, B1 and R matching (`Ibit_match`).
5. **Gates:** the slow-era quality and source-support gates (`Ibit_support`).
6. **Join design:** the control vectors, clock-placebo pools, sell-shock admissions and design rank the target join needs, computed before any target exists (`Ibit_design`).
7. **Freeze:** writes an [`Ibit_manifest`](../../subprojects/bitcoin-ibit/ibit_manifest/ibit_manifest.mli) of every source-side output, to be frozen before the target join.

Any machinery fault, rights or coverage gap, or support shortfall is a HOLD. This stage never asks an economic question.

## Desktop acceptance for the December 26 run

Kevin [approved the source-only run](../../audit/decisions.md) before counts, recorded at `dd39fef4`. The executable is pinned to `34d18e69a58af2c5dceebb9dc5d5a5d38b63c2a4`, `.#mmpods`, license tag `hl-archive-h1-source-only`, default clocks and `--leading-legs exclude`. The [historical design](../../audit/context/2026-12-15-hl-ibit-archive-h1.md) starts April 3. The 146 candidate sessions are the calendar input, not the 137 complete-day sessions required for the study. **Stop at the unsealed explanation.** A ready report does not authorize a target request.

After completion, retain the following outside the writable run directory on the desktop:

1. Run date, revision, launcher and binary hashes, calendar, stage exit codes and logs. Check the calendar SHA-256 against `e43f797af838fb135d58d1e791c974a3f9e137e5a7dab4ad84236c27a54cfefa`.
2. The original archive `SHA256SUMS` (SHA-256 `71407d89661acd4decad728fd778dc03a62cf7670c3de289e107bfc8c3298973`). Compare all fourteen `source.json` volume names and hashes with that list: seven fills and seven raw parts, each numbered 000–006 in order. A nonempty hash field is not a match check.
3. `out/{report.json,source.json,manifest.txt}` and the unsealed `freeze/{freeze.json,freeze.md}`. Compare whole-file hashes across hosts. Independently recompute both JSON `output_sha256` values from the original bytes without that field, and the manifest's section and overall digests. A whole-file checksum and an embedded digest serve different purposes. The unsealed reporter alone does not enforce these checks.

The local read-only verifier lives under `~/.local/state/moneymachine/h1/20261226-34d18e69/independent/` on the desktop. From the run directory, after verifying the copy:

```bash
(cd independent && sha256sum --strict -c CHECKSUMS && sha256sum --strict -c VOLUME-CHECKSUMS) &&
  independent/volume_check SHA256SUMS out/source.json &&
  independent/verify --report out/report.json --source out/source.json \
    --manifest out/manifest.txt --sessions sessions.txt --freeze freeze/freeze.json
```

Read exit codes **per program**. Do not infer support from the enclosing service's exit status.

| Result | Interpretation |
|---|---|
| Missing or inconsistent files, incomplete execution, or verifier exit 2 or 4 | Input, execution or integrity problem. Preserve the evidence; no scientific conclusion. |
| Verified artifacts, handoff or unsealed reporter exit 3 | Read the blocking reasons. Distinguish witness or replay failure from an inventory, support, rank or clock-pool shortfall. An unassessed gate is not a failed count. The local verifier also uses 3 for HOLD. |
| Integrity passes and all source gates pass | Enough source evidence to consider a separate review. No quote, return or economic result. |

Check the 50 fast and 87 slow sessions across 29 weeks, the 274-admission maximum and the actual matching denominators. Keep the registered HOLD when **more than 5%** lack clock pools, using counts before rounding. Neither a HOLD nor readiness changes the cutoff.

## Commands

Run these from a clean checkout at the commit under review:

```bash
nix build .#checks.x86_64-linux.pod-experiments     # synthetic checks, including ibit_handoff
nix build .#mmpods                                  # result/bin/ibit_handoff
git status --porcelain                              # must print nothing
```

**Compressed archive, read in place.** The [archive directory](../operations.md#local-space--reference-restore) holds seven `fills_by_block` parts, seven `raw` parts and `SHA256SUMS`. The repository doesn't record the parts' file names, so list them first and put each tar's parts in their split order:

```bash
A=/home/kevin/terabox_upload; ls "$A"
FILLS=$(ls "$A"/*fills_by_block* | paste -sd,)      # check: seven parts, in order
RAW=$(ls "$A"/*raw* | paste -sd,)                   # check: seven parts, in order
mkdir -p "$WORK" "$OUT"
nix run .#heavy -- 8G ./result/bin/ibit_handoff \
  --tar "$FILLS" --tar "$RAW" --sums "$A/SHA256SUMS" \
  --sessions "$SESSIONS" --out "$OUT" --work "$WORK" \
  --rev "$(git rev-parse HEAD)" --target .#mmpods --license "$TAG"
```

The parts of one tar cut by `split` are joined by commas. If each part is a complete tar of its own, give each its own `--tar` instead; the tool refuses the wrong choice at the first end marker. Drop `--sums` only if the parts were checked just before, because the frames alone may not reveal corruption.

**Decompressed tree**, as before:

```bash
./result/bin/ibit_handoff \
  --root "$ROOT" --sessions "$SESSIONS" --out "$OUT" \
  --rev "$(git rev-parse HEAD)" --target .#mmpods --license "$TAG"
```

Both forms give the same `report.json` and `manifest.txt` for the same lines.

Use a dedicated, empty `--out` directory outside the repository. Once every check of the command, the directories and the inputs has passed, the tool removes its own previous outputs there. The optional flags are:

| Flag | Meaning |
|---|---|
| `--coin` | Coin to keep, default `BTC`. |
| `--lag-ms` | Injected source lag ℓ in K = max(event, receipt) + ℓ, default 0. Use other values only for the parent's lag diagnostic. |
| `--documented` | Retransmitted blocks for the witness. |
| `--reuse` | Documented tid reuse for the detector's identity table. |
| `--sums` | `sha256sum` list that every part must match, by base name. Hashes all parts before anything is read. |
| `--work` | Directory on the same machine for [checkpoints](#checkpoints-and-recovery) and spill files. Without it a run can't be resumed. |
| `--resume`, `--restart` | Continue from the checkpoint in `--work`, or discard it and start again. |
| `--checkpoint-hours` | Archive hours between checkpoints while reading, default 24. |
| `--leading-legs` | `refuse` (default) or `exclude`: see [the archive's first file](#the-archives-first-file). |
| `--pool-step-ms` | Clock-placebo pool spacing, default 60,000. An open convention, recorded in the manifest. |
| `--witness` | `bounded` (default) or `memory`, the in-memory reference. |
| `--spill`, `--fan-in` | Legs held in memory (131,072) and spill files merged at once (64). They change memory and time, never results. |
| `--dirty` | Declares uncommitted changes. The run is then refused, because a dirty tree has no code identity. |

| Exit | Meaning |
|---|---|
| 0 | `ready_for_target_join`; all three outputs written |
| 3 | HOLD; all three written, one `hold KIND: DETAIL` line per reason on stdout |
| 2 | Bad arguments, option files, layout or options, an archive refused when opened, or a checkpoint that is missing, damaged, locked or another run's, or a directory that holds [something else](#files-it-will-not-touch); nothing written, changed or deleted |
| 1 | The run could not finish (a boundary error, a truncated or corrupt object, or an input that changed between reads); no output written, and progress in `--work` is kept |

## Inputs

### Compressed archive

Hour objects are read from inside the tars. Nothing is extracted and no second copy is made; a read holds the codec's window and one line.

| Detail | What the reader expects | Evidence in the repository |
|---|---|---|
| Fill objects | `fills_by_block/YYYYMMDD/H.jsonl.zst`, hour not padded, 5,088 objects | [Member listing of December 15](../../audit/context/2026-12-15-wave18-local.md) |
| Book objects | `raw/YYYYMMDD/H/BTC.lz4`, 4,905 objects | The same listing |
| Other members | One stray `__pycache__/pull.cpython-313.pyc`; other coins' books. Skipped and listed. | The same listing |
| Containers | Split tar files, seven parts each | [Archive entry](../operations.md#local-space--reference-restore) |
| Part hashes | `SHA256SUMS`, 19 files, SHA-256 `71407d89…` | [Integrity check](../../audit/context/2026-12-15-wave18-local.md#relocated-archive-integrity) |
| Fill lines | One block per line, from `node_fills_by_block` | [Feasibility inventory](../../audit/context/2026-12-15-hl-ibit-bip-feasibility.md) and `Hl_flow_shock.parse_fills_block` |
| Book lines | `l2Book` lines in an LZ4 frame | [`services/ingestion/archive.ml`](../../services/ingestion/archive.ml) and its Python original |

These details are **not settled** by anything in the repository. The reader handles or refuses each one, and a first look at the real parts will settle them:

1. **Part names and order**, and whether the parts are one tar cut by bytes or seven whole tars. Both work; the command line says which.
2. **Tar dialect.** ustar, GNU long names and pax headers are read. Sparse entries, links and devices are refused.
3. **Directory prefix.** Any one prefix is accepted (the originals sat under `data/hl-archive/`). Two different ones are refused.
4. **Several frames in one object.** All are decoded and counted in `source.json`. The older Python reader stopped after the first LZ4 frame, so a count above 1 would mean the two readers saw different books.
5. **Frame checksums.** If the objects carry none, a flipped bit can decode to different text. Only `--sums` catches that.
6. **Legacy LZ4 frames** are refused.

A tar is refused as a whole, before any object is read, for: an unsafe name (absolute, `..`, unprintable), any date from 2026-11-01 on, two objects for one hour, a bad header, or a missing end. A truncated or corrupt object stops the run with exit 1; it is never read as a short hour. One case can't be seen: an object that was already cut exactly between two frames before it was put in the tar. Compare `frames` in `source.json` with its neighbours.

### The archive's first file

Hour files are cut by the node's clock, which runs about a third of a second behind block time. So the file for 2026-04-03 hour 0 [opens with blocks stamped 2026-04-02](../../audit/reviews/2026-11-16-argon-cli-kernel-v2-v22.md). With the default `refuse`, BTC fills there dated before April 3 cause a HOLD (`witness_outside_archive`).

Kevin approved `--leading-legs exclude` for the December 26 replay. It leaves out fills dated 2026-04-02 in that one file and nothing else: from the witness, and from the replay before any identity table, flow window or session tape sees them, so a tid used again on April 3 is no conflict and an April 2 burst raises no signal. A block that mixes both dates loses only its April 2 fills. The file is still hashed whole, kept legs keep their recorded positions, and the choice and the leg count go into the manifest and the report. A malformed or protected line, or a malformed April 2 leg, still holds the run, and a fill received before midnight still stops it. Reopen the decision if the observed boundary differs.

### Decompressed tree

```text
$ROOT/fills/YYYYMMDD/HH.jsonl    node_fills_by_block, one block per line
$ROOT/books/YYYYMMDD/HH.jsonl    l2Book archive lines for the coin
```

- **Names:** day directories may be named `YYYYMMDD` or `YYYY-MM-DD`, and hour files `H.jsonl` or `HH.jsonl`. Use a stable, read-only staging tree. The scan refuses duplicate hours, symlinks in the archive layout and nonregular hour files.
- **Days outside the interval:** a day directory outside [2026-04-03, 2026-11-01) UTC is skipped by name. It is never listed or opened, and the report lists it under `skipped`. Other entries that are not day directories or hour files are skipped and listed the same way.
- **Complete days:** a UTC date counts as complete for fills, or for books, only when all 24 of its hour files are present.
- **Hour boundary:** every record in an hour file must be known no earlier than that hour's start. A record known earlier stops the run, with exit 1.

### Lines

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
| `witness` | Legs, matches, buys, sells, dates, eras, explained retransmissions and, of those, order pairs under another trade key; taker copies filed late; other actions, tid reuse, order pairs across blocks, discrepancies by kind, verdict |
| `replay` | Days, signals, records never known, records crossing midnight, documented copies filed late, peak buffer, ingest tally, validity issues, pending-trigger fates for both traces |
| `admissions` | Confirmations, buys in the mask, admitted, removed by the cap, zero-event sessions, overlaps, refusals by kind |
| `slow_quality` | Accepted slow triggers, timely fresh checks, slow admissions, admissions meeting J |
| `shadow` | Retained S and R checks, drops by reason, and `disagreement` between the two shadow implementations |
| `matching` | Sessions, S events, and matched, earlier, later and unmatched counts for B0, B1 and R |
| `policies` | B0 and B1 grid points, admitted, removed by the cap |
| `support` | Verdict, hold names, per-endpoint n, dates, weeks and slow dates |
| `manifest` | The digest and each section's digest |
| `skipped` | Paths skipped by name, with reasons |
| `output_sha256` | SHA-256 of the text without this field. `source.json` ends with one too. |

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
- **exclusions:** dropped candidates, rejected lines, the witness's counts, verdict and discrepancies, whether the replay was valid and its issues, refusals, shadow drops.
- **design:** per-event support flags, the slow-era measurement, endpoint support, and the frozen join design: control vectors, pools, sell admissions, rank and the source stage's HOLD reasons.

**`source.json`** (schema `mm-ibit-source/1`) says where the lines came from: each part's name, size and hash; each hour's logical hash, bytes and lines, and for a compressed object its member name, codec, frame count and compressed hash; the witness's match digest with up to five examples of each discrepancy; and the manifest's digest. It is a separate file so that the other two stay identical for every storage form. The manifest doesn't bind it; the [pre-target record](ibit-target-join.md#one-identity-before-any-quote) does.

Freeze this manifest before any target join. The join must call `Ibit_manifest.verify` against it, which names any section that changed.

## Retransmissions

H-1 counts a documented retransmission once, at its earliest known time, and holds on an unexplained one. The witness compares all copies in the archive. The replay's identity tables span two file dates, so on their own they would take a copy filed two or more dates later for new flow.

- **Documented** (`--documented` names its block): the replay remembers the block's trades for the whole run and counts them once, at the earliest known time, in signals and in session tapes. `replay.late_copies` counts the late ones.
- **Undocumented:** the witness holds. If the copy is also late, the replay is marked `replay_invalid` with `late_copies witness=N replay=M`.
- **Documented, but under another trade key:** the witness recognises a repeat by its two order IDs even when the tid or time differs. The replay knows trades only by coin, time and tid and would count both, so the run is `replay_invalid` with `documented_order_pair_repeats=N`. H-1 doesn't say how the replay should match such a pair, so this stays a HOLD.

## Resources

Measured on synthetic archives on a four-core cloud machine. The real archive has **not** been run.

| Synthetic archive | Form | Peak resident memory | Time |
|---|---|---:|---:|
| 212 days, 2.1 million BTC legs, 137 sessions | tree, in-memory witness, before this change | 3,287 MiB | 152 s |
| The same | tree, bounded, checkpoints, killed two thirds through the reading and resumed | 507 MiB | 205 s in all |
| 4 days at the archive's average density (1.06 GB of lines a day) | split tar, bounded, checkpoints | 1,539 MiB | 7 min |

The first two gave the same `report.json` and `manifest.txt`, and the resumed run the same three files as an uninterrupted one. At average density expect roughly 40 seconds to read a day and 30 seconds to match a session, so three to four hours for the full archive on such a machine. That is an extrapolation. So is the busiest day: it has [1.21 million BTC trades](../../audit/context/2026-12-15-hl-ibit-bip-feasibility.md), about 3.5 times the median, which suggests about 5 GiB and is why the command above caps the run at 8 GiB.

What sets memory now:

- **Dense hours:** the replay holds one decompressed hour of every coin (43 MB in the average hour) and the trade identities of two UTC dates. Matching holds the same for one session. This is the largest part. Measured alone, it is the same after day 6 as after day 2, but a busier day than average needs more.
- **Witness:** [bounded by `--spill`](ibit-witness-memory.md).
- **Sessions:** B0 and B1 grid points of all sessions are kept for the policies, so memory grows with sessions, which the registration fixes at 137.
- **Small lists:** one record per hour file and per signal.

Reads: every hour once, then for each session the fill files of its date and of the day before. Any read that differs from the first stops the run. Disk: about 20 GB of spool for the full archive, in `--work`, or in `--out` without it.

## Checkpoints and recovery

With `--work` the run saves its progress every `--checkpoint-hours` archive hours, once all hours are read, once the witness is merged, and after each session. A save replaces the previous one atomically and is on disk before any file it no longer needs is deleted. A run killed at any instant, power loss included, leaves the last save whole.

A checkpoint belongs to one run. It is bound to the executable's hash, `--rev`, `--target`, the input listing (names and sizes, and for an archive every member's place), the parts' verified hashes, the contents of the three option files, and every flag that affects results or spill files. `--resume` under any difference is refused with exit 2 and names each value that differs. Hours already read are hashed again before the run goes on, so an altered input is found too.

To recover an interrupted run:

1. **Check that it has stopped.** `--work` is locked while a run uses it, and a second run is refused without touching either directory.
2. **Repeat the same command with `--resume`.** Same checkout, same build, same inputs, same flags. It prints where it continues. The outputs are the same bytes as those of an uninterrupted run.
3. **If it is refused as another run's,** either restore the value it names or accept starting over with `--restart`, which deletes that checkpoint and its spill files and nothing else. Never edit or copy a checkpoint between runs.
4. **If it is refused as damaged,** use `--restart`. A run killed before its first save has nothing to resume: repeat the command without `--resume`.
5. **Exit 1 with "progress is kept"** means an input was unreadable, corrupt or changed. Restore the input, check it against `SHA256SUMS`, then `--resume`.
6. **If it is refused for files that are not this tool's,** move them out of `--work` yourself, then repeat the command. The tool never deletes them.

When a run finishes, each output is written and synced under a temporary name, renamed, and its directory synced: `source.json` first, then `manifest.txt`, then `report.json`. Only then are the checkpoint and spill files deleted, so a power loss leaves either the outputs or the means to rebuild them. If a run dies between the two, `--resume` either rebuilds the same bytes or says there is nothing to resume and leaves the outputs alone.

### Files it will not touch

- **Work directory:** it must be empty, or have been this tool's. Its `lock` file carries an ownership line with a random token, and every spill file carries that token in its name. Anything else there, and any link, refuses every mode, `--restart` included.
- **Output directory:** it may hold other files. While a run is active it keeps a locked `.ibit-handoff-TOKEN/` there for temporary outputs and, without `--work`, for spill files. A second run into the same directory is refused. The next accepted run removes what a killed one left, unless it holds a foreign file.
- **Output names:** a `report.json`, `manifest.txt` or `source.json` that is a link, an input or anything but this tool's own unchanged file refuses the run. Each JSON file ends with `output_sha256`, the SHA-256 of its text without that field, so any edit to it is noticed. `manifest.txt` must be exactly the rendering of the manifest it parses to. Edited, cut, combined or reformatted files are kept.
- **One run's files:** the three must name the same manifest digest. Any part of one run's set that an interruption can leave is accepted.
- **A lone manifest:** a valid `manifest.txt` doesn't show who left it there. It is this tool's own only beside a `source.json` or `report.json` that still has its hash and names its digest. Alone it is refused, edited or not. Publishing and cleanup never leave one without its `source.json`.
- **Freezes:** an `--out` or `--work` that holds `pretarget.json`, `freeze.json` or `freeze.md` is refused by any path, whatever that entry is. A freeze holds true copies of the three outputs, so only these names tell it from a run's own directory.
- **Overlap:** `--out` can't be `--work` or lie inside it, and neither may lie inside `--root`, under any name.

A refusal is exit 2 and changes nothing in `--out` or `--work`. The output directory is checked before the inputs are read, again once it is locked, and again just before publishing. If something appeared there during the run, it is kept, the run stops with exit 1, and `--resume` finishes it once that is moved away.

Without `--work`, an interrupted run leaves no output and starts again from the beginning.

## Known limitations

- **Hashes:** the manifest hashes the decompressed bytes. The compressed objects' hashes are in `source.json`, which is bound later, when `ibit_freeze_report` seals the run.
- **Complete days:** "complete" means all 24 hour files are present. Gaps inside a file are not detected. Compare `inventory.fill_days` and `inventory.book_days` with the desktop's 212 and 200.
- **Tape scope:** a session's taker tape reads that UTC date's fill files and the day before's. If the tape still differs from what the detector used, the session is a HOLD (`tape_differs_from_replay`).
- **Coin filter:** the witness keeps only legs of `--coin`. Other coins' times are still checked against the protected window. Whether H-1 wants all coins witnessed is open.
- **Witness strictness:** the witness adapter refuses lines that the detector's parser accepts (for example, a missing `hash`). Each refusal is a HOLD.
- **Open conventions:** the matching defaults (`All_s_holdings`, check-anchored shadow cooldown, all-sign policy cooldown) and the questions raised on the detector, coverage and grid-domain pull requests are recorded in the manifest's config section, not settled here.
- **Output check:** another program that writes into `--out` between the last check and the rename, a moment later, can still lose its file. The lock stops only other runs of this tool.
- **Older outputs:** JSON outputs made before `output_sha256` was added count as somebody else's. They are kept and the run is refused. Use a new directory or move them.
- **What the hash proves:** it finds accidents and edits. Anyone can compute it, so it is no protection against someone who also rewrites it.
- **A manifest left by an older version:** versions before December 24, 2026 published `manifest.txt` first, so a run of theirs killed at that moment can leave it alone. It is kept and the run is refused. Move it by hand.
- **Not covered:** the tool builds no quote labels, costs, inference or economic verdict. Those come after the target join, against the frozen manifest.
