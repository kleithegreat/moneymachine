# E · Public field definitions, 2026-12-13

GPT-6.3 Astra. Documentation only; no subscriptions, messages, price
samples or outcomes. Hashes are of the HTML as retrieved. Current
documentation cannot certify which rules applied historically.

| Official document | HTTP | Bytes | SHA-256 |
|---|---:|---:|---|
| [OKX V5](https://www.okx.com/docs-v5/en/#public-data-websocket-funding-rate-channel) | 200 | 5,388,109 | `a4cbe15f2c38581321ca4782893f5a93d9cd0151822ba0476ec33d4638cd0efc` |
| [Bybit V5 ticker](https://bybit-exchange.github.io/docs/v5/websocket/public/ticker) | 200 | 107,627 | `a7b465b6b86b9dda3694196c3e7f15fade84f5b74ffea7d6cbe26867a8a08099` |
| [Binance USDⓈ-M mark price stream](https://developers.binance.com/docs/derivatives/usds-margined-futures/websocket-market-streams/Mark-Price-Stream) | 202 after redirect | 0 | No document returned |

- **OKX:** the funding-rate channel documents 30–90 s pushes, `ts` as
  data return time, `fundingRate` as current, `fundingTime` as settlement
  and `nextFundingTime` as the subsequent time. `next_period` and
  `nextFundingRate` are marked unsupported. `settFundingRate` applies to
  the current or previous cycle depending on `settState`. Do not substitute
  it. The docs explicitly note possible 6/4/2/1-hour intervals instead of
  eight. Record both times, `method`, `formulaType` and caps.
- **Bybit:** futures tickers push at 100 ms. In deltas, omitted fields
  mean unchanged. `ts` is message generation time. `fundingRate` is named
  only as funding rate. `fundingIntervalHour`, `fundingCap` and
  `nextFundingTime` are separate fields. An unrelated delta supplies no
  new funding observation or field timestamp. The docs do not establish
  a 60-second funding refresh.
- **Binance:** the empty response is an access failure. It provides no
  evidence for or against the proposed `r` mapping.

**Consequence:** no verified three-venue predicted-rate equivalence.
Require effective-dated rules, original funding-bearing messages and
capture/receipt evidence before a coverage test. Keep the
[proposed return experiment](../../wiki/research/funding-dispersion/index.md)
unscored.
