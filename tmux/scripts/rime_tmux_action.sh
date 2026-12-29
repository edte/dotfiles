#!/bin/bash

# Trigger tmux root-table shortcuts (Ctrl+Y/H/L/G) directly on the active client/pane.
# Used by Rime lua/vim_mode.lua when clearing a composing box causes Squirrel/IMKit
# to consume the triggering key event.

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
action="${1:-}"
[ -n "$action" ] || exit 0

read -r _ active_pane <<< "$(
    tmux list-clients -F "#{client_activity} #{pane_id}" 2>/dev/null |
        sort -rn -k1,1 |
        head -n 1
)"
[ -n "$active_pane" ] || exit 0

case "$action" in
    y)
        tmux copy-mode -t "$active_pane" 2>/dev/null || true
        tmp="/tmp/rime_term_ctx.tmp.$$"
        printf '%s\n' "${active_pane}:copy" > "$tmp" && mv -f "$tmp" /tmp/rime_term_ctx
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
