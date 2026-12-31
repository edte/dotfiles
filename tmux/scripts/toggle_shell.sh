#!/bin/bash

# Toggle companion shell window inside the current session.

rm -f /tmp/rime_tmux_pending_g

sep=$'\x1f'
IFS="$sep" read -r current_session current_wid current_wname is_companion return_wid < <(
    tmux display-message -p "#{session_name}${sep}#{window_id}${sep}#{window_name}${sep}#{@is_companion}${sep}#{@companion_return_wid}"
)

if [ "$is_companion" = "1" ] || [ "$current_wname" = "${current_session}-shell" ]; then
    if [ -n "$return_wid" ] && tmux display-message -p -t "$return_wid" '#{window_id}' >/dev/null 2>&1; then
        if [ "$return_wid" != "$current_wid" ]; then
            tmux set-option -w -t "$current_wid" @is_companion 1 \
                \; switch-client -t "$return_wid" \
                \; set-option -g @last_window_id "$current_wid"
        else
            tmux set-option -w -t "$current_wid" @is_companion 1 \
                \; switch-client -t "$return_wid"
        fi
    else
        tmux set-option -w -t "$current_wid" @is_companion 1 \; last-window
        new_wid=$(tmux display-message -p '#{window_id}')
        if [ "$new_wid" != "$current_wid" ]; then
            tmux set-option -g @last_window_id "$current_wid"
        fi
    fi
    exit 0
fi

target_name="${current_session}-shell"
companion_wid=""
while IFS="$sep" read -r wid wname wcomp; do
    if [ "$wcomp" = "1" ] || [ "$wname" = "$target_name" ]; then
        companion_wid="$wid"
        break
    fi
done < <(tmux list-windows -t "$current_session" -F "#{window_id}${sep}#{window_name}${sep}#{@is_companion}")

if [ -n "$companion_wid" ]; then
    tmux set-option -w -t "$companion_wid" @is_companion 1 \
        \; set-option -w -t "$companion_wid" @companion_return_wid "$current_wid" \
        \; select-window -t "$companion_wid" \
        \; set-option -g @last_window_id "$current_wid"
else
    new_wid=$(tmux new-window -P -F '#{window_id}' -n "$target_name" -c '#{pane_current_path}')
    tmux set-option -w -t "$new_wid" @is_companion 1 \
        \; set-option -w -t "$new_wid" @companion_return_wid "$current_wid" \
        \; set-option -g @last_window_id "$current_wid"
fi
