#!/bin/bash

# Sync active tmux pane context to /tmp/rime_term_ctx for Rime lua/vim_mode.lua.
# Format: "<pane_id>:<mode>" where mode is "agent" | "copy" | "shell".
# Usage:
#   sync_rime_ctx.sh                     # sync from most recently active tmux client
#   sync_rime_ctx.sh --from-pane <id>    # only write if <id> is the active client's active pane

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
CTX_FILE="/tmp/rime_term_ctx"
from_pane=""
if [ "${1:-}" = "--from-pane" ]; then
    from_pane="${2:-}"
fi

sep=$'\x1f'
active_pane=$(
    tmux list-clients -F "#{client_activity}${sep}#{pane_id}" 2>/dev/null |
        sort -rn -t "$sep" -k1,1 |
        head -n 1 |
        awk -F "$sep" '{ print $2 }'
)
[ -n "$active_pane" ] || exit 0

if [ -n "$from_pane" ] && [ "$active_pane" != "$from_pane" ]; then
    exit 0
fi

pane_info=$(
    tmux display-message -p -t "$active_pane" \
        "#{pane_current_command}${sep}#{pane_in_mode}${sep}#{@pane_is_agent}${sep}#{pane_pid}" 2>/dev/null || true
)
[ -n "$pane_info" ] || exit 0

IFS="$sep" read -r pane_cmd pane_in_mode pane_is_agent pane_pid <<< "$pane_info"

mode="shell"
if [ "$pane_in_mode" = "1" ]; then
    mode="copy"
else
    case "$pane_cmd" in
        agy|codex|codex-*)
            mode="agent"
            ;;
        zsh|bash|sh|fish|vim|nvim)
            mode="shell"
            ;;
        *)
            if [ "$pane_is_agent" = "1" ]; then
                mode="agent"
            elif [ "$pane_cmd" = "node" ] && [ -n "$pane_pid" ]; then
                if ps -eo ppid=,args= 2>/dev/null | awk -v p="$pane_pid" '$1 == p && $0 ~ /(^|[\/ ])codex($|[- .])/ { found=1; exit } END { exit !found }'; then
                    mode="agent"
                fi
            fi
            ;;
    esac
fi

ctx="${active_pane}:${mode}"
if [ -f "$CTX_FILE" ] && [ "$(cat "$CTX_FILE" 2>/dev/null)" = "$ctx" ]; then
    exit 0
fi

tmp="${CTX_FILE}.tmp.$$"
printf '%s\n' "$ctx" > "$tmp" && mv -f "$tmp" "$CTX_FILE"
