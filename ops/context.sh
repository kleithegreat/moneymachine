#!/usr/bin/env bash
# Inventory is regenerated from a git tree; no second copy of the corpus.
set -euo pipefail
case ${1:-} in
  inventory)
    git ls-tree -rlz "${2:-HEAD}" | while IFS=$'\t' read -r -d '' meta path; do
      case "$path" in
        *.md|*.txt|*.tex|*.pdf|*.mdc|*.rst|.cursorrules|.cursor/rules/*|.claude/*|.agents/*|.github/instructions/*) ;;
        *) continue ;;
      esac
      case "$path" in
        audit/*|docs/research/*|docs/findings.md|docs/whitepaper.*) kind=evidence ;;
        AGENTS.md|CLAUDE.md|GEMINI.md|*/SKILL.md|.cursor*|.claude/*|.agents/*|.github/instructions/*) kind=instructions ;;
        PROGRESS.md|wiki/coordinator.md) kind=handoff ;;
        wiki/*|pods/README.md|subprojects/*/README.md) kind=reference ;;
        docs/*) kind=proposal ;;
        *) kind=contract ;;
      esac
      [[ $meta != 120000* ]] || kind=alias
      printf '%s\t%s\t%s\n' "$kind" "${meta##* }" "$path"
    done
    ;;
  check)
    base=${2:-HEAD}
    tree=$(git write-tree)
    [[ $(git ls-tree "$tree" -- CLAUDE.md) == 120000* &&
       $(git show "$tree:CLAUDE.md") == AGENTS.md &&
       $(git ls-tree "$tree" -- AGENTS.md) == 100644* ]] ||
      { echo "CLAUDE.md must link to AGENTS.md" >&2; exit 1; }
    forbidden=$(git ls-files -- data .keys.env '.CLAUDE_CODE_OAUTH_TOKEN_*')
    if [[ -n "$forbidden" ]]; then
      echo "Do not commit captures or credentials" >&2
      exit 1
    fi
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    git diff --no-renames --name-only -z --diff-filter=MDT "$base" "$tree" -- audit >"$tmp/paths"
    while IFS= read -r -d '' path; do
      git show "$base:$path" >"$tmp/before"
      git show "$tree:$path" >"$tmp/after"
      cmp -s -n "$(wc -c <"$tmp/before")" "$tmp/before" "$tmp/after" ||
        { echo "$path: append corrections, never replace evidence" >&2; exit 1; }
    done <"$tmp/paths"
    ;;
  *) echo "usage: $0 inventory [revision] | check [base]" >&2; exit 2 ;;
esac
