#!/usr/bin/env bash
# A bounded second opinion from a sanitized stdin packet. No repo or prior chat required.
set -euo pipefail
[[ $# == 1 && ($1 == opus || $1 == neon) ]] || {
  echo "usage: session opus|neon < packet" >&2
  exit 2
}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
packet=$(cat)
[[ -n "$packet" ]] || { echo "empty packet" >&2; exit 2; }
prompt="Use only this packet. Do not use tools. Report concrete findings and uncertainty.

$packet"
case $1 in
  opus)
    timeout 10m claude -p --model claude-opus-5-5 --effort high --safe-mode \
      --tools '' --no-session-persistence --output-format json <<<"$prompt" |
      jq -er 'if .is_error == false and (.modelUsage | keys) == ["claude-opus-5-5"]
              then .result else error("failed session or unexpected model") end'
    ;;
  neon)
    timeout 10m agy --model gemini-4-neon-high --effort high --disable-slash-commands \
      --settings '{"permissions":{"deny":["command(*)","read_file(*)","write_file(*)","read_url(*)","execute_url(*)","mcp(*)"]}}' \
      -p "$prompt" </dev/null
    ;;
esac
