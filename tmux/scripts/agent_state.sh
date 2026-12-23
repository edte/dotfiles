#!/bin/bash

# Update tmux window @agent_state from agy lifecycle hooks.
# Usage: agent_state.sh <session_start|pre_invocation|stop|clear>

mode="${1:-}"

emit_ok() {
    if [ "$mode" = "stop" ]; then
        printf '{"decision":"allow"}\n'
    else
        printf '{}\n'
    fi
}

if [ -z "${TMUX_PANE:-}" ]; then
    emit_ok
    exit 0
fi

set_state() {
    tmux set-option -w -t "$TMUX_PANE" @agent_state "$1" 2>/dev/null || true
}

case "$mode" in
    session_start)
        set_state "idle"
        ;;
    pre_invocation)
        set_state "running"
        ;;
    stop)
        payload=$(cat 2>/dev/null || true)
        if printf '%s' "$payload" | grep -qE '"terminationReason"[[:space:]]*:[[:space:]]*"(ERROR|MAX_INVOCATIONS|MAX_FORCED_INVOCATIONS|MAX_TOKEN_BUDGET_EXCEEDED)"'; then
            set_state "error"
        elif printf '%s' "$payload" | grep -q '"terminationReason"[[:space:]]*:[[:space:]]*"USER_CANCELED"'; then
            set_state "idle"
        else
            pane_win=$(tmux display-message -p -t "$TMUX_PANE" '#{session_name}:#{window_index}' 2>/dev/null || true)
            if [ -n "$pane_win" ] && tmux list-clients -F '#{session_name}:#{window_index}' 2>/dev/null | grep -Fxq "$pane_win"; then
                set_state "idle"
            else
                set_state "done"
            fi
        fi
        ;;
    clear)
        current_state=$(tmux display-message -p -t "$TMUX_PANE" '#{@agent_state}' 2>/dev/null || true)
        if [ "$current_state" = "done" ] || [ "$current_state" = "error" ]; then
            set_state "idle"
        fi
        ;;
esac

emit_ok
