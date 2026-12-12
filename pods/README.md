# Runnable experiments

From the repository root, no keys or recordings required:

```sh
nix develop -c python -m pods.smoke
nix run .#selection
nix run .#probe -- packet 1
nix run .#probe -- grade B A B
nix run .#calibrate
nix run .#registration
nix develop -c python -m pods.selector_trial --calibrate
nix develop -c pytest -n 2 -q fabric/tests pods
```

**[Pod D registration](../fabric/transition/registration.ml)** submits a
baseline and a deterministic document rule to a disposable OCaml ledger.
A late-only packet must abstain. The constructed outcome tests settlement
and evidence retrieval, not reading skill.

**[Pod E smoke](smoke.py)** writes two synthetic recorder frames in a temporary
directory. An as-of view supplies bid/ask sizes for a probability of a higher
mid in one minute. Only after submission does the settlement frame arrive.
The run checks the raw bytes, catalog and simulation ledger. Its one outcome
is constructed; the scores test plumbing.

**[Study 1 selection](ocaml/selection.ml)** pairs the committed, stopped results
with the same manifest prefix of G100's recorded changes of leader. It
reports final picks, hindsight diagnostics and agent input groups. It does
not regenerate or rejudge the strategies. See the [paper](../docs/whitepaper.pdf).

**[Disagreement probe](ocaml/probe.ml)** compares two policies on three
synthetic markets selected only on training results. It uses an unfitted
majority vote. The grading command replays [locked choices](../audit/context/2026-12-11-disagreement.md).

**[Unscreened calibration](ocaml/calibration.ml)** keeps 6,000 markets,
allows both policies to abstain and reports paired differences by family.
[Results and interpretation](../docs/future-work.md).

**[Selector v1 replay](selector_trial.py)** retains the Python RNG and exact
packet formatting required by the published hashes. It generates synthetic training
packets. `--calibrate` measures disagreement between two cheap policies without
model calls. [Locked picks and replay commands](../audit/context/2026-12-11-selector.md)
show where both agents and both policies agreed.

For a new experiment, scope reads with [`PodView`](../fabric/views.py) and
pin the [service](../fabric/mcp_server.py) to the decision time. This limits
reads; it cannot backdate a live forecast. Injected clocks require a separate
simulation database. A digest identifies evidence; a resolver still has to
verify the observation against the registered target. [Research plan](../docs/future-work.md).
