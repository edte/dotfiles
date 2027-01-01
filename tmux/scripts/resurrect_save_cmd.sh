#!/bin/bash

# Custom tmux-resurrect save command strategy that penetrates lig PTY wrappers
# and nested shells to resolve the true foreground process and full command line.
#
# Usage:
#   resurrect_save_cmd.sh <pane_pid>
#       Prints full command line of the foreground process (empty if idle shell).
#   resurrect_save_cmd.sh --resolve-pids <pane_pid> [pane_pid ...]
#       Prints "<pane_pid>\t<fg_pid>\t<ucomm>\t<full_args>" per requested PID.
#
# Set RESURRECT_PS_DUMP_FILE to a captured ps snapshot file for offline testing.

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

read_ps_snapshot() {
    if [ -n "${RESURRECT_PS_DUMP_FILE:-}" ] && [ -f "$RESURRECT_PS_DUMP_FILE" ]; then
        cat "$RESURRECT_PS_DUMP_FILE"
        return 0
    fi
    if [ -n "${TMUX_RESURRECT_SAVE_CACHE_DIR:-}" ] && [ -d "$TMUX_RESURRECT_SAVE_CACHE_DIR" ]; then
        local cache_file="$TMUX_RESURRECT_SAVE_CACHE_DIR/ps.snap"
        if [ ! -f "$cache_file" ]; then
            local tmp_file="${cache_file}.tmp.$$"
            {
                ps -eo pid=,ppid=,pgid=,tpgid=,ucomm= 2>/dev/null || true
                printf '__ARGS__\n'
                ps -eww -o pid=,args= 2>/dev/null || true
            } > "$tmp_file" && mv -f "$tmp_file" "$cache_file"
        fi
        if [ -f "$cache_file" ]; then
            cat "$cache_file"
            return 0
        fi
    fi
    ps -eo pid=,ppid=,pgid=,tpgid=,ucomm= 2>/dev/null || true
    printf '__ARGS__\n'
    ps -eww -o pid=,args= 2>/dev/null || true
}

AWK_RESOLVER='
    function record_ucomm_line(    pid, ppid, pgid, tpgid, u, c) {
        if (NF < 5) return
        pid = $1
        ppid = $2
        pgid = $3
        tpgid = $4
        u = $0
        sub(/^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+[0-9]+[[:space:]]+-?[0-9]+[[:space:]]+/, "", u)
        sub(/[[:space:]]+$/, "", u)
        ucomm[pid] = u
        p_ppid[pid] = ppid
        p_pgid[pid] = pgid
        p_tpgid[pid] = tpgid + 0
        c = ++child_cnt[ppid]
        child[ppid, c] = pid
        if (pgid != "") {
            if (pid == pgid) {
                pgid_leader[pgid] = pid
            }
            p_pg_cnt[pgid]++
            pg_member[pgid, p_pg_cnt[pgid]] = pid
        }
    }

    function record_args_line(    pid, a) {
        if (NF < 2) return
        pid = $1
        a = $0
        sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "", a)
        sub(/[[:space:]]+$/, "", a)
        p_args[pid] = a
    }

    function resolve_tpgid(tg,    i, n, m) {
        if (tg in pgid_leader) return pgid_leader[tg]
        if (tg in ucomm) return tg
        n = p_pg_cnt[tg] + 0
        for (i = 1; i <= n; i++) {
            m = pg_member[tg, i]
            if (p_pgid[p_ppid[m]] != tg) return m
        }
        if (n > 0) return pg_member[tg, 1]
        return ""
    }

    function resolve_fg_pid(cur_pid,    depth, i, n, c, kid, tg, next_pid) {
        for (depth = 0; depth < 8; depth++) {
            if (!(cur_pid in ucomm)) break
            if (ucomm[cur_pid] == "lig") {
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
            } else if (p_tpgid[cur_pid] > 0 && p_tpgid[cur_pid] != p_pgid[cur_pid]) {
                next_pid = resolve_tpgid(p_tpgid[cur_pid] "")
                if (next_pid == "" || next_pid == cur_pid) break
                cur_pid = next_pid
            } else {
                break
            }
        }
        return cur_pid
    }

    function is_idle_shell(u) {
        return (u ~ /^-?(zsh|bash|sh|fish|csh|tcsh|ksh|dash|login)$/) || (u == "lig")
    }

    $0 == "__ARGS__" { in_args = 1; next }
    !in_args { record_ucomm_line(); next }
    { record_args_line() }
'

mode="${1:-}"
[ -n "$mode" ] || exit 0

if [ "$mode" = "--resolve-pids" ]; then
    shift
    [ $# -gt 0 ] || exit 0
    pids_csv=$(IFS=,; printf '%s' "$*")
    read_ps_snapshot | awk -v pids_csv="$pids_csv" "$AWK_RESOLVER"'
        END {
            n = split(pids_csv, targets, ",")
            for (i = 1; i <= n; i++) {
                p = targets[i]
                if (p == "" || seen[p]++) continue
                if (!(p in ucomm)) {
                    printf "%s\t\t\t\n", p
                    continue
                }
                fg = resolve_fg_pid(p)
                u = (fg in ucomm) ? ucomm[fg] : ""
                a = (fg in p_args) ? p_args[fg] : u
                gsub(/[\t\r\n]/, " ", a)
                printf "%s\t%s\t%s\t%s\n", p, fg, u, a
            }
        }
    '
    exit 0
fi

pane_pid="$mode"
read_ps_snapshot | awk -v target_pid="$pane_pid" "$AWK_RESOLVER"'
    END {
        if (!(target_pid in ucomm)) exit
        fg = resolve_fg_pid(target_pid)
        u = (fg in ucomm) ? ucomm[fg] : ""
        if (u == "" || is_idle_shell(u)) exit
        a = (fg in p_args && p_args[fg] != "") ? p_args[fg] : u
        gsub(/[\t\r\n]/, " ", a)
        print a
    }
'
