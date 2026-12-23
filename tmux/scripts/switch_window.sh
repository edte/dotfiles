#!/bin/bash

# 切换window，不区分session

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

current_session=$(tmux display-message -p '#{session_name}')
current_window_index=$(tmux display-message -p '#{window_index}')
current_window_id=$(tmux display-message -p '#{window_id}')
current_window_name=$(tmux display-message -p '#{window_name}')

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

current_window=$(tmux display-message -p '#S:#I:')

PREVIEW_SCRIPT="$CURRENT_DIR/preview_pane.sh"
SORT_SCRIPT="$CURRENT_DIR/sort_windows.sh"
UPDATE_HISTORY_SCRIPT="$CURRENT_DIR/update_history.sh"

agy_windows=$(tmux list-panes -a -F "#{session_name}:#{window_index}	#{pane_current_command}" | awk -F '\t' '$2 == "agy" { print $1 }' | sort -u)

windows=$(
    tmux list-windows -a -F "#{session_name}:#{window_index}: #{window_name}	#{@agent_state}	#{@is_companion}	#{session_name}	#{window_name}" |
        awk -F '\t' '$3 != "1" && $5 != ($4 "-shell") { print $1 "\t" $2 }' |
        awk -v cur="$current_window" 'index($0, cur) != 1' |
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
        tmux set-option -wu -t "$win" @agent_state 2>/dev/null || true
    done <<< "$stale_windows"
fi

[ -n "$windows" ] || exit 0

# $TMUX_FZF_BIN 是 fzf 可执行文件的路径，$TMUX_FZF_OPTIONS 和 $TMUX_FZF_PREVIEW_OPTIONS 是传递给 fzf 的选项。
# fzf 是一个命令行模糊查找器，用于在列表中选择一个项目。最后，用户选择的项目（窗口）存储在 target_origin 变量中。
select_window=$(
    printf "%s\n" "$windows" |
        bash "$SORT_SCRIPT" |
        awk -F '\t' '{
            line = $1
            state = $2
            target = line
            sub(/: .*/, "", target)
            sess = target
            sub(/:.*/, "", sess)
            wname = line
            sub(/^[^:]*:[^:]*: /, "", wname)
            label = (sess == wname) ? sess : sess ": " wname
            if (state == "done") {
                icon = "✅"
            } else if (state == "error") {
                icon = "❌"
            } else if (state == "running") {
                icon = "⏳"
            } else if (state == "idle") {
                icon = "🤖"
            } else {
                icon = "  "
            }
            printf "%s\t%s %s\n", target, icon, label
        }' |
        "$TMUX_FZF_BIN" -p -w 90% -h 90% --ansi --exact --no-sort \
            --delimiter='\t' --with-nth=2.. \
            --color "preview-bg:#222436,gutter:#222436,preview-border:#565f89,separator:#565f89,scrollbar:#7aa2f7,hl:#FF4500,hl+:#FF4500,fg+:#FF9E64,bg+:#292e42,pointer:#FF9E64" \
            --preview "bash $PREVIEW_SCRIPT {1}" \
            --preview-window=:follow
)

# echo "$TMUX_FZF_BIN -p -w 90% -h 90% -m --preview=' {}' --preview-window=:follow"

[[ -z "$select_window" ]] && exit

target=$(printf '%s\n' "$select_window" | cut -f1)
[ -n "$target" ] || exit 0

tmux switch-client -t "${target%%:*}"
tmux select-window -t "$target"

# 切进该 window 后，如果是 done/error，清回 idle
target_state=$(tmux display-message -p -t "$target" '#{@agent_state}' 2>/dev/null || true)
if [ "$target_state" = "done" ] || [ "$target_state" = "error" ]; then
    tmux set-option -w -t "$target" @agent_state idle 2>/dev/null || true
fi

new_session=$(tmux display-message -p '#{session_name}')
new_window=$(tmux display-message -p '#{window_index}')

if [ "$current_session" = "$new_session" ] && [ "$current_window_index" = "$new_window" ]; then
    exit 0
fi

bash "$UPDATE_HISTORY_SCRIPT" "$target"

tmux set-option -g @last_window_id "$current_window_id"
