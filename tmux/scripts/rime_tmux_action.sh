#!/bin/bash

# Trigger tmux root-table shortcuts (Ctrl+Y/H/L/G) directly on the target terminal app's active client/pane.
# Used by Rime lua/vim_mode.lua to bypass kitty's macOS IME state machine (which can swallow
# Ctrl+H/L after clearing a composing preedit).
# Usage: rime_tmux_action.sh <kitty|cmux|weterm> <y|h|l|g>

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"

LOG_FILE="/tmp/rime_tmux_action.log"
log() {
    printf '[%s] [pid=%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$$" "$*" >> "$LOG_FILE"
}

# Keep debug log bounded so /tmp never grows unbounded.
if [ -f "$LOG_FILE" ] && [ "$(wc -c < "$LOG_FILE" 2>/dev/null || echo 0)" -gt 65536 ]; then
    tail -n 200 "$LOG_FILE" > "${LOG_FILE}.tmp.$$" 2>/dev/null && mv -f "${LOG_FILE}.tmp.$$" "$LOG_FILE" || true
fi

target_app="${1:-}"
action="${2:-}"
mode_flag="${3:-}"
fallback_token="${4:-}"
if [ -z "$target_app" ] || [ -z "$action" ]; then
    log "ERROR missing args app=${target_app} action=${action}"
    exit 0
fi

# Fallback mode: wait briefly to see if kitty delivered the key natively to tmux bind-key -n.
# If the pending marker was already removed or overwritten, tmux handled it -> exit without double-firing.
if [ "$mode_flag" = "--fallback" ]; then
    pending_file="/tmp/rime_tmux_pending_${action}"
    sleep 0.12
    if [ ! -f "$pending_file" ]; then
        exit 0
    fi
    cur_token=$(cat "$pending_file" 2>/dev/null || true)
    if [ -n "$fallback_token" ] && [ "$cur_token" != "$fallback_token" ]; then
        exit 0
    fi
    rm -f "$pending_file"
fi

resolve_term_app_cached() {
    local pid="$1" created="${2:-}"
    if [ -n "$created" ] && [ -f "/tmp/rime_client_app_cache" ]; then
        local c_key="${pid}:${created}" k v
        while IFS='|' read -r k v; do
            if [ "$k" = "$c_key" ]; then
                [ "$v" = "none" ] && return 1
                printf '%s' "$v"
                return 0
            fi
        done < /tmp/rime_client_app_cache
    fi
    resolve_term_app "$pid"
}

resolve_term_app() {
    local pid="$1" ppid comm lower depth=0
    while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$depth" -lt 12 ]; do
        read -r ppid comm <<< "$(ps -o ppid=,comm= -p "$pid" 2>/dev/null || true)"
        [ -n "$comm" ] || break
        lower=$(printf '%s' "$comm" | tr '[:upper:]' '[:lower:]')
        case "$lower" in
            *kitty*)  printf 'kitty'; return 0 ;;
            *cmux*)   printf 'cmux'; return 0 ;;
            *weterm*) printf 'weterm'; return 0 ;;
        esac
        [ -n "$ppid" ] && [ "$ppid" != "$pid" ] || break
        pid="$ppid"
        depth=$((depth + 1))
    done
    return 1
}

clients_out=$(tmux list-clients -F "#{client_activity} #{client_pid} #{client_created} #{client_tty} #{pane_id} #{window_id}" 2>&1)
clients_rc=$?
if [ "$clients_rc" -ne 0 ] || [ -z "$clients_out" ]; then
    log "ERROR list-clients rc=${clients_rc} out=${clients_out}"
    exit 0
fi

active_pane=""
active_client=""
active_window=""
ctx_file="/tmp/rime_term_ctx_${target_app}"
ctx_pane=""
if [ -f "$ctx_file" ]; then
    ctx_val=$(cat "$ctx_file" 2>/dev/null || true)
    ctx_pane="${ctx_val%%:*}"
fi

line_count=$(printf '%s\n' "$clients_out" | wc -l | tr -d ' ')
if [ "$line_count" -eq 1 ]; then
    read -r _ client_pid client_created client_tty pane_id win_id <<< "$clients_out"
    if [ -n "$ctx_pane" ] && [ "$pane_id" = "$ctx_pane" ]; then
        active_pane="$pane_id"
        active_client="$client_tty"
        active_window="$win_id"
    elif [ "$(resolve_term_app_cached "$client_pid" "$client_created" || true)" = "$target_app" ]; then
        active_pane="$pane_id"
        active_client="$client_tty"
        active_window="$win_id"
    fi
else
    while read -r _ client_pid client_created client_tty pane_id win_id; do
        [ -n "$client_pid" ] && [ -n "$pane_id" ] || continue
        app=$(resolve_term_app_cached "$client_pid" "$client_created" || true)
        if [ "$app" = "$target_app" ]; then
            active_pane="$pane_id"
            active_client="$client_tty"
            active_window="$win_id"
            break
        fi
    done < <(printf '%s\n' "$clients_out" | sort -rn -k1,1)
fi

if [ -z "$active_pane" ]; then
    log "ERROR no client matched app=${target_app} clients=$(printf '%s' "$clients_out" | tr '\n' ';')"
    exit 0
fi

case "$action" in
    y)
        out=$(tmux copy-mode -t "$active_pane" 2>&1)
        rc=$?
        if [ "$rc" -ne 0 ]; then
            log "ERROR action=y client=${active_client} pane=${active_pane} rc=${rc} out=${out}"
        fi
        ctx_file="/tmp/rime_term_ctx_${target_app}"
        tmp="${ctx_file}.tmp.$$"
        printf '%s\n' "${active_pane}:copy" > "$tmp" && mv -f "$tmp" "$ctx_file"
        ;;
    h)
        out=$("$HOME/dotfiles/tmux/scripts/last_window.sh" "$active_client" "$active_pane" 2>&1)
        rc=$?
        if [ "$rc" -ne 0 ] || [ -n "$out" ]; then
            log "ERROR action=h client=${active_client} pane=${active_pane} rc=${rc} out=${out}"
        fi
        ;;
    l)
        out=$("$HOME/dotfiles/tmux/scripts/switch_window.sh" "$active_client" "$active_pane" "$active_window" "$target_app" 2>&1)
        rc=$?
        if [ "$rc" -ne 0 ] || [ -n "$out" ]; then
            log "ERROR action=l client=${active_client} pane=${active_pane} rc=${rc} out=${out}"
        fi
        ;;
    g)
        out=$(tmux run-shell -t "$active_pane" -b "$HOME/dotfiles/tmux/scripts/toggle_shell.sh" 2>&1)
        rc=$?
        if [ "$rc" -ne 0 ]; then
            log "ERROR action=g client=${active_client} pane=${active_pane} rc=${rc} out=${out}"
        fi
        ;;
esac
