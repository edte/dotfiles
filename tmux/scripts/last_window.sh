#!/bin/bash

# Jump back to the previous tmux window (stored in server option @last_window_id).

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UPDATE_HISTORY_SCRIPT="$CURRENT_DIR/update_history.sh"

current_wid=$(tmux display-message -p '#{window_id}')
prev_wid=$(tmux show-option -gqv @last_window_id)

if [ -z "$prev_wid" ]; then
    tmux set-option -g @last_window_id "$current_wid"
    exit 0
fi

if [ "$current_wid" = "$prev_wid" ]; then
    exit 0
fi

target_key=$(tmux display-message -p -t "$prev_wid" '#{session_name}:#{window_index}' 2>/dev/null || true)
if [ -z "$target_key" ]; then
    tmux set-option -g @last_window_id "$current_wid"
    exit 0
fi

tmux switch-client -t "$prev_wid"

prev_state=$(tmux display-message -p -t "$prev_wid" '#{@agent_state}' 2>/dev/null || true)
if [ "$prev_state" = "done" ] || [ "$prev_state" = "error" ]; then
    tmux set-option -w -t "$prev_wid" @agent_state idle 2>/dev/null || true
fi

bash "$UPDATE_HISTORY_SCRIPT" "$target_key"

tmux set-option -g @last_window_id "$current_wid"
