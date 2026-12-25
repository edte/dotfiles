#!/bin/bash

# Output compact agy state summary for tmux status-right.
# Prints nothing when no active agy window is waiting/error/done/running.

agy_windows=$(tmux list-panes -a -F "#{session_name}:#{window_index}	#{pane_current_command}" 2>/dev/null | awk -F '\t' '$2 == "agy" { print $1 }' | sort -u)
[ -n "$agy_windows" ] || exit 0

summary=$(
    tmux list-windows -a -F "#{session_name}:#{window_index}	#{@agent_state}" 2>/dev/null |
        AGY_LIST="$agy_windows" awk -F '\t' '
            BEGIN {
                n = split(ENVIRON["AGY_LIST"], arr, "\n")
                for (i = 1; i <= n; i++) {
                    if (arr[i] != "") has_agy[arr[i]] = 1
                }
            }
            has_agy[$1] {
                if ($2 == "waiting") waiting++
                else if ($2 == "error") error++
                else if ($2 == "done") done++
                else if ($2 == "running") running++
            }
            END {
                out = ""
                if (waiting > 0) out = out (out ? " " : "") "⚠️" waiting
                if (error > 0)   out = out (out ? " " : "") "❌" error
                if (done > 0)    out = out (out ? " " : "") "✅" done
                if (running > 0) out = out (out ? " " : "") "⏳" running
                if (out != "") printf " %s ", out
            }
        '
)

printf '%s' "$summary"
