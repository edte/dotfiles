#!/bin/bash

# Sync active tmux pane context to per-terminal /tmp/rime_term_ctx_<app> for Rime lua/vim_mode.lua.
# Format: "<pane_id>:<mode>" where mode is "agent" | "copy" | "shell".
# Per-terminal files prevent a tmux agent in kitty from polluting WeTERM/cmux.
# Usage:
#   sync_rime_ctx.sh                     # sync active client(s) per terminal app
#   sync_rime_ctx.sh --from-pane <id>    # only update terminal(s) whose active pane is <id>

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
from_pane=""
if [ "${1:-}" = "--from-pane" ]; then
    from_pane="${2:-}"
fi

resolve_term_app() {
    local pid="$1" ppid comm lower depth=0
    while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$depth" -lt 12 ]; do
        read -r ppid comm <<< "$(ps -o ppid=,comm= -p "$pid" 2>/dev/null || true)"
        [ -n "$comm" ] || break
        lower=$(printf '%s' "$comm" | tr '[:upper:]' '[:lower:]')
        case "$lower" in
            *kitty*)  printf 'kitty'; return 0 ;;
            *cmux*)   printf 'cmux'; return 0 ;;
            *weterm*) printf 'weterm'; return 0 ;;
        esac
        [ -n "$ppid" ] && [ "$ppid" != "$pid" ] || break
        pid="$ppid"
        depth=$((depth + 1))
    done
    return 1
}

write_pane_ctx() {
    local app="$1" active_pane="$2"
    local ctx_file="/tmp/rime_term_ctx_${app}"
    local sep=$'\x1f'
    local pane_info pane_cmd pane_in_mode pane_is_agent pane_pid mode ctx tmp

    pane_info=$(
        tmux display-message -p -t "$active_pane" \
            "#{pane_current_command}${sep}#{pane_in_mode}${sep}#{@pane_is_agent}${sep}#{pane_pid}" 2>/dev/null || true
    )
    [ -n "$pane_info" ] || return 0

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
    if [ -f "$ctx_file" ] && [ "$(cat "$ctx_file" 2>/dev/null)" = "$ctx" ]; then
        return 0
    fi

    tmp="${ctx_file}.tmp.$$"
    printf '%s\n' "$ctx" > "$tmp" && mv -f "$tmp" "$ctx_file"
}

seen_apps=""
while read -r _ client_pid active_pane; do
    [ -n "$client_pid" ] && [ -n "$active_pane" ] || continue
    app=$(resolve_term_app "$client_pid" || true)
    [ -n "$app" ] || continue
    case " $seen_apps " in
        *" $app "*) continue ;;
    esac
    seen_apps="$seen_apps $app"
    if [ -n "$from_pane" ] && [ "$active_pane" != "$from_pane" ]; then
        continue
    fi
    write_pane_ctx "$app" "$active_pane"
done < <(
    tmux list-clients -F "#{client_activity} #{client_pid} #{pane_id}" 2>/dev/null |
        sort -rn -k1,1
)
