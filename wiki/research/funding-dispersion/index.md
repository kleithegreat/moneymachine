# E · Funding dispersion

[Paper](../../../subprojects/funding-dispersion/whitepaper.pdf) · [LaTeX](../../../subprojects/funding-dispersion/whitepaper.tex) · [Proposal](proposal.md) ·
[Field and timing checks](feasibility.md) · [Survey record](../literature-receipts.md)

Does the change in predicted funding relative to peers forecast next
quarter-hour relative returns? This proposal requires three venues,
continuous warm-up and a roster fixed before observing returns. The
earlier single-venue book probe cannot establish coverage.

[Documentation check](../../../audit/context/2026-12-13-funding-fields.md):
OKX marks `nextFundingRate` unsupported. A Bybit delta can update the
ticker without refreshing funding. The Binance documentation request
returned an empty body. Cross-venue equivalence remains open. [Wave 10 REST probes](../../../audit/context/2026-12-13-wave10-probes.md#2-study-e--binance--okx--bybit-public-rest-metadataschema-probe)
confirmed OKX HTTP 200 across `549` live linear USDT SWAPs (`nextFundingRate=""`,
`ts` ~63–64s behind `Date`), while Binance (`451`) and Bybit (`403`) blocked
direct US-host REST access under the no-VPN/no-proxy rule, leaving 3-venue
symbol overlap and Tardis mappings unresolved before any Tardis spend.

Verify field meaning, interval changes and the age of the original funding
message before fitting models. Delaying the whole feed by two seconds
under a strict two-second quote cap would erase the sample. Stress funding
separately and measure quote attrition. The supplied field mappings are
leads; there is no scored return claim.

Build from the root: `nix build .#whitepaper-funding-dispersion`.
