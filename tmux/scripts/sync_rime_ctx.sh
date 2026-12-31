#!/bin/bash

# Sync active tmux pane context to per-terminal /tmp/rime_term_ctx_<app> for Rime lua/vim_mode.lua.
# Format: "<pane_id>:<mode>" where mode is "agent" | "copy" | "popup" | "shell".
# Per-terminal files prevent a tmux agent in kitty from polluting WeTERM/Rex.
# Usage:
#   sync_rime_ctx.sh                                             # sync active client(s) per terminal app
#   sync_rime_ctx.sh --from-pane <id> [--mode agent|shell|popup] # only update terminal(s) whose active pane is <id>
#   sync_rime_ctx.sh --probe <app>                               # debounced short poll for in-pane command transitions

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PANE_CMD_SCRIPT="$CURRENT_DIR/pane_cmd.sh"

from_pane=""
force_mode=""
probe_app=""

while [ $# -gt 0 ]; do
    case "$1" in
        --from-pane)
            from_pane="${2:-}"
            shift 2
            ;;
        --mode)
            force_mode="${2:-}"
            shift 2
            ;;
        --probe)
            probe_app="${2:-}"
            shift 2
            ;;
        *)
            shift
            ;;
    esac
done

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

APP_CACHE=" "
RESOLVED_APP=""

resolve_term_app_cached() {
    local pid="$1" entry app
    RESOLVED_APP=""
    case "$APP_CACHE" in
        *" ${pid}="*)
            entry="${APP_CACHE#* ${pid}=}"
            app="${entry%% *}"
            [ "$app" = "none" ] && return 1
            RESOLVED_APP="$app"
            return 0
            ;;
    esac
    if app=$(resolve_term_app "$pid"); then
        APP_CACHE="${APP_CACHE}${pid}=${app} "
        RESOLVED_APP="$app"
        return 0
    fi
    APP_CACHE="${APP_CACHE}${pid}=none "
    return 1
}

LAST_PANE_CMD=""

write_pane_ctx() {
    local app="$1" active_pane="$2" override_mode="${3:-}"
    local pane_in_mode="$4" pane_is_agent="$5" pane_agent_ts="$6" pane_pid="$7" pane_cmd="$8"
    local ctx_file="/tmp/rime_term_ctx_${app}"
    local mode ctx cur tmp now_ts fg_pid=""

    LAST_PANE_CMD="$pane_cmd"

    mode="shell"
    if [ "$override_mode" = "popup" ]; then
        mode="popup"
    elif [ "$pane_in_mode" = "1" ]; then
        mode="copy"
    elif [ "$override_mode" = "agent" ] || [ "$override_mode" = "shell" ]; then
        mode="$override_mode"
    else
        if [ "$pane_cmd" = "lig" ] && [ -n "$pane_pid" ]; then
            IFS='|' read -r pane_cmd fg_pid < <("$PANE_CMD_SCRIPT" resolve "$pane_pid" "$pane_cmd" 2>/dev/null || printf '%s|\n' "$pane_cmd")
            LAST_PANE_CMD="$pane_cmd"
        fi
        case "$pane_cmd" in
            agy|codex|codex-*)
                mode="agent"
                ;;
            zsh|bash|sh|fish|vim|nvim)
                # Keep "agent" briefly right after zsh preexec launches agy/codex before exec updates pane_current_command.
                now_ts=$(date +%s)
                if [ "$pane_is_agent" = "1" ] && [[ "$pane_agent_ts" =~ ^[0-9]+$ ]] && [ $((now_ts - pane_agent_ts)) -ge 0 ] && [ $((now_ts - pane_agent_ts)) -le 2 ]; then
                    mode="agent"
                else
                    mode="shell"
                    if [ "$pane_is_agent" = "1" ]; then
                        tmux set-option -pq -t "$active_pane" @pane_is_agent 0 2>/dev/null || true
                        tmux set-option -pq -t "$active_pane" @pane_agent_ts 0 2>/dev/null || true
                    fi
                fi
                ;;
            *)
                if [ "$pane_is_agent" = "1" ]; then
                    mode="agent"
                elif [ "$pane_cmd" = "node" ]; then
                    if [ -n "$fg_pid" ]; then
                        if ps -o args= -p "$fg_pid" 2>/dev/null | grep -qE '(^|[/ ])codex($|[- .])'; then
                            mode="agent"
                        fi
                    elif [ -n "$pane_pid" ]; then
                        if ps -eo ppid=,args= 2>/dev/null | awk -v p="$pane_pid" '$1 == p && $0 ~ /(^|[\/ ])codex($|[- .])/ { found=1; exit } END { exit !found }'; then
                            mode="agent"
                        fi
                    fi
                fi
                ;;
        esac
    fi

    ctx="${active_pane}:${mode}"
    cur=""
    [ -f "$ctx_file" ] && IFS= read -r cur < "$ctx_file" || true
    if [ "$cur" = "$ctx" ]; then
        return 0
    fi

    tmp="${ctx_file}.tmp.$$"
    printf '%s\n' "$ctx" > "$tmp" && mv -f "$tmp" "$ctx_file"
}

sync_clients() {
    local target_app="${1:-}" target_pane="${2:-}" override_mode="${3:-}"
    local seen_apps="" app client_pid active_pane pane_in_mode pane_is_agent pane_agent_ts pane_pid pane_cmd
    LAST_PANE_CMD=""

    # Use printable '|' delimiter: tmux formats replace control chars (like \x1f or \t)
    # with '_' under Squirrel's minimal C-locale environment. Keep pane_current_command last.
    while IFS='|' read -r _ client_pid active_pane pane_in_mode pane_is_agent pane_agent_ts pane_pid pane_cmd; do
        [ -n "$client_pid" ] && [ -n "$active_pane" ] || continue
        resolve_term_app_cached "$client_pid" || continue
        app="$RESOLVED_APP"
        if [ -n "$target_app" ] && [ "$app" != "$target_app" ]; then
            continue
        fi
        case " $seen_apps " in
            *" $app "*) continue ;;
        esac
        seen_apps="$seen_apps $app"
        if [ -n "$target_pane" ] && [ "$active_pane" != "$target_pane" ]; then
            continue
        fi
        write_pane_ctx "$app" "$active_pane" "$override_mode" \
            "$pane_in_mode" "$pane_is_agent" "$pane_agent_ts" "$pane_pid" "$pane_cmd"
        if [ -n "$target_app" ]; then
            break
        fi
    done < <(
        tmux list-clients -F "#{client_activity}|#{client_pid}|#{pane_id}|#{pane_in_mode}|#{@pane_is_agent}|#{@pane_agent_ts}|#{pane_pid}|#{pane_current_command}" 2>/dev/null |
            sort -t'|' -rn -k1,1
    )
}

if [ -n "$probe_app" ]; then
    pid_file="/tmp/rime_term_probe_${probe_app}.pid"
    if [ -f "$pid_file" ]; then
        old_pid=$(cat "$pid_file" 2>/dev/null || true)
        if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ]; then
            kill "$old_pid" 2>/dev/null || true
        fi
    fi
    printf '%s\n' "$$" > "$pid_file"
    trap 'cur=$(cat "$pid_file" 2>/dev/null || true); [ "$cur" = "$$" ] && rm -f "$pid_file"' EXIT

    ctx_file="/tmp/rime_term_ctx_${probe_app}"
    before=""
    [ -f "$ctx_file" ] && IFS= read -r before < "$ctx_file" || true
    case "$before" in
        *:agent)
            # Exiting agy/codex in long-lived shells (without zsh precmd hook) can take 0.5-3.5s.
            # Keep blind gaps <=150ms through ~2s so ctx flips to :shell before the user types.
            delays="0.06 0.10 0.10 0.10 0.10 0.10 0.10 0.10 0.10 0.10 0.10 0.15 0.15 0.15 0.15 0.15 0.15 0.25 0.25 0.25 0.25 0.40 0.40 0.40"
            ;;
        *)
            delays="0.06 0.12 0.20 0.35 0.60"
            ;;
    esac
    for delay in $delays; do
        sleep "$delay"
        cur=""
        [ -f "$ctx_file" ] && IFS= read -r cur < "$ctx_file" || true
        case "$cur" in
            *:popup) exit 0 ;;
        esac
        if [ "$cur" != "$before" ]; then
            exit 0
        fi
        sync_clients "$probe_app" "" ""
        after=""
        [ -f "$ctx_file" ] && IFS= read -r after < "$ctx_file" || true
        if [ "$after" != "$before" ]; then
            exit 0
        fi
        if [ "$LAST_PANE_CMD" = "vim" ] || [ "$LAST_PANE_CMD" = "nvim" ]; then
            exit 0
        fi
    done
    exit 0
fi

sync_clients "" "$from_pane" "$force_mode"
