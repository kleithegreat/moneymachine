# What a historical IBIT quote can prove about time

An evidence table for the target side of [H-1](../../audit/context/2026-12-15-hl-ibit-archive-h1.md) (assignment 26G, read 2026-12-26). It covers documentation only. No quote, trade or halt record was requested, no account was used and nobody was contacted. **H-1 stopped at a [verified source HOLD](../../audit/context/2026-12-26-h1-source-hold.md) on 2026-12-26,** on its Bitcoin side and before any quote. There is no replay and no target access, so nothing on this page is a next step for H-1. It is kept for any later study that needs historical quotes. The adapter it concerns is [`ibit_sip`](ibit-sip.md).

## Result

1. **Alpaca's `t` is probably not the SIP's time.** Staff wrote in 2021 and again in August 2025 that `t` on a *trade* is the participant's timestamp, the exchange's own time, and in 2022 that the SIP time isn't offered. Nothing found says this for quotes. H-1's [label-clock question](ibit-sip.md#decision-needed-the-label-clock) asks whether "the SIP timestamp" is enough, so it may be asking about a field the data doesn't have.
2. **The adapter could then hold most real sessions whichever way rows are ordered.** In SIP order, exchange times from different venues can run backwards, and one step back holds the session, or fails the request if it falls between two pages. Sorted by `t`, the SIP order is gone, and two different quotes at one `t` hold the session.
3. **When a quote reached a client in April to October 2026 can't be recovered.** Nobody recorded it for us. The best obtainable substitute is a bound.
4. **A bound may be enough,** because the quotes are labels and never signals. [Alternative B](#possible-separate-registrations) gives a lower and an upper return that hold for every clock error up to a stated size and every order of tied rows.
5. **One source expires.** Nasdaq's halt search shows only the last year, so April 2026 starts to drop out in April 2027.

## Evidence table

**Documented** means that a primary source states it. **Ask the provider** means that Alpaca could settle it. **Possibly unknowable** means that no source found recorded it. Source codes are listed [below](#sources).

| Question | What the sources say | Source | Status | What H-1's rules would make of it |
|---|---|---|---|---|
| Which tape carries IBIT? | Listed and traded on Nasdaq, so the UTP processor and tape C | N1 | Documented. Confirm with `z` | The UTP rules below apply |
| **Exchange event time** | `timestamp1` is the matching engine's publication time. Exchange clocks are held within 100 µs | U1 | Documented for the feed | The earliest time a quote could have existed |
| **SIP time** | `sipTime` is when the SIP produces the outbound message. NYSE Daily TAQ stores it beside the participant's time | U1, T1 | Documented to exist. Alpaca staff in 2022: not available | The clock H-1 seems to assume |
| What is `t` on an Alpaca quote? | Trades: the participant's time (2021, 2025). Quotes: nothing found | A1 | **Ask the provider** | Decides what "at or before the mark" means |
| **Dissemination time** | Measured from the participant's time to the SIP's exit, which is "not captured within the data message" | U2 | Documented as a distribution, not per quote | Can be bounded, not known |
| How long does the SIP take? | Tape C quotes, second quarter of 2024: median 12.8 µs, 99th percentile 18.0 µs. The report doesn't define its start and end points | U3 | Documented for 2024. A 2026 file by venue exists and was not opened | Far below the 2 s age limit |
| **Provider receipt** | Alpaca buys one aggregator's stream of both SIPs (2022). No receipt time is mentioned | A2 | **Ask the provider.** Probably unknowable | None if a bound is accepted |
| **Our receipt** | Never recorded | none | Possibly unknowable, permanently | H-1 already bars this claim |
| **Historical reconstruction** | Not stated whether history is the stream as first sent or was later repaired | none | **Ask the provider** | A repaired quote would be hindsight |
| **Quote corrections** | UTP defines corrections and cancels for trades and none for quotes. A wipe-out message zeroes one venue's quotes. TAQ has a quote-cancel field | U1, T1 | Documented for the feed. The provider's own edits: **ask** | "No corrections exist" is plausible, not shown |
| **Sequence** | Messages are sequenced by the transport protocol, not by a field in the quote. TAQ keeps a number that rises by one per tape C message. Alpaca's recorded schema has none | U1, T1, R1 | **Ask the provider,** or unknowable from Alpaca | Tied quotes hold the session |
| **Is a row the national best quote?** | Staff, April 2024: Alpaca provides no quotes other than the NBBO | A3 | Staff statement. **Ask** for documentation | H-1 requires it |
| Do odd-lot quotes appear? | UTP planned to add them to the same channels on **2026-04-27, inside H-1's window**. They don't change the NBBO | U1, U4, U5 | Plan documented, launch not confirmed. Alpaca's handling: **ask** | Audit sessions before and after that date apart |
| **Eligible conditions** | Eligible for the NBBO: A, B, H, O, R, Y. Not eligible: F, I, L, N, U, X, Z, 4. The NBBO itself has L, R and Y | U1 | Documented for the feed. Alpaca's mapping: **ask** | Fills most of the `conditions` supplement |
| What do zeros mean? | Staff, 2023: a zero means no quote yet that day. UTP leaves the NBBO blank when it can't be calculated | A4, U1 | Staff statement. **Ask** about zeros during the session | A withdrawn quote must not be skipped |
| **Halts** | UTP sends them as separate messages, and warns against reading trading status from quote conditions alone. Nasdaq's search covers the last year. An empty answer can also mean a bad query | U1, N2 | Documented source, separate from the quotes. **Expires** | H-1 refuses marks in a halt |
| Share unit | Quote sizes are in shares since 2025-11-03 | U1, R1 | Documented on both sides | None |
| **Account permission** | An automated support reply allows delayed SIP history for personal, non-commercial backtesting, stored locally | R2 | Not the signed agreement. Kevin's to verify (H3, H4) | Would block any request |
| Is IBIT's history complete? | Alpaca documents history since 2016 in general | R1 | Only an approved blind audit can show it | Coverage gate |
| Do Hyperliquid's clock and the exchanges' agree? | Nothing in our records states Hyperliquid's clock error | none | Possibly unknowable | The 2 s latency covers small errors, and nothing shows that they are small |

Most of what is documented describes the *feed*, not Alpaca. The rows about Alpaca rest on four forum threads, one support reply and the hashed records of December 15 and 16. Staff posts are not a specification and can be out of date.

**Not read:** Alpaca's current documentation. This session's network refuses that host, and it was not fetched another way. The desktop should read the historical quotes page, the FAQ and the condition-code page before sending the questions, since they may answer some of them.

## Questions for the provider

**Nothing needs them while H-1 is stopped.** They are ready to paste if a new study is registered. They name no symbol, strategy or account.

> I use the historical stock quotes endpoint with `feed=sip` for personal, non-commercial backtesting. Could you point me to documentation for the following, or answer directly? I am asking about dates from April to October 2026.
>
> 1. On a historical quote, is `t` the exchange's (participant's) timestamp or the SIP's timestamp? A forum answer from August 2025 says that trades use the participant's.
> 2. Is the other timestamp, or the time you received the quote, available for historical quotes on any plan or endpoint?
> 3. In what order are quotes returned: by `t`, or in the order the SIP sent them? Can `t` decrease from one row to the next?
> 4. If several quotes share the same `t`, does their order in the response match the order the SIP sent them? Is there a sequence number?
> 5. Is every row the national best bid and offer after that update? Are updates included when only the size or the exchange changes?
> 6. Are historical quotes exactly what was sent in real time? Do you ever add, remove or change quotes later, for example after an outage, and is there a list of such changes?
> 7. Since the SIPs added odd-lot quotes in 2026, do odd-lot quotes appear in this endpoint? If so, how are they marked and from what date?
> 8. During regular hours, what does a zero price or a zero size mean? How is a withdrawn quote shown?
> 9. Which quote condition codes can appear for tape C, and what does each mean? What does an empty list mean?
> 10. Do you offer historical trading halts and resumptions with times? If not, do quotes stop, or carry a code, during a halt?
> 11. How long may I keep downloaded quotes on my own computer?

Answers 1, 3 and 4 decide the label clock. A written answer to 5 and 6 fills two required fields of the adapter's supplement. If 2 is "no", the clock question can only be settled by a registration decision.

## Possible separate registrations

**None is registered or authorized, and none revives H-1.** Its source blockers, 318 unexplained order-ID pairs and 58 of the 120 replenished matches it needed, have nothing to do with quotes, so no label clock can lift them. H-1 also calls itself the sole replacement for its sample. Any design below would need its own registration, its own source checks and Kevin's approval before the first request.

| | Design | What it could claim | What it needs | Main weakness |
|---|---|---|---|---|
| **A** | H-1's strict label clock | Nothing: every session would be a HOLD | A documented availability time per quote | Probably impossible with Alpaca |
| **B** | **Exchange-time labels with an adverse envelope** (below) | A prediction of quotes, true for any clock error up to `D` | Answers 1, 5 and 6, a halt record, and Kevin's registration of `D` | Says nothing of fills or of errors larger than `D` |
| **C** | The same labels from NYSE Daily TAQ | As B, with true SIP times and order | A licence. Outside the $0 budget unless an academic subscription already covers it | Cost and terms |
| **D** | Record receipt times live | The only route to a trading claim | New dates from 2027-02-01, its own registration | Free real-time data is IEX only, not the national best quote |
| **E** | Minute bars in place of quotes | Nothing useful | none | **Rejected.** Bars hold trades, so neither the spread nor the 2 s age rule can be applied |

**B in detail.** Take a mark `m` and a tolerance `D`. Collect the quote in force at `m - D` and every row with `t` in `(m - D, m + D]`, all tied rows included.

- **Low return:** the highest ask at entry, the lowest bid at exit. **High return:** the reverse. In both, divide by the midpoint that makes the return worse or better respectively.
- If the true clock differs from `t` by at most `D`, the quote truly in force is in the set. So the true return lies between the two, whatever the order of ties. This is a bound, not an estimate.
- For S minus a control, pair S's low return with the control's high one, and the reverse for the upper value.
- **A pass may use only the low values and a kill only the high ones.** Anything else is a HOLD.
- Any invalid, halted or non-firm quote in the set refuses the mark. Keep age, size and coverage rules like H-1's.
- `D` must be fixed before access. 100 ms is a proposal: it is thousands of times the SIP delay published for 2024 and is a twentieth of the primary latency.
- **Unknown:** how much the envelope widens returns. If the best quote changes `k` times a second, about `2 k D` changes fall in each envelope. Only a blind audit could count them, and such a count needs no price.

**My recommendation:** do nothing now. If a later study needs historical quotes, send the questions first, since they cost nothing, and consider B only if `t` turns out to be the exchange's time or the order is undocumented.

## Decisions for a later study

None is needed while H-1 is stopped.

1. **Reword the label-clock decision.** Is the exchange's time on a quote enough for a historical label, with or without an envelope? The earlier wording assumed the SIP's time.
2. **Save the halt record before April 2027?** A search limited to halts from 2026-04-03 to 2026-10-31 would keep it. That is only worth doing if a new study of those dates is likely. It is a record about the target, so it needs your approval, and an unlimited search would also return dates inside the protected window.
3. **Is there an academic subscription to TAQ that covers this use?** Only that would make C free.

## Sources

Web pages were read on 2026-12-26 through a text extractor, so there are no raw hashes. Pin the original bytes before relying on any of them.

| Code | Source | Its date |
|---|---|---|
| U1 | [UTP Data Feed Services Specification 3.0a](https://utpplan.com/DOC/UtpBinaryOutputSpec-3.0a.pdf) §§1.2.2, 2.1–2.5, 3.3, 3.8, 4 | 2025-11-03 |
| U2 | [UTP realized latency charts](https://utpplan.com/PageParts/LatencyCharts.html) | undated |
| U3 | [UTP statistics, June 2024](https://utpplan.com/DOC/UTP_Website_Statistics_Q2-2024-June.pdf) | 2024 Q2 |
| U4 | [UTP Vendor Alert 2026-9](https://www.nasdaqtrader.com/TraderNews.aspx?id=UTP2026-09) | 2026-03-18 |
| U5 | [UTP odd-lot quotes FAQ](https://www.utpplan.com/DOC/Nasdaq%20UTP%20SIP%20Odd%20Lot%20Quotes%20FAQ%20Finalized%20Version.pdf) | 2026, before launch |
| T1 | [NYSE Daily TAQ client specification 4.3](https://www.nyse.com/publicdocs/nyse/data/Daily_TAQ_Client_Spec_v4.3.pdf) | 2026-03-03 |
| N1 | [SR-NASDAQ-2025-008, Amendment 2](https://listingcenter.nasdaq.com/assets/rulebook/nasdaq/filings/SR-NASDAQ-2025-008_Amendment_2.pdf) | 2025-07 |
| N2 | [Nasdaq trading halt search](https://www.nasdaqtrader.com/trader.aspx?id=TradingHaltSearch), form only | undated |
| A1 | [Alpaca forum: trade timestamps](https://forum.alpaca.markets/t/v2-api-what-is-the-timestamp-in-stream-trade-schema-and-how-to-filter-late-reported-trades/4839), staff | 2021-03-08, 2022-05-17, 2025-08-09 |
| A2 | [Alpaca forum: source of historical data](https://forum.alpaca.markets/t/what-is-the-source-of-the-historical-data/10603), staff | 2022-09-23 |
| A3 | [Alpaca forum: NBBO quotes](https://forum.alpaca.markets/t/does-alpaca-have-nbbo-quotes-from-all-exchanges/14055), staff | 2024-04-17 |
| A4 | [Alpaca forum: understanding quote data](https://forum.alpaca.markets/t/understanding-quote-data/13098), staff | 2023-11-04 |
| R1 | [Repository record of Alpaca's documentation](../../audit/context/2026-12-15-wave17-preflight.md#broker-documentation-not-entitlement), hashed | 2026-12-15 |
| R2 | [Repository record of Alpaca's support reply](../../audit/context/2026-12-16-duet-closeout.md#follow-up--alpaca-support) | 2026-12-16 |
