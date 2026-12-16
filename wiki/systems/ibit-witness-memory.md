# IBIT witness memory plan

This is an implementation plan for the local team. No code exists yet. The H-1 archive witness ([`Ibit_witness`](../../pods/ocaml/ibit_witness/ibit_witness.mli)) holds every leg of the chosen coin in memory during an [`ibit_handoff`](ibit-handoff.md) run, so peak memory grows with the archive's fill count. Nobody has measured it. Measure first, because the measurement decides whether any change is needed.

## Where memory grows

All of this happens in one process, after pass 1 of `Ibit_handoff.run` has read every hour file:

1. **Leg list:** pass 1 appends every parsed leg of `--coin` to one list (`legs` in `ibit_handoff.ml`), and only then calls `Ibit_witness.run`.
2. **Validated copies:** `run` builds a second list that wraps each leg with its event time, known time and day.
3. **Trade-key groups:** a hash table from (coin, event time, tid) to every copy of that trade's legs. Its keys are then sorted by each group's earliest source.
4. **Order pairs:** a list of reconciled trades and a hash table from (crossed oid, resting oid) to its trades, which drops repeats across blocks.
5. **Tid reuse:** a hash table from (coin, tid) to every event time seen.
6. **Report:** the full `matches` and `discrepancies` lists.

A rough count from field sizes, not a measurement, puts one leg at about 0.6 KB as an OCaml value (15 fields, most of them short strings). With the second list, the tables and the garbage collector's headroom, plan on roughly 2 KB of resident memory per leg. Each trade has two legs.

The handoff never uses the lists in full. `report.json` and `manifest.txt` take only counts from the witness: matches, buys, sells, dates, the two eras, explained retransmissions, other actions, tid reuse, order pairs across blocks, discrepancies by name, and the verdict. So a bounded witness has to reproduce those counts exactly, and nothing more.

## Measure first

Build a `--root` holding one complete week of hour files from before 2026-11-01, for example a directory of links to them, and the matching sessions file. Then run, from a clean checkout at the commit under review:

```bash
nix build .#mmpods
nix run .#heavy -- 8G /usr/bin/time -v ./result/bin/ibit_handoff \
  --root "$WEEK_ROOT" --sessions "$WEEK_SESSIONS" --out "$OUT" \
  --rev "$(git rev-parse HEAD)" --target .#mmpods --license "$TAG" \
  2> "$OUT/time.txt"
grep -E 'Maximum resident|Elapsed' "$OUT/time.txt"
jq '.witness.legs' "$OUT/report.json"
```

Repeat with two weeks. The difference between the two peaks is the cost of one week. Multiply it by the archive's weeks (2026-04-03 to 2026-10-31 is 30 weeks) and add the one-week peak to estimate a full run.

- **Full-run estimate under 8 GiB:** no code change. Run the full archive under the same `nix run .#heavy -- 8G` cap, and record the measured peak in the handoff page.
- **Over 8 GiB, or the one-week run is killed:** build the streaming witness below.

## Streaming witness

The aim is memory set by a chosen spill size rather than by the archive, with the same counts.

1. **Spill legs during pass 1.** Instead of appending to `legs`, validate each leg as `run` does now (dating and protected-window refusal first, then malformed and never-known), count the early discrepancies, and write valid legs to sorted runs of at most M legs in a private spool directory under `--out`. Sort each run by trade key, then source. Keep the refusal order: a protected leg still refuses the whole run.
2. **Merge by trade key.** Merge the runs k ways, so that every copy of one trade arrives together. Apply the existing per-group logic (`reduce_role`, pairing, side checks and retransmission handling) to each group as it arrives. Write each reconciled trade to a second set of runs, sorted by (crossed oid, resting oid), then known time.
3. **Merge by order pair.** Merge the second runs and apply the existing repeated-order-pair rule to each group. Count matches, signs, dates, eras and other actions from the trades that survive.
4. **Tid reuse.** Write (coin, tid, event time) to a third set of runs and count the keys with more than one distinct time while merging. A hash table would be simpler, but it grows with distinct tids.
5. **Clean up.** Delete the spool when the run ends, and also at start-up, as is already done for `report.json`.

Expected cost: O(n log n) time over three spill passes, and memory O(M + k) for k runs. Split `Ibit_witness.run` into a per-group function and an accumulator, so the in-memory path and the streaming path share one implementation of the rules. Keep the in-memory `run` as the reference. The same pattern already worked for `mm2 finish`, which reached about 41 MiB of peak resident memory on 245 MiB state files ([confirmation wall](../research/confirmation-wall/index.md)).

## Acceptance criteria

- **Same counts on synthetic data:** on every existing `ibit_witness` and `ibit_handoff` fixture, and on generated leg sets with copies, retransmissions, conflicts, missing legs and repeated order pairs spread across different runs, the streaming counts equal the in-memory counts. Test each case with spill sizes from 1 to 7, so the merges are exercised.
- **Byte-identical outputs:** the 14 rehearsal scenarios give byte-identical `report.json` and `manifest.txt` before and after the change.
- **Same refusals:** a protected or out-of-archive leg refuses the run in both paths, with the same error.
- **Desktop:** the one-week run gives byte-identical `report.json` and `manifest.txt` (compare `sha256sum`) under both paths. The streaming path's peak resident memory for two weeks is within 10% of its peak for one week.
- **No change to H-1:** no witness criterion, threshold or convention changes. This is an engineering change only.

## Out of scope

- **Session and grid memory:** taker tapes and the B0/B1 grid points are separate costs (see [resources](ibit-handoff.md#resources-and-restart)). Measure them in the same run.
- **All-coin witnessing:** whether H-1 should witness every coin is still open. Streaming would make it affordable, but it is a registration question.
