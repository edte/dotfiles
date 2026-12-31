#!/bin/bash

# Jump back to the previous tmux window (stored in server option @last_window_id).
# Optional args: last_window.sh [client_tty] [pane_id]

rm -f /tmp/rime_tmux_pending_h

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UPDATE_HISTORY_SCRIPT="$CURRENT_DIR/update_history.sh"

target_client="${1:-}"
target_pane="${2:-}"

disp_args=()
[ -n "$target_pane" ] && disp_args=(-t "$target_pane")
client_args=()
[ -n "$target_client" ] && client_args=(-c "$target_client")

# Use printable '|' delimiter so C-locale callers (e.g. Squirrel) never corrupt control chars.
IFS='|' read -r current_wid prev_wid < <(
    tmux display-message -p "${disp_args[@]}" "#{window_id}|#{@last_window_id}"
)

if [ -z "$prev_wid" ]; then
    tmux set-option -g @last_window_id "$current_wid"
    exit 0
fi

if [ "$current_wid" = "$prev_wid" ]; then
    exit 0
fi

IFS='|' read -r prev_state target_key < <(
    tmux display-message -p -t "$prev_wid" "#{@agent_state}|#{session_name}:#{window_index}" 2>/dev/null || true
)
if [ -z "$target_key" ]; then
    tmux set-option -g @last_window_id "$current_wid"
    exit 0
fi

if [ "$prev_state" = "done" ] || [ "$prev_state" = "error" ]; then
    tmux switch-client "${client_args[@]}" -t "$prev_wid" \
        \; set-option -w -t "$prev_wid" @agent_state idle \
        \; set-option -w -t "$prev_wid" @agent_state_ts "$(date +%s)" \
        \; set-option -g @last_window_id "$current_wid" \
        \; refresh-client -S 2>/dev/null || true
else
    tmux switch-client "${client_args[@]}" -t "$prev_wid" \
        \; set-option -g @last_window_id "$current_wid"
fi

bash "$UPDATE_HISTORY_SCRIPT" "$target_key" >/dev/null 2>&1 &
