#!/bin/bash

# tmux-resurrect post-save-all hook.
# Saves active agy/codex/nvim pane restore metadata and custom window state
# (@agent_state, @agent_state_ts, @is_companion) to <resurrect_dir>/agent_state.tsv.

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SAVE_CMD_SCRIPT="$CURRENT_DIR/resurrect_save_cmd.sh"
AGENT_LIB="$CURRENT_DIR/resurrect_agent_lib.py"
LOG_FILE="${TMUX_RESURRECT_LOG_FILE:-/tmp/tmux-resurrect-agent.log}"

log() {
    printf '[%s] [save] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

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

resurrect_dir=$(resolve_resurrect_dir)
mkdir -p "$resurrect_dir" 2>/dev/null || exit 0
state_file="$resurrect_dir/agent_state.tsv"

tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/tmux-resurrect-save-XXXXXX") || exit 0
cleanup() {
    rm -rf "$tmp_dir"
}
trap cleanup EXIT

panes_file="$tmp_dir/panes"
windows_file="$tmp_dir/windows"
resolved_file="$tmp_dir/resolved"
out_file="$tmp_dir/state.tsv"

# Keep pane_current_path last so printable '|' delimiter never collides with earlier fields.
tmux list-panes -a -F "#{session_grouped}|#{session_name}|#{window_index}|#{pane_index}|#{pane_pid}|#{@agent_conv_id}|#{pane_current_path}" > "$panes_file" 2>/dev/null || exit 0
tmux list-windows -a -F "#{session_grouped}|#{session_name}|#{window_index}|#{@agent_state}|#{@agent_state_ts}|#{@is_companion}" > "$windows_file" 2>/dev/null || true

[ -s "$panes_file" ] || exit 0

pids=()
while IFS='|' read -r grouped _sess _win _pane pid _rest; do
    [ "$grouped" = "1" ] && continue
    [ -n "$pid" ] && pids+=("$pid")
done < "$panes_file"

if [ ${#pids[@]} -gt 0 ]; then
    "$SAVE_CMD_SCRIPT" --resolve-pids "${pids[@]}" > "$resolved_file" 2>/dev/null || : > "$resolved_file"
else
    : > "$resolved_file"
fi

counts=$(python3 -B "$AGENT_LIB" save-snapshot "$panes_file" "$windows_file" "$resolved_file" "$out_file" 2>/dev/null || true)
if [ -f "$out_file" ]; then
    cp -f "$out_file" "${state_file}.tmp.$$" && mv -f "${state_file}.tmp.$$" "$state_file"
    IFS=$'\x1f' read -r saved_panes saved_windows < <(printf '%s\n' "$counts" | tr '\t' '\037')
    log "saved panes=${saved_panes:-0} windows=${saved_windows:-0} file=${state_file}"
else
    log "ERROR failed to build snapshot file=${state_file}"
fi
