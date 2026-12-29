#!/bin/bash

# 切换window，不区分session

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

current_session=$(tmux display-message -p '#{session_name}')
current_window_index=$(tmux display-message -p '#{window_index}')
current_window_id=$(tmux display-message -p '#{window_id}')
current_window_name=$(tmux display-message -p '#{window_name}')
current_pane_id=$(tmux display-message -p '#{pane_id}')

TMUX_FZF_BIN="$(command -v fzf-tmux || true)"
if [ -z "$TMUX_FZF_BIN" ]; then
    for candidate in /opt/homebrew/bin/fzf-tmux /usr/local/bin/fzf-tmux; do
        if [ -x "$candidate" ]; then
            TMUX_FZF_BIN="$candidate"
            break
        fi
    done
fi
[ -n "$TMUX_FZF_BIN" ] || exit 1

PREVIEW_SCRIPT="$CURRENT_DIR/preview_pane.sh"
SORT_SCRIPT="$CURRENT_DIR/sort_windows.sh"
UPDATE_HISTORY_SCRIPT="$CURRENT_DIR/update_history.sh"
SYNC_RIME_CTX_SCRIPT="$CURRENT_DIR/sync_rime_ctx.sh"

agy_windows=$(tmux list-panes -a -F "#{session_name}:#{window_index}	#{pane_current_command}" | awk -F '\t' '$2 == "agy" { print $1 }' | sort -u)
all_windows=$(tmux list-windows -a -F "#{window_id}	#{session_name}:#{window_index}: #{window_name}	#{@agent_state}	#{@is_companion}	#{session_name}	#{window_name}	#{@agent_state_ts}")
wid_map=$(printf "%s\n" "$all_windows" | awk -F '\t' '{ print $1 "\t" $2 }')
ts_map=$(printf "%s\n" "$all_windows" | awk -F '\t' '{ print $2 "\t" $7 }')

windows=$(
    printf "%s\n" "$all_windows" |
        awk -F '\t' -v cur_wid="$current_window_id" '$1 != cur_wid && $4 != "1" && $6 != ($5 "-shell") { print $2 "\t" $3 }' |
        AGY_LIST="$agy_windows" awk -F '\t' '
            BEGIN {
                n = split(ENVIRON["AGY_LIST"], arr, "\n")
                for (i = 1; i <= n; i++) {
                    if (arr[i] != "") has_agy[arr[i]] = 1
                }
            }
            {
                display = $1
                state = $2
                key = display
                sub(/: .*/, "", key)
                if (has_agy[key]) {
                    if (state == "") state = "idle"
                    printf "%s\t%s\n", display, state
                } else {
                    printf "%s\t\n", display
                }
            }
        '
)

# 顺手清理已退出 agy 的残留 @agent_state
stale_windows=$(
    tmux list-windows -a -F "#{session_name}:#{window_index}	#{@agent_state}" |
        AGY_LIST="$agy_windows" awk -F '\t' '
            BEGIN {
                n = split(ENVIRON["AGY_LIST"], arr, "\n")
                for (i = 1; i <= n; i++) {
                    if (arr[i] != "") has_agy[arr[i]] = 1
                }
            }
            $2 != "" && !has_agy[$1] { print $1 }
        '
)
if [ -n "$stale_windows" ]; then
    while IFS= read -r win; do
        [ -n "$win" ] || continue
        tmux set-option -wu -t "$win" @agent_state \; set-option -wu -t "$win" @agent_state_ts 2>/dev/null || true
    done <<< "$stale_windows"
fi

[ -n "$windows" ] || exit 0

if [ -x "$SYNC_RIME_CTX_SCRIPT" ]; then
    "$SYNC_RIME_CTX_SCRIPT" --from-pane "$current_pane_id" --mode popup >/dev/null 2>&1 || true
    trap '"$SYNC_RIME_CTX_SCRIPT" >/dev/null 2>&1 || true' EXIT
fi

# $TMUX_FZF_BIN 是 fzf 可执行文件的路径，$TMUX_FZF_OPTIONS 和 $TMUX_FZF_PREVIEW_OPTIONS 是传递给 fzf 的选项。
# fzf 是一个命令行模糊查找器，用于在列表中选择一个项目。最后，用户选择的项目（窗口）存储在 target_origin 变量中。
now_ts=$(date +%s)
select_window=$(
    printf "%s\n" "$windows" |
        bash "$SORT_SCRIPT" |
        WID_MAP="$wid_map" TS_MAP="$ts_map" NOW_TS="$now_ts" awk -F '\t' '
            function fmt_dur(sec) {
                if (sec < 0) sec = 0
                if (sec < 60) return sec "s"
                if (sec < 3600) return int(sec / 60) "m"
                if (sec < 86400) return int(sec / 3600) "h"
                return int(sec / 86400) "d"
            }
            BEGIN {
                now = ENVIRON["NOW_TS"] + 0
                n = split(ENVIRON["WID_MAP"], arr, "\n")
                for (i = 1; i <= n; i++) {
                    idx = index(arr[i], "\t")
                    if (idx > 0) {
                        id = substr(arr[i], 1, idx - 1)
                        disp = substr(arr[i], idx + 1)
                        wid_by_disp[disp] = id
                    }
                }
                m = split(ENVIRON["TS_MAP"], tarr, "\n")
                for (i = 1; i <= m; i++) {
                    idx = index(tarr[i], "\t")
                    if (idx > 0) {
                        disp = substr(tarr[i], 1, idx - 1)
                        ts = substr(tarr[i], idx + 1)
                        ts_by_disp[disp] = ts + 0
                    }
                }
            }
            {
                line = $1
                state = $2
                wid = wid_by_disp[line]
                if (wid == "") next
                target = line
                sub(/: .*/, "", target)
                sess = target
                sub(/:.*/, "", sess)
                wname = line
                sub(/^[^:]*:[^:]*: /, "", wname)
                label = (sess == wname) ? sess : sess ": " wname
                if (state == "waiting") {
                    icon = "⚠️"
                    lbl_color = "\033[1;33m"
                } else if (state == "done") {
                    icon = "✅"
                    lbl_color = "\033[1;32m"
                } else if (state == "error") {
                    icon = "❌"
                    lbl_color = "\033[1;31m"
                } else if (state == "running") {
                    icon = "⏳"
                    lbl_color = "\033[1;36m"
                } else if (state == "idle") {
                    icon = "✅"
                    lbl_color = ""
                } else {
                    icon = "  "
                    lbl_color = ""
                }
                dur = ""
                if (state == "waiting" || state == "done" || state == "error" || state == "running") {
                    ts = ts_by_disp[line]
                    if (ts > 0) {
                        dur = sprintf("\033[2m%-3s\033[0m ", fmt_dur(now - ts))
                    }
                }
                if (lbl_color != "") {
                    printf "%s\t%s\t%s %s%s%s\033[0m\n", wid, target, icon, dur, lbl_color, label
                } else {
                    printf "%s\t%s\t%s %s%s\n", wid, target, icon, dur, label
                }
            }' |
        "$TMUX_FZF_BIN" -p -w 90% -h 90% --ansi --exact --no-sort \
            --delimiter='\t' --with-nth=3.. \
            --color "preview-bg:#222436,gutter:#222436,preview-border:#565f89,separator:#565f89,scrollbar:#7aa2f7,hl:#FF4500,hl+:#FF4500,fg+:#FF9E64,bg+:#292e42,pointer:#FF9E64" \
            --preview "bash '$PREVIEW_SCRIPT' {1}" \
            --preview-window=:follow
)

# echo "$TMUX_FZF_BIN -p -w 90% -h 90% -m --preview=' {}' --preview-window=:follow"

[[ -z "$select_window" ]] && exit

target_wid=$(printf '%s\n' "$select_window" | cut -f1)
target=$(printf '%s\n' "$select_window" | cut -f2)
[ -n "$target_wid" ] || exit 0

tmux switch-client -t "$target_wid"

# 切进该 window 后，如果是 done/error，清回 idle
target_state=$(tmux display-message -p -t "$target_wid" '#{@agent_state}' 2>/dev/null || true)
if [ "$target_state" = "done" ] || [ "$target_state" = "error" ]; then
    tmux set-option -w -t "$target_wid" @agent_state idle \
        \; set-option -w -t "$target_wid" @agent_state_ts "$(date +%s)" \
        \; refresh-client -S 2>/dev/null || true
fi

new_window_id=$(tmux display-message -p '#{window_id}')

if [ "$current_window_id" = "$new_window_id" ]; then
    exit 0
fi

bash "$UPDATE_HISTORY_SCRIPT" "$target"

tmux set-option -g @last_window_id "$current_window_id"
