#!/bin/bash

# Jump back to the previous tmux window (stored in server option @last_window_id).

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UPDATE_HISTORY_SCRIPT="$CURRENT_DIR/update_history.sh"

sep=$'\x1f'
IFS="$sep" read -r current_wid prev_wid < <(
    tmux display-message -p "#{window_id}${sep}#{@last_window_id}"
)

if [ -z "$prev_wid" ]; then
    tmux set-option -g @last_window_id "$current_wid"
    exit 0
fi

if [ "$current_wid" = "$prev_wid" ]; then
    exit 0
fi

IFS="$sep" read -r target_key prev_state < <(
    tmux display-message -p -t "$prev_wid" "#{session_name}:#{window_index}${sep}#{@agent_state}" 2>/dev/null || true
)
if [ -z "$target_key" ]; then
    tmux set-option -g @last_window_id "$current_wid"
    exit 0
fi

if [ "$prev_state" = "done" ] || [ "$prev_state" = "error" ]; then
    tmux switch-client -t "$prev_wid" \
        \; set-option -w -t "$prev_wid" @agent_state idle \
        \; set-option -w -t "$prev_wid" @agent_state_ts "$(date +%s)" \
        \; set-option -g @last_window_id "$current_wid" \
        \; refresh-client -S 2>/dev/null || true
else
    tmux switch-client -t "$prev_wid" \
        \; set-option -g @last_window_id "$current_wid"
fi

bash "$UPDATE_HISTORY_SCRIPT" "$target_key" >/dev/null 2>&1 &
