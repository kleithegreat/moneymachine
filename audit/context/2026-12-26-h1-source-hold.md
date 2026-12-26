# H-1 source-only replay · verified HOLD

2026-12-26 14:59 UTC (09:59 EST). GPT-6.3 Astra, desktop. The run
completed and the files passed integrity checks. **Two separate blockers:
unresolved source identity and inadequate matched support.** No target
was requested or read. This is not a verdict on IBIT returns.

## What ran

[H-1](2026-12-15-hl-ibit-archive-h1.md) with its [parent](2026-12-15-astra-p2-hl-ibit-bip.md).
Kevin's [approval](../decisions.md) was recorded before counts at
`dd39fef4701e7b0395d2ca772b8cfa0a1946493b`. Executables built from
`34d18e69a58af2c5dceebb9dc5d5a5d38b63c2a4`, `.#mmpods`,
`hl-archive-h1-source-only`, defaults except `--leading-legs exclude`
in the first file. The run reported **zero** excluded BTC legs. The
clock-pool limit stayed at 5%.

`prodesk7` ran from 09:10 UTC (04:10 EST) to 14:57 UTC (09:57 EST).
The service exited 0 because the launcher completed
its checks. Both `ibit_handoff` and the unsealed `ibit_freeze_report`
exited **3**. No pre-target record was created.

## What blocked the study

1. **Witness.** 77,575,106 checked matches on 212 dates, 39,828,169
   buys and 37,746,937 sells. All 318 unexplained discrepancies were
   `pair_same_oid`: the proposed maker and taker legs carried the same
   order ID. The [pair check](../../pods/ocaml/ibit_witness/ibit_witness.ml)
   distinguishes this from a side mismatch. The allowed unexplained
   count is zero. These files do not establish why the IDs agree.
2. **Replenished controls (R).** Of 240 admitted depleted shocks (S),
   58 had R (24.2%, required ≥50%). This also missed the separate
   75-pair floor. At this denominator **120** are required to meet both,
   a shortfall of **62**. Resolving the witness alone would leave this
   run on HOLD. The support calculation is conditional on the recorded
   replay, not a certification of those source identities.

The 58 controls split 13 earlier and 45 later. For the other 182, the
first empty stage was: S unbinned 1, cell 1, bin 21, reuse 0, overlap
15, final similarity checks 144. The last step checks flow, ratio
and momentum together; the counts do not identify which individual
constraint bound. No parameters were changed.

## Checks that passed

- All 137 registered sessions from 146 calendar candidates: 50 fast,
  87 slow, 29 weeks. 212 fill days, 200 book days. Replay validity
  reported no issue. All 9,993 hour files reported one frame.
- 240 S on 134 dates; 235 had both baselines. The 58 S/R pairs spanned
  55 dates, 29 slow dates and 28 weeks. The endpoint date and week
  floors passed. They do not substitute for pair count or coverage.
- Slow-era timely checks 20,075/20,828; 112/147 slow S met J.
  Reported design rank 11/11, condition 4.12. Clock pools present for
  236/240; 4/240 missing (1.67%). Neither the pool limit nor April 2
  spillover explains the HOLD.

## Evidence and scope of verification

The [desktop procedure](../../wiki/systems/ibit-handoff.md#desktop-acceptance-for-the-december-26-run)
checked the original registration and approval hashes, host input
checksums and all five output files across hosts. The host verified
19/19 archive files. Independently matched all 14 ordered volume names
and hashes in `source.json` to the pinned 19-file list. The local OCaml
verifier recomputed both embedded hashes, the manifest digest and
support checks: **154 passed, 0 integrity failures, exit 3 (HOLD)**.
Also verified both explanation checksums. This checks recorded evidence,
not a second replay or independent reconstruction of the design matrix.

Private, read-only desktop copy:
`~/.local/state/moneymachine/h1/20261226-34d18e69-accepted-hold/`.
`DESKTOP-SHA256SUMS` covers inputs, date, logs, output files and local
verifiers. No archive payload or event rows in Git.

| Artifact | SHA-256 |
|---|---|
| Desktop checksum list | `41b4dc68842a9f6ddfe375a52fcea8a5247505960544557c22534b3301b3abbc` |
| Archive `SHA256SUMS` | `71407d89661acd4decad728fd778dc03a62cf7670c3de289e107bfc8c3298973` |
| `sessions.txt` | `e43f797af838fb135d58d1e791c974a3f9e137e5a7dab4ad84236c27a54cfefa` |
| `manifest.txt` whole file | `cb4fe194715f08d41ad94fae449874e80ef45675b6564063af1bdd26e2b686a3` |
| Manifest logical digest | `51299dcc4fe8a2a74acc2ca5bde2dcbc1a048fd2ac98ef531c30fbb6f2f98573` |
| `report.json` whole file | `5843e09ed87dd9fc6ef92134a4aee0566259d6d380f7e4f23796ebb654ebf626` |
| `source.json` whole file | `7b8a2cd34259439cdb4ba9ec699622e409fd41e775b7adebe491db592e043619` |
| `report.json` embedded | `b14a86c60a5b08e91dab63fa91f307a258a61ef7d976bd3bc5e3af2efa5bb77f` |
| `source.json` embedded | `865b4f2957c7ce923f413b53af305553350fd38d101db3090935a76b61051d17` |
| `freeze.json` whole file | `a46ed53754e28488d742f90a310aa2cb358e334ed3ffcef8a0bf7f62c54159c3` |
| `freeze.md` whole file | `050a54de1957ff0d97f9b68a681b66764649e5a156df427edcb6d89c2a10a495` |
