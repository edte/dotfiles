#!/bin/bash

# Toggle companion shell window inside the current session.

current_session=$(tmux display-message -p '#{session_name}')
current_wid=$(tmux display-message -p '#{window_id}')

is_companion=$(tmux display-message -p '#{@is_companion}')
if [ "$is_companion" = "1" ]; then
    tmux set-option -g @last_window_id "$current_wid"
    tmux last-window
    exit 0
fi

companion_wid=$(
    tmux list-windows -t "$current_session" -F '#{window_id}	#{@is_companion}' |
        awk -F '\t' '$2 == "1" { print $1; exit }'
)

tmux set-option -g @last_window_id "$current_wid"
if [ -n "$companion_wid" ]; then
    tmux select-window -t "$companion_wid"
else
    new_wid=$(tmux new-window -P -F '#{window_id}' -n "${current_session}-shell" -c '#{pane_current_path}')
    tmux set-option -w -t "$new_wid" @is_companion 1
fi
