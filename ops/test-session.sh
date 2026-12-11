#!/usr/bin/env bash
set -euo pipefail
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
export PATH="$dir:$PATH" START="$PWD"
cat > "$dir/claude" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ $PWD != "$START" && "$*" == *"--model claude-opus-5-5 --effort high --safe-mode"* ]]
grep -q "example packet"
printf '{"is_error":false,"modelUsage":{"%s":{}},"result":"response"}\n' "${SERVED:-claude-opus-5-5}"
EOF
cat > "$dir/agy" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ $PWD != "$START" && "$*" == *"--model gemini-4-neon-high --effort high"* ]]
[[ $* == *"example packet"* ]]
echo response
EOF
chmod +x "$dir/claude" "$dir/agy"
for agent in neon opus; do
  [[ $(ops/session.sh "$agent" <<<"example packet") == response ]]
done
if SERVED=other ops/session.sh opus <<<"example packet"; then exit 1; fi
if ops/session.sh opus --resume id <<<"example packet"; then exit 1; fi
if ops/session.sh neon </dev/null; then exit 1; fi
