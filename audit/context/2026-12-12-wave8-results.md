# Wave 8 · readiness and metadata gates

## S4b

[Freeze](2026-12-12-s4b-readiness.md) `49bd10b`, implementation `05b7a83`.
`nix run .#readiness` stdout SHA-256
`6e36a9d5c6e2733b46848a7fe65cffe745c503ab445c6d9bd3d14b056fa8c4b3`,
also reproduced after splitting the CLI. OCaml 5.4.1, 1,000 development
packets in each of five strata. Expected net per fresh synthetic round,
paired packet standard errors. Apply the frozen gates to point estimates.

| Contrast | Estimate | SE | Minimum |
|---|---:|---:|---:|
| Screen − Fixed, missing drivers equally weighted | .12513167 | .00250783 | .05 |
| Oracle − Screen, same weights | .09899500 | .00243328 | .03 |
| Screen − Base, positive single | −.00268000 | .00119123 | −.01 |
| Screen − Base, noise | −.00083000 | .00008729 | −.005 |

All pass. Screen − Base by missing driver: .134420 negative pair,
.142670 signed triple, .094715 signed majority. Full − Screen on the
equal mixture: .01667167 (SE .00309245). Oracle knows the driver.
These are development contrasts, not estimates of achievable agent gains.
No judged packets, agent responses or financial observations.

## D0

[Freeze](2026-12-12-weather-coverage.md) `49bd10b`. First roster day in
each block: January 2, April 3, July 3, October 3 of 2024. NOAA National
Blend of Models, [archive](https://registry.opendata.aws/noaa-nbm/).
Inventory only, previous 18Z run, CONUS. SHA-256 in order **core f024,
core f030, qmd f030**. Object URL pattern:
`https://noaa-nbm-grib2-pds.s3.amazonaws.com/blend.YYYYMMDD/18/TYPE/blend.t18z.TYPE.fHHH.co.grib2.idx`.

| Run | core 024 | core 030 | qmd 030 |
|---|---|---|---|
| 20240101 | `92cf8424644a0dd86e0604942bcc9f82b94ae23370abc56f146bf232b3d93c8f` | `b4b3bf8dc5fcd05e86c2e6a164dad7fcc57e919042b02e0a250a50ea8b86a7fa` | `259ecfbb07add4d1aa1147dee7a239b994cc464b81a782df1e1d24e58e243f2f` |
| 20240402 | `02bb57e55ec57546bb60882af2a72fd912cbe6f23e2a31326775666b1a802654` | `5e79216ec665c9a5fdb60140fab69b5df6feeb45374e01a44691b9476e8b7546` | `0e7f05c7668f7f98b244e065f96e4aa23e3cf92d8e6b483997490399d4383ef1` |
| 20240702 | `a58ccae8f05670d3da66d497e6ddb360c8153e44644dbe1cc494c54d81a4faf1` | `5fc6e482fe03203912ac675127c59f768ae3362b270180885b07f126e182ec10` | `875e116e4ea5b9712acb945003c7fa3b637f898cd24a6e1e1339c1933582b1d2` |
| 20241002 | `4382d4ba5657d80defe1fbc9141ae6c608403c41d3c359ef900d7b2e2e993253` | `455a11fa9a0a2a6c6cc26d0644a034dc4988f871993e36ec619484065d35730c` | `d939cd96651bc8b2c72f23dbf0a629225e371ed10388be27fefc34558bc39095` |

Every sampled core f030 lists TMAX at 2 m, hours 18–30, plus ensemble
standard deviation. That covers 06:00–18:00 fixed CST; the target needs
hours 12–36. Neither this pair nor the other sampled listings supplies
the required full-day maximum quantiles. HEAD responses from IEM and
NCEI do not establish usable discussion versions or daily resolution.
Rights, observation-day correspondence and actual receipt remain open.
Stop before expanding the sample. No target values, forecasts or scores;
the 90/100 and 20/25 requirements cannot be evaluated.

## Exploratory diversity control

Suggested by a Gemini critique (Neon high requested, backend unverified).
After calibration, reused the development draws with no new spending
decision. Greedily skip additions with absolute correlation ≥ .5 with
any prior addition, computed over all 256 sign states. Use Screen's
ordering and four slots. `nix run .#readiness -- --diversity` stdout
SHA-256 `63098279bb4a26567b54b35ba7cdc549613a6ce56a0ab0dc07567966fff60107`.
The original six-arm output remained byte-identical.

| Stratum | Changed sets / 1,000 | Diverse − Screen | Paired SE |
|---|---:|---:|---:|
| Negative pair | 365 | .00724000 | .00155531 |
| Signed triple | 432 | .00054000 | .00170041 |
| Signed majority | 720 | −.02245000 | .00255347 |
| Positive single | 669 | −.00068000 | .00094701 |
| Noise | 374 | −.00006000 | .00004470 |
