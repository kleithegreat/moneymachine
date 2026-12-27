# IBIT witness memory

The H-1 archive witness reconciles both legs of every fill of the chosen coin. Its reference form, [`Ibit_witness.run`](../../subprojects/bitcoin-ibit/ibit_witness/ibit_witness.mli), holds every leg in memory. The bounded form, [`Ibit_witness_stream`](../../subprojects/bitcoin-ibit/ibit_witness/ibit_witness_stream.mli), gives the same counts, refusals and verdict in memory set by a chosen spill size, and [`ibit_handoff`](ibit-handoff.md) uses it by default. No witness criterion, threshold or convention differs between them. All figures here come from synthetic legs on a four-core cloud machine. The real archive ran once, on 2026-12-26, and ended in a [source HOLD](../../audit/context/2026-12-26-h1-source-hold.md).

## What was measured before any change

The reference with the leg list the handoff kept, one process per size:

| Legs | Peak resident memory |
|---:|---:|
| 100,000 | 94 MiB |
| 200,000 | 183 MiB |
| 400,000 | 373 MiB |
| 800,000 | 744 MiB |
| 1,600,000 | 1,561 MiB |
| 3,200,000 | 3,138 MiB |

That is 0.98 KiB per leg and exactly linear. The archive has [78,036,923 BTC taker trades](../../audit/context/2026-12-15-hl-ibit-bip-feasibility.md), so about 156 million legs and, extrapolated, about 150 GiB. The earlier plan's limit for leaving the witness alone was 8 GiB.

## How the bounded witness works

1. Each leg is checked alone first (dating and protected window, then shape and receipt), by the reference's own function. A refusal is for the leg the reference would name.
2. Valid legs go to an [external sort](../../subprojects/bitcoin-ibit/ibit_spill/ibit_spill.mli) ordered by coin, tid, event time, role and source. Every copy of a trade, on whatever dates it was filed, then arrives together, and so does every event time of a tid.
3. Each reconciled trade goes to a second external sort ordered by coin, taker oid and maker oid. Every trade of an order pair arrives together, so repeats across blocks and dates are found over the whole archive, not per day.
4. A group is reduced in constant memory. One trade with four million copies costs no more than one with two.

Runs are zstd files in a private spool. At most `--fan-in` are open at once; more are merged in passes. A run file that is cut short or altered is refused, never read as a shorter run.

The accepted matches are not kept. `source.json` carries a digest of the match set that does not depend on order, which the reference also gives, and at most five examples of each kind of discrepancy.

## What the bounded witness costs

| Legs | `--spill` | `--fan-in` | Peak resident memory |
|---:|---:|---:|---:|
| 1.6 million | 131,072 | 64 | 325 MiB |
| 3.2 million | 131,072 | 64 | 298 MiB |
| 6.4 million | 131,072 | 64 | 344 MiB |
| 25.6 million | 131,072 | 64 | 371 MiB |
| 6.4 million | 32,768 | 32 | 132 MiB |
| 25.6 million | 32,768 | 64 | 174 MiB |
| 8 million, all copies of one trade | 131,072 | 64 | 137 MiB |

Disk was 125 bytes per leg at its peak, so expect about 20 GB of spool for the full archive. The 25.6 million legs took four minutes. What still grows is one counter per distinct `dir` text, and nothing else.

## Evidence that the results are equal

- Every `ibit_witness` fixture runs through both forms, with spill sizes 1 to 7 on the small ones.
- Generated leg sets with copies, retransmissions, conflicts, missing legs, repeated order pairs and reused tids across runs: equal counts, digest and refusals for every spill size, fan-in and arrival order tried.
- 3,000 hostile streams against the reference as it stood on `main` before this work: no difference, 262 refused by both. The red team repeated this with 3,000 worlds of its own and found none either.
- `--witness memory` runs the reference inside the handoff. `report.json` and `manifest.txt` are the same bytes.

To repeat the scaling runs from a clean checkout (the first number is trades, and each has two legs):

```bash
nix develop .#mmpods -c bash -c 'dune build ./subprojects/bitcoin-ibit/ibit_witness &&
  bench=./_build/default/subprojects/bitcoin-ibit/ibit_witness/ibit_witness_bench.exe &&
  "$bench" memory 800000 &&
  "$bench" stream 12800000 131072 64 &&
  "$bench" skew 4000000 131072 64'
```

Memory outside the witness is in the [handoff's resources section](ibit-handoff.md#resources).

## Open

Whether H-1 should witness every coin is a registration question. It would mean about 507 million legs; the bounded form makes that a matter of disk and time.
