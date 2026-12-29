#!/bin/bash

# Trigger tmux root-table shortcuts (Ctrl+Y/H/L/G) directly on the target terminal app's active pane.
# Used by Rime lua/vim_mode.lua when clearing a composing box causes Squirrel/IMKit
# to consume the triggering key event.
# Usage: rime_tmux_action.sh <kitty|cmux|weterm> <y|h|l|g>

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
target_app="${1:-}"
action="${2:-}"
[ -n "$target_app" ] && [ -n "$action" ] || exit 0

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

active_pane=""
while read -r _ client_pid pane_id; do
    [ -n "$client_pid" ] && [ -n "$pane_id" ] || continue
    app=$(resolve_term_app "$client_pid" || true)
    if [ "$app" = "$target_app" ]; then
        active_pane="$pane_id"
        break
    fi
done < <(
    tmux list-clients -F "#{client_activity} #{client_pid} #{pane_id}" 2>/dev/null |
        sort -rn -k1,1
)
[ -n "$active_pane" ] || exit 0

case "$action" in
    y)
        tmux copy-mode -t "$active_pane" 2>/dev/null || true
        ctx_file="/tmp/rime_term_ctx_${target_app}"
        tmp="${ctx_file}.tmp.$$"
        printf '%s\n' "${active_pane}:copy" > "$tmp" && mv -f "$tmp" "$ctx_file"
        ;;
    h)
        tmux run-shell -t "$active_pane" -b "$HOME/dotfiles/tmux/scripts/last_window.sh" 2>/dev/null || true
        ;;
    l)
        tmux run-shell -t "$active_pane" -b "$HOME/dotfiles/tmux/scripts/switch_window.sh" 2>/dev/null || true
        ;;
    g)
        tmux run-shell -t "$active_pane" -b "$HOME/dotfiles/tmux/scripts/toggle_shell.sh" 2>/dev/null || true
        ;;
esac
