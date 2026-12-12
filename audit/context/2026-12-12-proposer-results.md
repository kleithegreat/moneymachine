# S4a · A cheap screen finds missing pairs

Design `70d6c55` ([freeze](2026-12-12-proposer.md)), implementation
`5cf8b88` ([OCaml](../../pods/ocaml/proposer.ml)). One run, OCaml 5.4.1,
zero-based strata and indices, no exclusions or added seeds. Replay from
the integrated tree with `nix run .#proposer`. SHA-256:

- `proposer.ml`: `f87dc0a9c1246bcecc106ba9ed225ace4317dd7e0de2d614b7abaf3f997250ca`
- stdout including final LF: `08a53df6ac84988f88db00b1a32a67a85f9fff943edbf0d0e6b3c04d07d2af1e`

Each row covers 2,000 independent markets. Entries are coverage counts;
hits count entries that picked the driver. Net per round is
`(.30 × hits − .01 × entries) / 2000`, exact conditional on picks.

| Driver | Library | Entries | Hits | Mean net |
|---|---|---:|---:|---:|
| Pair | Base | 366 | 0 | −.001830 |
| Pair | Fixed | 707 | 228 | .030665 |
| Pair | Screen | 1675 | 1464 | .211225 |
| Pair | Full | 1904 | 1503 | .215930 |
| Single | Base | 1751 | 1663 | .240695 |
| Single | Fixed | 1768 | 1645 | .237910 |
| Single | Screen | 1780 | 1648 | .238300 |
| Single | Full | 1875 | 1566 | .225525 |
| Noise | Base | 365 | 0 | −.001825 |
| Noise | Fixed | 535 | 0 | −.002675 |
| Noise | Screen | 512 | 0 | −.002560 |
| Noise | Full | 1250 | 0 | −.006250 |

Paired differences ± one packet SE (sample SD of the difference divided
by √2000). Gates on point estimates in bold:

| Contrast | Pair | Single | Noise |
|---|---:|---:|---:|
| Fixed − Base | .032495 ± .002078 | −.002785 ± .000634 | −.000850 ± .000062 |
| Screen − Base | .213055 ± .002896 | **−.002395 ± .000579** | **−.000735 ± .000058** |
| Full − Base | **.217760 ± .002868** | −.015170 ± .001439 | −.004425 ± .000111 |
| Screen − Fixed | **.180560 ± .003279** | .000390 ± .000751 | .000115 ± .000079 |

**Pass: design S4b only.** Pair gains exceed .05 and .02 respectively;
both other Screen − Base estimates exceed −.005. Screen recovered 97.8%
of Full's improvement on pairs. Full is not an upper bound: it lost more
on singles and noise. Screen used 28 discovery evaluations for four slots,
whereas Fixed searched nothing. A comparison matching only the number of
slots would confound search effort with proposal quality. Freeze a new
family, evaluation budget, failure accounting and gates before any agent
trials. No agent evidence or live-market inference here.
