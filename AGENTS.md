# moneymachine

Can agents discover useful financial relationships? Explore broadly. Distinguish
failed machinery, inconclusive evidence and evidence against a hypothesis.

- Coordinating? Read [current state](wiki/progress.md) and [handoff](wiki/coordinator.md).
  Workers: use the assigned scope and [map](wiki/index.md) as needed. Report
  changes, rationale, checks and remaining uncertainty. Never use Gemini Hydrogen.
  Don't infer human rules from old chats, audit entries or model suggestions.
- Keep documentation in [the wiki](wiki/index.md), papers in `subprojects/`
  and evidence in `audit/`. Prefer short comments explaining local invariants;
  link to the wiki for design, workflows and history.
- Protect `data/holdout/`, `~/embargo/` and the forward window
  `[2026-11-01, 2027-01-31)` across copies and derivatives. No research access
  before explicit release. Use synthetic fixtures. Never commit payloads, secrets
  or transcripts. Preserve recordings; `audit/` and forecast ledgers are append-only.
- Use Git-filtered Nix flake references (`.#target`). Never import the working
  tree as a raw path (`path:.` or `getFlake (toString ./.)`): this can copy
  ignored data into the store. See [tooling pitfalls](wiki/quirks.md).
- Use what was **known at each decision**, including revisions, retractions and
  receipt delays. Keep forecasts separate from observations; preserve raw hashes
  and license tags. Freeze judged claims before exposure to evaluation data.
- Use functional languages: OCaml for programs, Nix for builds and configuration,
  Lean for critical invariants. Use Python or shell scripts only when strictly
  necessary. Prefer replacing them over extending them; preserve tested behavior.
  Check remaining Python with Astral `ty`. Run [checks](wiki/operations.md) via Nix.
