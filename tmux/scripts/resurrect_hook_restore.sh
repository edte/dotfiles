#!/bin/bash

# tmux-resurrect post-restore-all hook.
# 1. Restores custom window options (@is_companion, @agent_state, @agent_state_ts).
# 2. Restores agy / codex / nvim panes asynchronously after each pane's lig + shell
#    is ready, avoiding send-keys races during shell initialization.

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SAVE_CMD_SCRIPT="$CURRENT_DIR/resurrect_save_cmd.sh"
LOG_FILE="${TMUX_RESURRECT_LOG_FILE:-/tmp/tmux-resurrect-agent.log}"
READY_MAX_WAIT_STEPS="${TMUX_RESURRECT_READY_MAX_STEPS:-40}"
READY_POLL_INTERVAL="${TMUX_RESURRECT_READY_POLL_INTERVAL:-0.25}"

log() {
    printf '[%s] [restore] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

# Bound log size so /tmp never grows unbounded.
if [ -f "$LOG_FILE" ] && [ "$(wc -c < "$LOG_FILE" 2>/dev/null || echo 0)" -gt 65536 ]; then
    tail -n 200 "$LOG_FILE" > "${LOG_FILE}.tmp.$$" 2>/dev/null && mv -f "${LOG_FILE}.tmp.$$" "$LOG_FILE" || true
fi

resolve_resurrect_dir() {
    if [ -n "${TMUX_RESURRECT_DIR:-}" ]; then
        printf '%s\n' "$TMUX_RESURRECT_DIR"
        return 0
    fi
    local opt_dir
    opt_dir=$(tmux show-option -gqv @resurrect-dir 2>/dev/null || true)
    if [ -n "$opt_dir" ]; then
        opt_dir="${opt_dir/#\~/$HOME}"
        printf '%s\n' "$opt_dir"
    elif [ -d "$HOME/.tmux/resurrect" ]; then
        printf '%s\n' "$HOME/.tmux/resurrect"
    else
        printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/tmux/resurrect"
    fi
}

is_existing_pane() {
    local sess="$1" win="$2" pane="$3"
    local existing="${TMUX_RESURRECT_EXISTING_PANES:-}"
    [ -n "$existing" ] || return 1
    local d=$'\t'
    [[ "$existing" == *"${d}${sess}:${win}:${pane}${d}"* ]]
}

is_idle_shell_ucomm() {
    case "${1:-}" in
        zsh|-zsh|bash|-bash|sh|-sh|fish|-fish|csh|-csh|tcsh|-tcsh|ksh|-ksh|dash|-dash)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

is_busy_non_lig_ucomm() {
    local u="${1:-}"
    [ -n "$u" ] || return 1
    [ "$u" = "lig" ] && return 1
    ! is_idle_shell_ucomm "$u"
}

resolve_pane_ucomm() {
    local pid="$1"
    local _p _fg u _a
    IFS=$'\x1f' read -r _p _fg u _a < <(
        "$SAVE_CMD_SCRIPT" --resolve-pids "$pid" 2>/dev/null | tr '\t' '\037'
    )
    printf '%s' "$u"
}

restore_one_pane() {
    local sess="$1" win="$2" pane="$3" kind="$4" conv_id="$5" restore_cmd="$6"
    local target="=${sess}:${win}.${pane}"
    local pane_id pane_pid pane_cmd ucomm
    local step=0 ready=0 screen

    while [ "$step" -lt "$READY_MAX_WAIT_STEPS" ]; do
        IFS='|' read -r pane_id pane_pid pane_cmd < <(
            tmux display-message -p -t "$target" '#{pane_id}|#{pane_pid}|#{pane_current_command}' 2>/dev/null || true
        )
        if [ -z "$pane_id" ] || [ -z "$pane_pid" ]; then
            log "SKIP missing pane target=${sess}:${win}.${pane}"
            return 0
        fi

        ucomm=$(resolve_pane_ucomm "$pane_pid")

        # If a non-shell, non-lig command is already running in this pane, do not interfere.
        if is_busy_non_lig_ucomm "$ucomm"; then
            log "SKIP busy pane target=${sess}:${win}.${pane} ucomm=${ucomm}"
            return 0
        fi

        if is_idle_shell_ucomm "$ucomm"; then
            # Require prompt output on screen to ensure zsh/lig finished startup (avoids pre-exec lig window).
            screen=$(tmux capture-pane -p -t "$pane_id" 2>/dev/null | tr -d '[:space:]' || true)
            if [ -n "$screen" ]; then
                sleep 0.15
                ucomm=$(resolve_pane_ucomm "$pane_pid")
                if is_idle_shell_ucomm "$ucomm"; then
                    ready=1
                    break
                fi
                if is_busy_non_lig_ucomm "$ucomm"; then
                    log "SKIP became busy target=${sess}:${win}.${pane} ucomm=${ucomm}"
                    return 0
                fi
            fi
        fi

        step=$((step + 1))
        sleep "$READY_POLL_INTERVAL"
    done

    if [ "$ready" -ne 1 ]; then
        IFS='|' read -r pane_id pane_pid _ < <(
            tmux display-message -p -t "$target" '#{pane_id}|#{pane_pid}|#{pane_current_command}' 2>/dev/null || true
        )
        [ -n "$pane_id" ] && [ -n "$pane_pid" ] || return 0
        ucomm=$(resolve_pane_ucomm "$pane_pid")
        if ! is_idle_shell_ucomm "$ucomm"; then
            log "SKIP timeout non-idle target=${sess}:${win}.${pane} ucomm=${ucomm}"
            return 0
        fi
        log "WARN prompt timeout fallback target=${sess}:${win}.${pane} ucomm=${ucomm}"
    fi

    if [ "$kind" = "agy" ] && [ -n "$conv_id" ]; then
        tmux set-option -pq -t "$pane_id" @agent_conv_id "$conv_id" 2>/dev/null || true
    fi

    tmux send-keys -l -t "$pane_id" "$restore_cmd" 2>/dev/null || return 0
    tmux send-keys -t "$pane_id" C-m 2>/dev/null || return 0
    log "OK launched target=${sess}:${win}.${pane} kind=${kind} conv_id=${conv_id:-none} cmd=${restore_cmd}"
}

resurrect_dir=$(resolve_resurrect_dir)
state_file="$resurrect_dir/agent_state.tsv"
[ -f "$state_file" ] || exit 0

restored_win_count=0
scheduled_pane_count=0
restored_agy_wins="|"
now_ts=$(date +%s)

# Pre-scan newly created agy panes so window @agent_state is only restored for windows
# whose agy pane is actually being restored (strictly idempotent on incremental restore).
while IFS=$'\x1f' read -r line_type sess win pane kind _conv _cmd; do
    [ "$line_type" = "pane" ] || continue
    [ "$kind" = "agy" ] || continue
    if ! is_existing_pane "$sess" "$win" "$pane"; then
        restored_agy_wins="${restored_agy_wins}${sess}:${win}|"
    fi
done < <(tr '\t' '\037' < "$state_file")

# Pass 1: restore window metadata synchronously so status bar & switch_window see it immediately.
while IFS=$'\x1f' read -r line_type sess win a_state a_ts is_comp; do
    [ "$line_type" = "window" ] || continue
    target_win="=${sess}:${win}"
    tmux list-panes -t "$target_win" -F "#{pane_index}" >/dev/null 2>&1 || continue

    if [ "$is_comp" = "1" ]; then
        tmux set-option -w -t "$target_win" @is_companion 1 2>/dev/null || true
    fi

    if [ -n "$a_state" ]; then
        case "$restored_agy_wins" in
            *"|${sess}:${win}|"*)
                existing_state=$(tmux display-message -p -t "$target_win" '#{@agent_state}' 2>/dev/null || true)
                if [ -z "$existing_state" ]; then
                    case "$a_state" in
                        waiting|done|error)
                            tmux set-option -w -t "$target_win" @agent_state "$a_state" \
                                \; set-option -w -t "$target_win" @agent_state_ts "${a_ts:-$now_ts}" \
                                \; set-option -w -t "$target_win" @agent_state_restored 1 2>/dev/null || true
                            restored_win_count=$((restored_win_count + 1))
                            ;;
                        running)
                            tmux set-option -w -t "$target_win" @agent_state "idle" \
                                \; set-option -w -t "$target_win" @agent_state_ts "$now_ts" 2>/dev/null || true
                            restored_win_count=$((restored_win_count + 1))
                            ;;
                        idle)
                            tmux set-option -w -t "$target_win" @agent_state "idle" \
                                \; set-option -w -t "$target_win" @agent_state_ts "${a_ts:-$now_ts}" 2>/dev/null || true
                            restored_win_count=$((restored_win_count + 1))
                            ;;
                    esac
                fi
                ;;
        esac
    fi
done < <(tr '\t' '\037' < "$state_file")

[ "$restored_win_count" -gt 0 ] && tmux refresh-client -S 2>/dev/null || true

# Pass 2: schedule asynchronous process restoration for newly created agy/codex/nvim panes.
while IFS=$'\x1f' read -r line_type sess win pane kind conv_id restore_cmd; do
    [ "$line_type" = "pane" ] || continue
    [ -n "$restore_cmd" ] || continue
    if is_existing_pane "$sess" "$win" "$pane"; then
        log "SKIP existing pane target=${sess}:${win}.${pane} kind=${kind}"
        continue
    fi
    scheduled_pane_count=$((scheduled_pane_count + 1))
    if [ "${TMUX_RESURRECT_RESTORE_SYNC:-0}" = "1" ]; then
        restore_one_pane "$sess" "$win" "$pane" "$kind" "$conv_id" "$restore_cmd"
    else
        restore_one_pane "$sess" "$win" "$pane" "$kind" "$conv_id" "$restore_cmd" >/dev/null 2>&1 &
    fi
done < <(tr '\t' '\037' < "$state_file")

log "done windows=${restored_win_count} scheduled_panes=${scheduled_pane_count}"
