#!/bin/bash

# Resolve real foreground command for tmux panes wrapped by lig PTY.
# On macOS, tmux #{pane_current_command} reads kernel ucomm (always "lig"),
# so traverse lig's child PTY shell to its foreground process group (tpgid).
#
# Usage:
#   pane_cmd.sh agy-windows
#   pane_cmd.sh resolve <pane_pid> <pane_cmd>
#   pane_cmd.sh resolve-pids <pane_pid> [pane_pid ...]
#   pane_cmd.sh sync-status <pane_id> <pane_pid> <pane_cmd> [session_id]

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

mode="${1:-}"

AWK_RESOLVE_FUNCS='
    function record_ps_line(    pid, ppid, pgid, tpgid, u, c) {
        if (NF < 5) return
        pid = $1
        ppid = $2
        pgid = $3
        tpgid = $4
        u = $0
        sub(/^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+[0-9]+[[:space:]]+-?[0-9]+[[:space:]]+/, "", u)
        sub(/[[:space:]]+$/, "", u)
        ucomm[pid] = u
        p_pgid[pid] = pgid
        p_tpgid[pid] = tpgid + 0
        c = ++child_cnt[ppid]
        child[ppid, c] = pid
        if (pgid != "") pgid_member[pgid] = pid
    }

    function resolve_tpgid(tg) {
        if (tg in ucomm) return tg
        if (tg in pgid_member) return pgid_member[tg]
        return ""
    }

    function resolve_lig_pid(cur_pid,    depth, i, n, c, kid, tg, next_pid) {
        # 兼容嵌套 shell（如 zsh -> lig -> zsh -> agy）：先跳到当前 PTY 前台的 lig
        if (ucomm[cur_pid] != "lig" && p_tpgid[cur_pid] > 0 && p_tpgid[cur_pid] != p_pgid[cur_pid]) {
            next_pid = resolve_tpgid(p_tpgid[cur_pid] "")
            if (next_pid != "" && ucomm[next_pid] == "lig") {
                cur_pid = next_pid
            }
        }
        for (depth = 0; depth < 4; depth++) {
            if (ucomm[cur_pid] != "lig") break
            kid = ""
            n = child_cnt[cur_pid] + 0
            for (i = 1; i <= n; i++) {
                c = child[cur_pid, i]
                if (p_tpgid[c] > 0 && p_pgid[c] != p_pgid[cur_pid]) {
                    kid = c
                    break
                }
            }
            if (kid == "") break
            tg = p_tpgid[kid] ""
            next_pid = resolve_tpgid(tg)
            cur_pid = (next_pid != "") ? next_pid : kid
        }
        return cur_pid
    }
'

resolve_one() {
    local pane_pid="${1:-}" pane_cmd="${2:-}"
    if [ "$pane_cmd" != "lig" ] || [ -z "$pane_pid" ]; then
        printf '%s|\n' "$pane_cmd"
        return 0
    fi

    ps -eo pid=,ppid=,pgid=,tpgid=,ucomm= 2>/dev/null |
        awk -v target_pid="$pane_pid" -v fallback_cmd="$pane_cmd" "$AWK_RESOLVE_FUNCS"'
            { record_ps_line() }
            END {
                if (!(target_pid in ucomm)) {
                    printf "%s|\n", fallback_cmd
                    exit
                }
                fg = resolve_lig_pid(target_pid)
                cmd = (fg in ucomm && ucomm[fg] != "") ? ucomm[fg] : fallback_cmd
                printf "%s|%s\n", cmd, fg
            }
        '
}

case "$mode" in
    agy-windows)
        panes=$(tmux list-panes -a -F "#{session_name}:#{window_index}	#{pane_pid}	#{pane_current_command}" 2>/dev/null || true)
        [ -n "$panes" ] || exit 0

        case "$panes" in
            *$'\t'lig|*$'\t'lig$'\n'*)
                {
                    ps -eo pid=,ppid=,pgid=,tpgid=,ucomm= 2>/dev/null || true
                    printf '__PANES__\n'
                    printf '%s\n' "$panes"
                } | awk "$AWK_RESOLVE_FUNCS"'
                    $0 == "__PANES__" { in_panes = 1; next }
                    !in_panes { record_ps_line(); next }
                    {
                        n = split($0, f, "\t")
                        if (n < 3) next
                        win = f[1]; pid = f[2]; cmd = f[3]
                        if (cmd == "lig" && (pid in ucomm)) {
                            fg = resolve_lig_pid(pid)
                            if (fg in ucomm) cmd = ucomm[fg]
                        }
                        if (cmd == "agy" && !seen[win]++) {
                            print win
                        }
                    }
                '
                ;;
            *)
                awk -F '\t' '$3 == "agy" && !seen[$1]++ { print $1 }' <<< "$panes"
                ;;
        esac
        ;;
    resolve)
        resolve_one "${2:-}" "${3:-}"
        ;;
    resolve-pids)
        shift
        [ $# -gt 0 ] || exit 0
        pids_csv=$(IFS=,; printf '%s' "$*")
        ps -eo pid=,ppid=,pgid=,tpgid=,ucomm= 2>/dev/null |
            awk -v pids_csv="$pids_csv" "$AWK_RESOLVE_FUNCS"'
                { record_ps_line() }
                END {
                    n = split(pids_csv, targets, ",")
                    for (i = 1; i <= n; i++) {
                        p = targets[i]
                        if (p == "" || seen[p]++) continue
                        if (!(p in ucomm)) {
                            printf "%s|lig|\n", p
                            continue
                        }
                        fg = resolve_lig_pid(p)
                        cmd = (fg in ucomm && ucomm[fg] != "") ? ucomm[fg] : "lig"
                        printf "%s|%s|%s\n", p, cmd, fg
                    }
                }
            '
        ;;
    sync-status)
        pane_id="${2:-}"
        pane_pid="${3:-}"
        pane_cmd="${4:-}"
        session_id="${5:-}"
        [ -n "$pane_id" ] || exit 0

        IFS='|' read -r real_cmd _ < <(resolve_one "$pane_pid" "$pane_cmd")
        case "$real_cmd" in
            vim|nvim) status="off" ;;
            *)        status="on" ;;
        esac
        if [ -z "$session_id" ]; then
            session_id=$(tmux display-message -p -t "$pane_id" '#{session_id}' 2>/dev/null || true)
        fi
        target="${session_id:-$pane_id}"
        tmux if-shell -t "$pane_id" -F '#{&&:#{pane_active},#{window_active}}' \
            "set -t $target status $status" 2>/dev/null || true
        ;;
esac
