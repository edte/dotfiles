#!/bin/bash

# Toggle companion shell window inside the current session.

current_session=$(tmux display-message -p '#{session_name}')
current_window=$(tmux display-message -p '#{window_index}')
prev_file="/tmp/tmux_previous"

record_previous() {
    printf "%s\n%s\n" "$current_session" "$current_window" >"${prev_file}.$$"
    mv "${prev_file}.$$" "$prev_file"
}

is_companion=$(tmux display-message -p '#{@is_companion}')
if [ "$is_companion" = "1" ]; then
    record_previous
    tmux last-window
    exit 0
fi

companion_wid=$(
    tmux list-windows -t "$current_session" -F '#{window_id}	#{@is_companion}' |
        awk -F '\t' '$2 == "1" { print $1; exit }'
)

record_previous
if [ -n "$companion_wid" ]; then
    tmux select-window -t "$companion_wid"
else
    new_wid=$(tmux new-window -P -F '#{window_id}' -n "${current_session}-shell" -c '#{pane_current_path}')
    tmux set-option -w -t "$new_wid" @is_companion 1
fi
