#!/usr/bin/env bash
# Render a Mermaid diagram as terminal text to a temp file using termaid.
#
# Usage:
#   ascii.sh <input.mmd>     # read from file
#   ascii.sh                 # read mermaid source from STDIN
#   echo '...' | ascii.sh
set -euo pipefail

BIN="$(command -v termaid || true)"
[[ -z "$BIN" && -x "$HOME/.local/bin/termaid" ]] && BIN="$HOME/.local/bin/termaid"
[[ -n "$BIN" ]] || {
  echo "ascii.sh: termaid missing. install fork: git clone https://github.com/edte/termaid.git ~/code/termaid && uv tool install --editable ~/code/termaid" >&2
  exit 3
}

INPUT=""
TMP_INPUT=""
ERR="$(mktemp -t mermaid-ascii-err)"
cleanup() {
  rm -f "$ERR"
  [[ -n "$TMP_INPUT" ]] && rm -f "$TMP_INPUT"
}
trap cleanup EXIT

if [[ $# -ge 1 && "$1" != "-" ]]; then
  INPUT="$1"
  [[ -f "$INPUT" ]] || { echo "ascii.sh: input not found: $INPUT" >&2; exit 2; }
else
  TMP_INPUT="$(mktemp -t mermaid-ascii-input)"
  INPUT="$TMP_INPUT"
  cat > "$INPUT"
  [[ -s "$INPUT" ]] || { echo "ascii.sh: empty stdin" >&2; exit 2; }
fi

OUTPUT="$(mktemp -t mermaid-ascii-out)"
if ! "$BIN" "$INPUT" > "$OUTPUT" 2>"$ERR"; then
  reason="$(sed -n '1,3p' "$ERR" | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
  [[ -n "$reason" ]] || reason="likely unsupported syntax"
  echo "ascii.sh: termaid failed: $reason" >&2
  rm -f "$OUTPUT"
  exit 5
fi
echo "$OUTPUT"
