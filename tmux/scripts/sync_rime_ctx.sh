#!/bin/bash

# Sync active tmux pane context to per-terminal /tmp/rime_term_ctx_<app> for Rime lua/vim_mode.lua,
# and optionally toggle session status bar (off for vim/nvim, on otherwise) in the same pass.
# Format: "<pane_id>:<mode>" where mode is "agent" | "copy" | "popup" | "shell".
# Per-terminal files prevent a tmux agent in kitty from polluting WeTERM/Rex.
# Usage:
#   sync_rime_ctx.sh [--sync-status]                             # sync active client(s) per terminal app (coalesced)
#   sync_rime_ctx.sh --from-pane <id> [--mode agent|shell|popup] # only update terminal(s) whose active pane is <id>
#   sync_rime_ctx.sh --probe <app>                               # debounced short poll for in-pane command transitions

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PANE_CMD_SCRIPT="$CURRENT_DIR/pane_cmd.sh"
TMP_STATE_DIR="${RIME_TMP_DIR:-/tmp}"
APP_CACHE_FILE="${TMP_STATE_DIR}/rime_client_app_cache"
LOCK_DIR="${TMP_STATE_DIR}/rime_tmux_sync.lock"
DIRTY_FILE="${TMP_STATE_DIR}/rime_tmux_sync.dirty"

from_pane=""
force_mode=""
probe_app=""
sync_status=0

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
        --sync-status)
            sync_status=1
            shift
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
APP_CACHE_LOADED=0
APP_CACHE_DIRTY=0
RESOLVED_APP=""

load_app_cache() {
    [ "$APP_CACHE_LOADED" -eq 1 ] && return 0
    APP_CACHE_LOADED=1
    [ -f "$APP_CACHE_FILE" ] || return 0
    local c_key c_app
    while IFS='|' read -r c_key c_app; do
        [ -n "$c_key" ] && [ -n "$c_app" ] || continue
        case "$APP_CACHE" in
            *" ${c_key}="*) ;;
            *) APP_CACHE="${APP_CACHE}${c_key}=${c_app} " ;;
        esac
    done < "$APP_CACHE_FILE"
}

save_app_cache() {
    [ "$APP_CACHE_DIRTY" -eq 1 ] || return 0
    APP_CACHE_DIRTY=0
    local tmp="${APP_CACHE_FILE}.tmp.$$"
    local token key val count=0
    local entries=()
    for token in $APP_CACHE; do
        [ -n "$token" ] || continue
        entries+=("$token")
    done
    local total=${#entries[@]}
    local start=0
    if [ "$total" -gt 32 ]; then
        start=$((total - 32))
    fi
    {
        local i
        for ((i = start; i < total; i++)); do
            token="${entries[$i]}"
            key="${token%%=*}"
            val="${token#*=}"
            [ -n "$key" ] && [ -n "$val" ] && printf '%s|%s\n' "$key" "$val"
        done
    } > "$tmp" 2>/dev/null && mv -f "$tmp" "$APP_CACHE_FILE" 2>/dev/null || rm -f "$tmp" 2>/dev/null || true
}

resolve_term_app_cached() {
    local pid="$1" created="$2" termname="${3:-}"
    local key="${pid}:${created}" entry app lower_term
    RESOLVED_APP=""

    if [ -n "$termname" ]; then
        lower_term=$(printf '%s' "$termname" | tr '[:upper:]' '[:lower:]')
        case "$lower_term" in
            *kitty*)
                RESOLVED_APP="kitty"
                return 0
                ;;
        esac
    fi

    load_app_cache
    case "$APP_CACHE" in
        *" ${key}="*)
            entry="${APP_CACHE#* ${key}=}"
            app="${entry%% *}"
            [ "$app" = "none" ] && return 1
            RESOLVED_APP="$app"
            return 0
            ;;
    esac

    APP_CACHE_DIRTY=1
    if app=$(resolve_term_app "$pid"); then
        APP_CACHE="${APP_CACHE}${key}=${app} "
        RESOLVED_APP="$app"
        return 0
    fi
    APP_CACHE="${APP_CACHE}${key}=none "
    return 1
}

LAST_PANE_CMD=""
LIG_PIDS=()
LIG_CMDS=()
LIG_FGPIDS=()
RESOLVED_CMD=""
RESOLVED_FG_PID=""

lookup_lig_cmd() {
    local target_pid="$1" i total=${#LIG_PIDS[@]}
    RESOLVED_CMD=""
    RESOLVED_FG_PID=""
    for ((i = 0; i < total; i++)); do
        if [ "${LIG_PIDS[$i]}" = "$target_pid" ]; then
            RESOLVED_CMD="${LIG_CMDS[$i]}"
            RESOLVED_FG_PID="${LIG_FGPIDS[$i]}"
            return 0
        fi
    done
    return 1
}

write_pane_ctx() {
    local app="$1" active_pane="$2" override_mode="${3:-}"
    local pane_in_mode="$4" pane_is_agent="$5" pane_agent_ts="$6" pane_pid="$7" pane_cmd="$8" fg_pid="${9:-}"
    local ctx_file="${TMP_STATE_DIR}/rime_term_ctx_${app}"
    local mode ctx cur tmp now_ts

    LAST_PANE_CMD="$pane_cmd"

    mode="shell"
    if [ "$override_mode" = "popup" ]; then
        mode="popup"
    elif [ "$pane_in_mode" = "1" ]; then
        mode="copy"
    elif [ "$override_mode" = "agent" ] || [ "$override_mode" = "shell" ]; then
        mode="$override_mode"
    else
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

read_clients_snapshot() {
    # Use printable '|' delimiter: tmux formats replace control chars (like \x1f or \t)
    # with '_' under Squirrel's minimal C-locale environment. Keep pane_current_command last.
    tmux list-clients -F "#{client_activity}|#{client_pid}|#{client_created}|#{client_termname}|#{session_id}|#{status}|#{pane_id}|#{pane_in_mode}|#{@pane_is_agent}|#{@pane_agent_ts}|#{pane_pid}|#{pane_current_command}" 2>/dev/null |
        sort -t'|' -rn -k1,1
}

snapshot_fingerprint() {
    # Ignore client_activity ($1) and session status ($6) so our own status toggle never re-triggers a second pass.
    awk -F'|' '{print $2 "|" $5 "|" $7 "|" $8 "|" $9 "|" $11 "|" $12}' <<< "$1"
}

sync_clients_from_snapshot() {
    local target_app="${1:-}" target_pane="${2:-}" override_mode="${3:-}" do_sync_status="${4:-0}" snapshot="${5:-}"
    local line seen_apps="" seen_sessions="" app
    local client_pid client_created client_termname session_id session_status
    local active_pane pane_in_mode pane_is_agent pane_agent_ts pane_pid pane_cmd
    local real_cmd fg_pid want_status
    local lines=() lig_pids=() seen_lig=" "
    LAST_PANE_CMD=""
    LIG_PIDS=()
    LIG_CMDS=()
    LIG_FGPIDS=()

    [ -n "$snapshot" ] || return 0

    while IFS= read -r line; do
        [ -n "$line" ] || continue
        lines+=("$line")
        IFS='|' read -r _ client_pid client_created client_termname session_id session_status active_pane pane_in_mode pane_is_agent pane_agent_ts pane_pid pane_cmd <<< "$line"
        [ -n "$client_pid" ] && [ -n "$active_pane" ] || continue
        if [ "$pane_cmd" = "lig" ] && [ -n "$pane_pid" ]; then
            local need_resolve=0
            if [ "$do_sync_status" = "1" ]; then
                need_resolve=1
            elif [ -z "$override_mode" ] && [ "$pane_in_mode" != "1" ]; then
                if [ -z "$target_pane" ] || [ "$active_pane" = "$target_pane" ]; then
                    need_resolve=1
                fi
            fi
            if [ "$need_resolve" -eq 1 ]; then
                case "$seen_lig" in
                    *" ${pane_pid} "*) ;;
                    *)
                        seen_lig="${seen_lig}${pane_pid} "
                        lig_pids+=("$pane_pid")
                        ;;
                esac
            fi
        fi
    done <<< "$snapshot"

    if [ ${#lig_pids[@]} -gt 0 ]; then
        local r_pid r_cmd r_fg
        while IFS='|' read -r r_pid r_cmd r_fg; do
            [ -n "$r_pid" ] || continue
            LIG_PIDS+=("$r_pid")
            LIG_CMDS+=("$r_cmd")
            LIG_FGPIDS+=("$r_fg")
        done < <("$PANE_CMD_SCRIPT" resolve-pids "${lig_pids[@]}" 2>/dev/null || true)
    fi

    for line in "${lines[@]}"; do
        IFS='|' read -r _ client_pid client_created client_termname session_id session_status active_pane pane_in_mode pane_is_agent pane_agent_ts pane_pid pane_cmd <<< "$line"
        [ -n "$client_pid" ] && [ -n "$active_pane" ] || continue

        real_cmd="$pane_cmd"
        fg_pid=""
        if [ "$pane_cmd" = "lig" ] && [ -n "$pane_pid" ] && lookup_lig_cmd "$pane_pid"; then
            real_cmd="$RESOLVED_CMD"
            fg_pid="$RESOLVED_FG_PID"
        fi

        if [ "$do_sync_status" = "1" ] && [ -n "$session_id" ]; then
            case " $seen_sessions " in
                *" $session_id "*) ;;
                *)
                    seen_sessions="$seen_sessions $session_id"
                    case "$real_cmd" in
                        vim|nvim) want_status="off" ;;
                        *)        want_status="on" ;;
                    esac
                    case "$session_status" in
                        0|off) cur_status="off" ;;
                        1|on)  cur_status="on" ;;
                        *)     cur_status="$session_status" ;;
                    esac
                    if [ "$cur_status" != "$want_status" ]; then
                        tmux set-option -t "$session_id" status "$want_status" 2>/dev/null || true
                    fi
                    ;;
            esac
        fi

        resolve_term_app_cached "$client_pid" "$client_created" "$client_termname" || continue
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
            "$pane_in_mode" "$pane_is_agent" "$pane_agent_ts" "$pane_pid" "$real_cmd" "$fg_pid"
        if [ -n "$target_app" ] && [ "$do_sync_status" != "1" ]; then
            break
        fi
    done

    save_app_cache
}

sync_clients() {
    local target_app="${1:-}" target_pane="${2:-}" override_mode="${3:-}" do_sync_status="${4:-0}"
    local snap
    snap=$(read_clients_snapshot)
    sync_clients_from_snapshot "$target_app" "$target_pane" "$override_mode" "$do_sync_status" "$snap"
}

acquire_hook_lock() {
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        return 0
    fi
    local mtime now_ts
    mtime=$(stat -f %m "$LOCK_DIR" 2>/dev/null || echo 0)
    now_ts=$(date +%s)
    if [ "$mtime" -gt 0 ] && [ $((now_ts - mtime)) -ge 3 ]; then
        rmdir "$LOCK_DIR" 2>/dev/null || rm -rf "$LOCK_DIR" 2>/dev/null || true
        mkdir "$LOCK_DIR" 2>/dev/null && return 0
    fi
    return 1
}

run_coalesced_hook() {
    local want_status="$1"
    if ! acquire_hook_lock; then
        if [ "$want_status" = "1" ]; then
            printf '1\n' > "${DIRTY_FILE}.tmp.$$" 2>/dev/null && mv -f "${DIRTY_FILE}.tmp.$$" "$DIRTY_FILE" 2>/dev/null || true
        elif [ ! -f "$DIRTY_FILE" ]; then
            printf '0\n' > "${DIRTY_FILE}.tmp.$$" 2>/dev/null && mv -f "${DIRTY_FILE}.tmp.$$" "$DIRTY_FILE" 2>/dev/null || true
        fi
        return 0
    fi
    trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

    local last_fp="" did_status=0 snap fp dirty_flag next_status="$want_status" rounds=0
    while [ "$rounds" -lt 4 ]; do
        rm -f "$DIRTY_FILE" 2>/dev/null || true
        snap=$(read_clients_snapshot)
        fp=$(snapshot_fingerprint "$snap")
        if [ "$rounds" -eq 0 ] || [ "$fp" != "$last_fp" ] || { [ "$next_status" = "1" ] && [ "$did_status" = "0" ]; }; then
            sync_clients_from_snapshot "" "" "" "$next_status" "$snap"
            last_fp="$fp"
            [ "$next_status" = "1" ] && did_status=1
        fi
        [ -f "$DIRTY_FILE" ] || break
        dirty_flag=$(cat "$DIRTY_FILE" 2>/dev/null || echo 0)
        [ "$dirty_flag" = "1" ] && next_status=1
        rounds=$((rounds + 1))
    done
}

if [ -n "$probe_app" ]; then
    pid_file="${TMP_STATE_DIR}/rime_term_probe_${probe_app}.pid"
    if [ -f "$pid_file" ]; then
        old_pid=$(cat "$pid_file" 2>/dev/null || true)
        if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ]; then
            kill "$old_pid" 2>/dev/null || true
        fi
    fi
    printf '%s\n' "$$" > "$pid_file"
    trap 'cur=$(cat "$pid_file" 2>/dev/null || true); [ "$cur" = "$$" ] && rm -f "$pid_file"' EXIT

    ctx_file="${TMP_STATE_DIR}/rime_term_ctx_${probe_app}"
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
        sync_clients "$probe_app" "" "" 0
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

if [ -z "$from_pane" ] && [ -z "$force_mode" ]; then
    run_coalesced_hook "$sync_status"
else
    sync_clients "" "$from_pane" "$force_mode" "$sync_status"
fi
