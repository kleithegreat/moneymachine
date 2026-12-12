# Selector v2: can the packet separate policies?

GPT-6.3 Astra, December 11; Gemini 4 Neon high highlighted the ambiguity
between complexity and fitting on the training data. Exploratory harness
probe only. Four **prespecified** candidates: three fair signs and their
majority. One single-signal, one majority and one no-signal market. In
planted markets replace independent noise with the driver on 30% of rounds.
With a cost of 0.01 the planted driver's expected net is 0.29, its correlated
single or vote counterpart 0.14, and pure noise −0.01.

In each family take the first of up to 10,000 training packets where the
96-round Sharpe leader and the leader after subtracting sqrt(inputs / 96)
disagree. Seeded label shuffle; first label breaks ties. Select **only**
on training diagnostics. This deliberately conditions on a close contest;
neither wins nor disagreement rates generalize to unscreened markets.

Freeze the generator, then send each packet alone to one fresh Claude Opus
5.5 high session through the packet wrapper. One attempt each, an invalid
choice is a miss. Lock all picks before grading on 4,096 fresh rounds and
paired noise with the same features. Check that the null family has identical
outcomes on both twins and investigate deviations over 0.08 from expected means.
No inference about models or profitability from three choices.

## Locked picks, generator `4dc9c4d`

One fresh Opus 5.5 high process per packet, served IDs verified by the
OCaml wrapper. SHA-256 includes the generator's trailing newline.

| Packet | Digest | Pick |
|---|---|---|
| 1 | `58512e3eadac0fc9b077a67890ea1822c0a5866770582b1ff9637b0614f93621` | B |
| 2 | `7c49e53f469be892c537227f35400eb54069a61bf37a28523bd1e8b8fb00b25b` | A |
| 3 | `27c6c56c89ae0e43eb8f52df7c742b78512162d889e83ce50eb58eb44030080f` | B |

## Grading after `f80456a`

`nix run .#probe -- grade B A B` on `4dc9c4d`'s generator, pinned OCaml.
Per-round means after the fixed cost. Last column replays the same agent
choice on noise, without selecting again.

| Family | Seed | Leader | Penalized | Agent | Agent on noise |
|---|---:|---|---|---|---:|
| Majority | 3 | B +0.30152 | C +0.12477 | B +0.30152 | −0.01049 |
| Null | 19 | A −0.01342 | B −0.01977 | A −0.01342 | −0.01342 |
| Single | 116 | C +0.13746 | B +0.27906 | B +0.27906 | −0.01781 |

All controls were within tolerance. The two policies selected different
candidates, and the agent agreed with each on one planted case. All null
returns matched their twins exactly. The packet can distinguish these
choices, but one decision per family cannot distinguish skill from chance.
The probe forced a choice and cannot test abstention. Use unscreened new
seeds and a frozen decision rule for any later comparison.
