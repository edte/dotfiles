#!/bin/bash

# 切换window，不区分session
# Optional args: switch_window.sh [client_tty] [pane_id] [window_id] [term_app]

rm -f /tmp/rime_tmux_pending_l

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREVIEW_SCRIPT="$CURRENT_DIR/preview_pane.sh"
UPDATE_HISTORY_SCRIPT="$CURRENT_DIR/update_history.sh"
SYNC_RIME_CTX_SCRIPT="$CURRENT_DIR/sync_rime_ctx.sh"

target_client="${1:-}"
target_pane="${2:-}"
current_window_id="${3:-}"
target_app="${4:-}"

disp_args=()
[ -n "$target_pane" ] && disp_args=(-t "$target_pane")
client_args=()
[ -n "$target_client" ] && client_args=(-c "$target_client")

current_pane_id="$target_pane"
client_pid=""
client_created=""
client_termname=""
if [ -z "$current_window_id" ] || [ -z "$current_pane_id" ] || [ -z "$target_app" ]; then
    IFS='|' read -r disp_wid disp_pid client_pid client_created client_termname < <(
        tmux display-message -p "${disp_args[@]}" '#{window_id}|#{pane_id}|#{client_pid}|#{client_created}|#{client_termname}'
    )
    [ -n "$current_window_id" ] || current_window_id="$disp_wid"
    [ -n "$current_pane_id" ] || current_pane_id="$disp_pid"
fi

FZF_BIN="/opt/homebrew/bin/fzf"
[ -x "$FZF_BIN" ] || FZF_BIN="$(command -v fzf || true)"
[ -n "$FZF_BIN" ] || exit 1

switched=0
ctx_file=""
popup_file=""
orig_ctx=""
if [ -z "$target_app" ] && [ -n "$client_termname" ]; then
    case "$client_termname" in
        *[Kk][Ii][Tt][Tt][Yy]*) target_app="kitty" ;;
    esac
fi
if [ -z "$target_app" ] && [ -n "$client_pid" ] && [ -n "$client_created" ] && [ -f "/tmp/rime_client_app_cache" ]; then
    c_key="${client_pid}:${client_created}"
    while IFS='|' read -r k v; do
        if [ "$k" = "$c_key" ] && [ -n "$v" ] && [ "$v" != "none" ]; then
            target_app="$v"
            break
        fi
    done < /tmp/rime_client_app_cache
fi
if [ -z "$target_app" ] && [ -n "$current_pane_id" ] && [ -f "/tmp/rime_term_ctx_kitty" ]; then
    case "$(cat /tmp/rime_term_ctx_kitty 2>/dev/null || true)" in
        "${current_pane_id}:"*) target_app="kitty" ;;
    esac
fi
if [ -n "$target_app" ] && [ -n "$current_pane_id" ]; then
    popup_file="/tmp/rime_term_popup_${target_app}"
    if [ -f "$popup_file" ]; then
        IFS='|' read -r _ old_popup_pid < "$popup_file" 2>/dev/null || true
        if [ -n "$old_popup_pid" ] && [[ "$old_popup_pid" =~ ^[0-9]+$ ]] && kill -0 "$old_popup_pid" 2>/dev/null; then
            exit 0
        fi
    fi
fi

tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/tmux-sw-XXXXXX")
list_file="$tmp_dir/list"
sel_file="$tmp_dir/sel"
stale_file="$tmp_dir/stale"
agy_file="$tmp_dir/agy"
wins_file="$tmp_dir/wins"

if [ -n "$target_app" ] && [ -n "$current_pane_id" ]; then
    ctx_file="/tmp/rime_term_ctx_${target_app}"
    cand_ctx=$(cat "$ctx_file" 2>/dev/null || true)
    case "$cand_ctx" in
        "${current_pane_id}:popup") orig_ctx="" ;;
        "${current_pane_id}:"*)     orig_ctx="$cand_ctx" ;;
        *)                          orig_ctx="" ;;
    esac
    p_tmp="${popup_file}.tmp.$$"
    printf '%s|%s\n' "$current_pane_id" "$$" > "$p_tmp" && mv -f "$p_tmp" "$popup_file"
    ctx_tmp="${ctx_file}.tmp.$$"
    printf '%s\n' "${current_pane_id}:popup" > "$ctx_tmp" && mv -f "$ctx_tmp" "$ctx_file"
elif [ -x "$SYNC_RIME_CTX_SCRIPT" ]; then
    "$SYNC_RIME_CTX_SCRIPT" --from-pane "$current_pane_id" --mode popup --popup-pid "$$" >/dev/null 2>&1 &
fi

cleanup() {
    rm -rf "$tmp_dir"
    if [ -n "$popup_file" ]; then
        local p_pane p_pid
        IFS='|' read -r p_pane p_pid < "$popup_file" 2>/dev/null || true
        [ "$p_pid" = "$$" ] && rm -f "$popup_file" 2>/dev/null || true
    else
        local pf p_pane p_pid
        for pf in /tmp/rime_term_popup_*; do
            [ -f "$pf" ] || continue
            IFS='|' read -r p_pane p_pid < "$pf" 2>/dev/null || true
            [ "$p_pid" = "$$" ] && rm -f "$pf" 2>/dev/null || true
        done
    fi
    if [ -n "$ctx_file" ] && [ "$switched" -eq 0 ] && [ -n "$orig_ctx" ]; then
        local t="${ctx_file}.tmp.$$"
        printf '%s\n' "$orig_ctx" > "$t" && mv -f "$t" "$ctx_file"
    elif [ -x "$SYNC_RIME_CTX_SCRIPT" ]; then
        "$SYNC_RIME_CTX_SCRIPT" >/dev/null 2>&1 &
    fi
}
trap cleanup EXIT

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/tmux-fzf"
stats_file="$state_dir/window_stats.tsv"
events_file="$state_dir/window_events.tsv"
now_ts=$(date +%s)

"$CURRENT_DIR/pane_cmd.sh" agy-windows > "$agy_file" &
pid_agy=$!
tmux list-windows -a -F "#{window_id}	#{session_name}:#{window_index}: #{window_name}	#{@agent_state}	#{@is_companion}	#{session_name}	#{window_name}	#{@agent_state_ts}" > "$wins_file" &
pid_wins=$!
wait "$pid_agy" "$pid_wins" 2>/dev/null || true
agy_windows=$(cat "$agy_file" 2>/dev/null || true)

AGY_LIST="$agy_windows" NOW_TS="$now_ts" CUR_WID="$current_window_id" \
STATS_FILE="$stats_file" EVENTS_FILE="$events_file" STALE_FILE="$stale_file" \
    awk -F '\t' '
        function fmt_dur(sec) {
            if (sec < 0) sec = 0
            if (sec < 60) return sec "s"
            if (sec < 3600) return int(sec / 60) "m"
            if (sec < 86400) return int(sec / 3600) "h"
            return int(sec / 86400) "d"
        }
        BEGIN {
            now = ENVIRON["NOW_TS"] + 0
            cur_wid = ENVIRON["CUR_WID"]
            stale_file = ENVIRON["STALE_FILE"]
            events_file = ENVIRON["EVENTS_FILE"]
            stats_file = ENVIRON["STATS_FILE"]

            n = split(ENVIRON["AGY_LIST"], arr, "\n")
            for (i = 1; i <= n; i++) {
                if (arr[i] != "") has_agy[arr[i]] = 1
            }

            if ((getline < events_file) > 0) {
                close(events_file)
                while ((getline < events_file) > 0) {
                    t = $1
                    ts_ev = $2 + 0
                    age = now - ts_ev
                    if (age <= 3600) w = 16
                    else if (age <= 86400) w = 8
                    else if (age <= 604800) w = 4
                    else if (age <= 2592000) w = 2
                    else w = 1
                    score[t] += w
                    if (ts_ev > last[t]) last[t] = ts_ev
                    count[t] += 1
                }
                close(events_file)
            } else if ((getline < stats_file) >= 0) {
                close(stats_file)
                while ((getline < stats_file) > 0) {
                    last[$1] = $2 + 0
                    count[$1] = $3 + 0
                    score[$1] = count[$1]
                }
                close(stats_file)
            }
        }
        {
            wid = $1
            display = $2
            raw_state = $3
            is_comp = $4
            sess = $5
            wname = $6
            ts = $7 + 0

            target = display
            sub(/: .*/, "", target)

            if (raw_state != "" && !has_agy[target]) {
                print target > stale_file
            }

            if (wid == cur_wid || is_comp == "1" || wname == (sess "-shell")) next

            state = ""
            if (has_agy[target]) {
                state = (raw_state == "") ? "idle" : raw_state
            }

            if (state == "waiting") {
                prio = 4; icon = "⚠️"; lbl_color = "\033[1;33m"
            } else if (state == "done") {
                prio = 3; icon = "✅"; lbl_color = "\033[1;32m"
            } else if (state == "error") {
                prio = 3; icon = "❌"; lbl_color = "\033[1;31m"
            } else if (state == "running") {
                prio = 2; icon = "⏳"; lbl_color = "\033[1;36m"
            } else if (state == "idle") {
                prio = 1; icon = "✅"; lbl_color = ""
            } else {
                prio = 0; icon = "  "; lbl_color = ""
            }

            label = (sess == wname) ? sess : sess ": " wname
            dur = ""
            if ((state == "waiting" || state == "done" || state == "error" || state == "running") && ts > 0) {
                dur = sprintf("\033[2m%-3s\033[0m ", fmt_dur(now - ts))
            }

            if (lbl_color != "") {
                colored = sprintf("%s %s%s%s\033[0m", icon, dur, lbl_color, label)
            } else {
                colored = sprintf("%s %s%s", icon, dur, label)
            }

            printf "%d\t%012d\t%012d\t%012d\t%s\t%s\t%s\t%s\n", prio, score[target] + 0, last[target] + 0, count[target] + 0, display, wid, target, colored
        }
    ' < "$wins_file" |
    sort -t $'\t' -k1,1nr -k2,2nr -k3,3nr -k4,4nr -k5,5 |
    cut -f6- > "$list_file"

# 后台顺手清理已退出 agy 的残留 @agent_state，不阻塞弹窗
if [ -s "$stale_file" ]; then
    stale_list=$(cat "$stale_file")
    (
        while IFS= read -r win; do
            [ -n "$win" ] || continue
            tmux set-option -wu -t "$win" @agent_state \; set-option -wu -t "$win" @agent_state_ts 2>/dev/null || true
        done <<< "$stale_list"
    ) >/dev/null 2>&1 &
fi

[ -s "$list_file" ] || exit 0

# 直接调用 tmux display-popup + fzf，跳过 fzf-tmux 外壳脚本和二次 run-shell 开销
popup_cmd=$(printf '%q --border --no-height --no-tmux --bind=ctrl-z:ignore --ansi --exact --no-sort --delimiter=%q --with-nth=3.. --color %q --preview %q --preview-window=:follow < %q > %q' \
    "$FZF_BIN" \
    '\t' \
    "preview-bg:#222436,gutter:#222436,preview-border:#565f89,separator:#565f89,scrollbar:#7aa2f7,hl:#FF4500,hl+:#FF4500,fg+:#FF9E64,bg+:#292e42,pointer:#FF9E64" \
    "bash '$PREVIEW_SCRIPT' {1}" \
    "$list_file" \
    "$sel_file")

tmux display-popup "${client_args[@]}" -B -E -d "$HOME" -w 90% -h 90% "$popup_cmd" >/dev/null 2>&1 || true

[ -s "$sel_file" ] || exit 0
select_window=$(cat "$sel_file")
[ -n "$select_window" ] || exit 0

target_wid=$(printf '%s\n' "$select_window" | cut -f1)
target=$(printf '%s\n' "$select_window" | cut -f2)
[ -n "$target_wid" ] || exit 0

tmux switch-client "${client_args[@]}" -t "$target_wid"
switched=1

# 切进该 window 后，如果是 done/error，清回 idle
target_state=$(tmux display-message -p -t "$target_wid" '#{@agent_state}' 2>/dev/null || true)
if [ "$target_state" = "done" ] || [ "$target_state" = "error" ]; then
    tmux set-option -w -t "$target_wid" @agent_state idle \
        \; set-option -w -t "$target_wid" @agent_state_ts "$(date +%s)" \
        \; refresh-client -S 2>/dev/null || true
fi

if [ "$current_window_id" = "$target_wid" ]; then
    exit 0
fi

tmux set-option -g @last_window_id "$current_window_id"
bash "$UPDATE_HISTORY_SCRIPT" "$target" >/dev/null 2>&1 &
