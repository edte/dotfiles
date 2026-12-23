#!/bin/bash

# Toggle companion shell window inside the current session.

current_session=$(tmux display-message -p '#{session_name}')
current_wid=$(tmux display-message -p '#{window_id}')
current_wname=$(tmux display-message -p '#{window_name}')

is_companion=$(tmux display-message -p '#{@is_companion}')
if [ "$is_companion" = "1" ] || [ "$current_wname" = "${current_session}-shell" ]; then
    tmux set-option -w -t "$current_wid" @is_companion 1
    return_wid=$(tmux display-message -p '#{@companion_return_wid}' 2>/dev/null || true)
    if [ -n "$return_wid" ] && tmux display-message -p -t "$return_wid" '#{window_id}' >/dev/null 2>&1; then
        tmux switch-client -t "$return_wid"
        if [ "$return_wid" != "$current_wid" ]; then
            tmux set-option -g @last_window_id "$current_wid"
        fi
    else
        tmux last-window
        new_wid=$(tmux display-message -p '#{window_id}')
        if [ "$new_wid" != "$current_wid" ]; then
            tmux set-option -g @last_window_id "$current_wid"
        fi
    fi
    exit 0
fi

companion_wid=$(
    tmux list-windows -t "$current_session" -F '#{window_id}	#{window_name}	#{@is_companion}' |
        awk -F '\t' -v target="${current_session}-shell" '$3 == "1" || $2 == target { print $1; exit }'
)

if [ -n "$companion_wid" ]; then
    tmux set-option -w -t "$companion_wid" @is_companion 1
    tmux set-option -w -t "$companion_wid" @companion_return_wid "$current_wid"
    tmux select-window -t "$companion_wid"
    tmux set-option -g @last_window_id "$current_wid"
else
    new_wid=$(tmux new-window -P -F '#{window_id}' -n "${current_session}-shell" -c '#{pane_current_path}')
    tmux set-option -w -t "$new_wid" @is_companion 1
    tmux set-option -w -t "$new_wid" @companion_return_wid "$current_wid"
    tmux set-option -g @last_window_id "$current_wid"
fi
