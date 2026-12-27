# Historical IBIT across dates (H-1)

This page records how the H-1 source stage behaves when records, identities and sessions cross dates, and which questions the registered text leaves open. The tests are in [`subprojects/bitcoin-ibit/ibit_multiday/`](../../subprojects/bitcoin-ibit/ibit_multiday/ibit_multiday_test.ml): 167 checks on invented records over four to six UTC dates, worked by hand or compared with an integer oracle that shares no code with the detector. They run in `pod-experiments`.

## Settled behaviour

| Topic | Behaviour |
|---|---|
| Date of a record | The UTC date it became known, whatever file holds it |
| Copies of one fill | Counted once, at the earliest known time, within a file date and the next |
| Conflicting copies | Another price, size or side for one identity makes the replay invalid |
| UTC midnight | Flow, prior depth, cooldown and warm-up all restart. A pending check is dropped |
| Warm-up | 60 s from the first record known on the date |
| First check | Decides once. A stale, refilled or misaligned first check is never replaced by a later book |
| Ties | Book and trade: the check resolves first. Two books: earlier exchange time, then line order |
| Sessions | New York dates. In a session the New York, UTC and signal dates are the same |

## Defects fixed

- **One fill on two dates:** when the copy read first was known after midnight and a later copy before it, both dates counted the fill. The later-known copy is now withdrawn.
- **B1 at exactly $3M:** a rounded sum depended on the order of tied fills, so B1 could miss a point where the detector triggered. Both now use one exact sum.
- **Session tape:** controls were built from one date of fill files while the detector saw late records from the day before. The tape now reads both dates, and the run is a HOLD if its fills differ from the replay's.

## Questions for a decision

Each test named "open question" pins what the code does today. None is an endorsement.

| Question | Today | Effect |
|---|---|---|
| How long is a fill's identity remembered? | The file date and the next | A copy two or more dates later counts as new flow, without a warning. The whole-archive witness holds the run unless that block is documented as retransmitted |
| May the same flow trigger again after its first check refilled or misaligned? | Yes. Each new trade above $3M is a new trigger | On the synthetic market, 2,958 of 4,710 slow-era triggers were repeats, and 66 of 516 S signals followed one |
| Does a qualifying moment before 09:35 start the 15-minute cooldown? | For S yes, for B0 and B1 no | S at 09:34:41 is refused and silences S until 09:49:41. B1 is admitted at 09:35:00 |
| Which of two decisions at one time is admitted? | The first in input order | Only matters if two sources of decisions are merged |
| Is $3M compared in decimals? | No, each price times size is rounded first | Seven fills worth exactly $3,000,000 can total one rounding step less and not trigger |

No remembering period was added: the registration states none.
