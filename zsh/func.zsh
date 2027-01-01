#!/bin/zsh

# ----------------- func ------------------------------------------------------------------------------------------------------------
# pipe grep helper: with pattern use rg, without pattern pass through
function _g() {
    if [[ $# -eq 0 ]]; then
        cat
        return 0
    fi

    rg "$@"
}

# path 复制pwd路径
function path() {
    realpath . | pbcopy
}

function branch() {
    git branch --show-current | pbcopy
}
alias gitbranch=branch

function backup() {
    (cd ~/dotfiles/ && git add . && git commit && git push origin master)
}

function commit() {
    git add .
    git commit
    git push
}
alias gm=commit

function update_squirrel() {
    local artifact_json artifact_id artifact_name tmpdir
    artifact_json=$(gh api 'repos/edte/squirrel/actions/artifacts?per_page=20' \
        --jq '[.artifacts[] | select(.expired == false and .workflow_run.head_branch == "master" and (.name | startswith("Squirrel-")))][0] | "\(.id)\t\(.name)"')
    if [[ -z "$artifact_json" ]]; then
        echo "update_squirrel: 未找到 edte/squirrel master 的有效构建包"
        return 1
    fi

    artifact_id="${artifact_json%%$'\t'*}"
    artifact_name="${artifact_json#*$'\t'}"
    tmpdir=$(mktemp -d /tmp/squirrel-edte.XXXXXX) || return 1

    echo "Downloading ${artifact_name} from edte/squirrel..."
    if gh api "repos/edte/squirrel/actions/artifacts/${artifact_id}/zip" > "${tmpdir}/${artifact_name}" \
        && unzip -o -q "${tmpdir}/${artifact_name}" -d "${tmpdir}" \
        && [[ -f "${tmpdir}/Squirrel.pkg" ]]; then
        xattr -d com.apple.quarantine "${tmpdir}/Squirrel.pkg" 2>/dev/null || true
        sudo installer -pkg "${tmpdir}/Squirrel.pkg" -target /
    else
        echo "update_squirrel: 下载或解压 ${artifact_name} 失败"
        trash "${tmpdir}"
        return 1
    fi

    trash "${tmpdir}"
}

function update() {
    local tmp
    tmp=$(pwd)
    cd ~ || return 1
    [[ -f gongfeng-copilot-vim-latest.tar.gz ]] && mv gongfeng-copilot-vim-latest.tar.gz gongfeng-copilot-vim-latest.tar.gz.bk
    wget https://mirrors.tencent.com/repository/generic/gongfeng-copilot/vim/gongfeng-copilot-vim-latest.tar.gz || { cd "$tmp"; return 1; }
    tar -xzvf gongfeng-copilot-vim-latest.tar.gz || { cd "$tmp"; return 1; }
    cp -r vim/ copilot || { cd "$tmp"; return 1; }
    cd copilot || { cd "$tmp"; return 1; }
    git add .
    git commit -m "update"
    git push origin master

    cd ~ || return 1
    curl -fSLO https://github.com/neovim/neovim/releases/download/nightly/nvim-macos-arm64.tar.gz || { cd "$tmp"; return 1; }
    tar xzf nvim-macos-arm64.tar.gz || { cd "$tmp"; return 1; }

    update_squirrel
    bash <(curl -fsSL https://raw.githubusercontent.com/atuinsh/atuin/main/install.sh) || { cd "$tmp"; return 1; }
    zinit self-update
    zinit update --parallel
    brew update
    brew upgrade

    # 更新 nvim 插件
    "$HOME/dotfiles/zsh/shell/update-nvim-plugins"

    cd "$tmp"
}

# http proxy
function unset_httpproxy() {
    unset https_proxy
    unset http_proxy
}

function ss_httpproxy() {
    export http_proxy=http://127.0.0.1:1087
    export https_proxy=http://127.0.0.1:1087
}

# shadowsocks
function ss_gitproxy() {
    git config --global http.proxy http://127.0.0.1:1087
    git config --global https.proxy https://127.0.0.1:1087
}

function gitproxy() {
    git config --global http.proxy http://127.0.0.1:1080
    git config --global https.proxy https://127.0.0.1:1080
}

function unset_gitproxy() {
    git config --global --unset http.proxy
    git config --global --unset https.proxy
}

function gt() {
    local root
    root=$(git rev-parse --show-toplevel 2>/dev/null) || {
        echo "Not a git repo"
        return 1
    }
    go test -v -run "$1" "$root/..."
}

function difffile() {
    comm -12 <(sort "$1") <(sort "$2") >diff.txt
}

function _history_substring_search_config() {
    bindkey '^[[A' history-substring-search-up
    bindkey '^[[B' history-substring-search-down
    [[ -n "${terminfo[kcuu1]-}" ]] && bindkey "$terminfo[kcuu1]" history-substring-search-up
    [[ -n "${terminfo[kcud1]-}" ]] && bindkey "$terminfo[kcud1]" history-substring-search-down
}

# 光标改为线格式（通过 add-zle-hook-widget 注册，避免覆盖插件 hook）
function _update_cursor_shape() {
    case $KEYMAP in
    vicmd) print -n '\033[1 q' ;;        # block cursor
    viins | main) print -n '\033[5 q' ;; # line cursor
    esac
}

function github_config {
    git config user.name edte
    git config user.email zzzzip6@gmail.com
}

function gs() {
    if git status &>/dev/null; then
        git status -s
    else
        ls
    fi
}

# 统计字节数
byte() {
    if [[ -f $1 ]]; then
        wc -c <"$1"
    else
        print -n -- "$1" | wc -c
    fi
}
alias len=byte

# 统计字符数
char() {
    if [[ -f $1 ]]; then
        wc -m <"$1"
    else
        print -n -- "$1" | wc -m
    fi
}

# 统计行数
line() {
    if [[ -f $1 ]]; then
        wc -l <"$1"
    else
        print -n -- "$1" | wc -l
    fi
}

zlog() {
    mkdir -p ~/test
    [[ -e ~/test/tmp.log ]] && trash ~/test/tmp.log
    unzip -p "$1" >~/test/tmp.log && nvim ~/test/tmp.log
}

gi() {
    if (( $# == 0 )); then
        git
        return
    fi
    local sub="${1#t}"
    shift
    git "$sub" "$@"
}

gti() {
    git "$@"
}

gw() {
    local root
    root="$(git rev-parse --show-toplevel)" || return
    local files=()
    local entry path_entry
    while IFS= read -r -d '' entry; do
        # rename/copy 记录在 -z 模式下格式为 "XY new\0old\0"，需要跳过紧随其后的 old
        path_entry="${entry:3}"
        if [[ "${entry:0:2}" == *R* || "${entry:0:2}" == *C* ]]; then
            IFS= read -r -d '' _
        fi
        [[ -n "$path_entry" ]] && files+=("$path_entry")
    done < <(git status --porcelain=v1 -z)
    [[ ${#files} -eq 0 ]] && return
    local selected=(${(f)"$(printf '%s\n' "${files[@]}" | GW_ROOT="$root" fzf -m --cycle \
        --layout=reverse \
        --bind 'start:disable-search' \
        --bind 'j:down,k:up' \
        --bind 'ctrl-d:preview-half-page-down,ctrl-u:preview-half-page-up' \
        --bind 'tab:toggle+down' \
        --bind '/:enable-search' \
        --bind 'esc:abort' \
        --bind 'q:abort' \
        --preview 'cd "$GW_ROOT" || exit; if git ls-files --error-unmatch -- {} >/dev/null 2>&1; then git diff -- {}; else git diff --no-index -- /dev/null {}; fi | DELTA_FEATURES=+ delta --width=$FZF_PREVIEW_COLUMNS' \
        --preview-window=left:87%)"})
    [[ ${#selected} -eq 0 ]] && return
    local targets=()
    local file
    for file in "${selected[@]}"; do
        targets+=("$root/$file")
    done
    nvim "${targets[@]}"
}

# Sync terminal agent state (agy / codex) to per-terminal /tmp/rime_term_ctx_<app> for Rime vim_mode.lua
typeset -g _RIME_TERM_AGENT=0

_rime_detect_term_app() {
    if [[ -n "${KITTY_WINDOW_ID:-}" || "${TERM_PROGRAM:-}" == "kitty" ]]; then
        print -r -- "kitty"
    elif [[ -n "${CMUX_WORKSPACE_ID:-}" || "${TERM_PROGRAM:l}" == *cmux* ]]; then
        print -r -- "cmux"
    elif [[ "${TERM_PROGRAM:l}" == *weterm* ]]; then
        print -r -- "weterm"
    fi
}

_rime_write_term_ctx() {
    local app="$1" ctx="$2"
    [[ -n "$app" ]] || return 0
    local dst="/tmp/rime_term_ctx_${app}"
    local tmp="${dst}.tmp.$$"
    print -r -- "$ctx" >| "$tmp" && command mv -f "$tmp" "$dst"
}

_rime_is_agent_cmd() {
    local words=(${(z)1})
    local w base
    for w in "${words[@]}"; do
        case "$w" in
            *=*|env|command|exec|noglob|nocorrect|builtin) continue ;;
        esac
        base="${w:t}"
        case "$base" in
            agy|codex|codex-*|codx|cxr|claude) return 0 ;;
            *) return 1 ;;
        esac
    done
    return 1
}

_rime_term_preexec() {
    if _rime_is_agent_cmd "$2" || _rime_is_agent_cmd "$1"; then
        _RIME_TERM_AGENT=1
        if [[ -n "${TMUX_PANE:-}" ]]; then
            local now_ts=$(date +%s)
            {
                tmux set-option -pq -t "$TMUX_PANE" @pane_is_agent 1 >/dev/null 2>&1
                tmux set-option -pq -t "$TMUX_PANE" @pane_agent_ts "$now_ts" >/dev/null 2>&1
                "$HOME/dotfiles/tmux/scripts/sync_rime_ctx.sh" --from-pane "$TMUX_PANE" --mode agent >/dev/null 2>&1
            } &!
        else
            local app="$(_rime_detect_term_app)"
            [[ -n "$app" ]] && _rime_write_term_ctx "$app" "tty$$:agent"
        fi
    fi
}

_rime_term_precmd() {
    if (( _RIME_TERM_AGENT )); then
        _RIME_TERM_AGENT=0
        if [[ -n "${TMUX_PANE:-}" ]]; then
            {
                tmux set-option -pq -t "$TMUX_PANE" @pane_is_agent 0 >/dev/null 2>&1
                tmux set-option -pq -t "$TMUX_PANE" @pane_agent_ts 0 >/dev/null 2>&1
                "$HOME/dotfiles/tmux/scripts/sync_rime_ctx.sh" --from-pane "$TMUX_PANE" --mode shell >/dev/null 2>&1
            } &!
        else
            local app="$(_rime_detect_term_app)"
            [[ -n "$app" ]] && _rime_write_term_ctx "$app" "tty$$:shell"
        fi
    elif [[ -z "${TMUX_PANE:-}" && -z "${_RIME_TERM_INITED:-}" ]]; then
        _RIME_TERM_INITED=1
        local app="$(_rime_detect_term_app)"
        [[ -n "$app" ]] && _rime_write_term_ctx "$app" "tty$$:shell"
    fi
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec _rime_term_preexec
add-zsh-hook precmd _rime_term_precmd

# 重载 shell：在 tmux 下若存在多余嵌套 shell、lig 配置已更新或传 -f，重启当前 pane 拍平并刷新 lig；否则轻量 exec zsh
unalias s 2>/dev/null
function s {
    if [[ -n "${TMUX_PANE:-}" ]]; then
        local pane_pid
        pane_pid=$(command tmux display-message -p -t "$TMUX_PANE" '#{pane_pid}' 2>/dev/null)
        if [[ "$pane_pid" == <-> ]]; then
            local can_respawn nested lig_pid
            IFS='|' read -r can_respawn nested lig_pid < <(
                command ps -eo pid=,ppid=,ucomm= 2>/dev/null | awk -v self_pid="$$" -v pane_pid="$pane_pid" '
                    {
                        pid = $1; pp = $2
                        u = $0
                        sub(/^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+/, "", u)
                        sub(/[[:space:]]+$/, "", u)
                        ppid[pid] = pp
                        ucomm[pid] = u
                        child_cnt[pp]++
                    }
                    END {
                        if (self_pid == pane_pid) {
                            print "ok|0|"
                            exit
                        }
                        cur = ppid[self_pid]
                        lig_pid = ""
                        hops = 0
                        while (cur != "" && cur != "0" && hops < 12) {
                            hops++
                            if (ucomm[cur] !~ /^(-?(zsh|bash|sh|fish)|lig)$/) {
                                print "no|0|"
                                exit
                            }
                            if (ucomm[cur] != "lig" && child_cnt[cur] > 1) {
                                print "no|0|"
                                exit
                            }
                            if (ucomm[cur] == "lig" && lig_pid == "") {
                                lig_pid = cur
                            }
                            if (cur == pane_pid) {
                                nested = (hops > 1 || lig_pid != cur) ? 1 : 0
                                print "ok|" nested "|" lig_pid
                                exit
                            }
                            cur = ppid[cur]
                        }
                        print "no|0|"
                    }
                '
            )
            if [[ "$can_respawn" == "ok" ]]; then
                local need_respawn=0
                if [[ "${1:-}" == "-f" || "$nested" == "1" ]]; then
                    need_respawn=1
                elif [[ "$lig_pid" == <-> ]]; then
                    local lig_cfg="${XDG_CONFIG_HOME:-$HOME/.config}/lig/config.toml"
                    if [[ -f "$lig_cfg" ]]; then
                        local target_ts link_ts cfg_ts lstart lig_ts
                        target_ts=$(command stat -L -f %m "$lig_cfg" 2>/dev/null)
                        link_ts=$(command stat -f %m "$lig_cfg" 2>/dev/null)
                        cfg_ts="$target_ts"
                        if [[ "$link_ts" == <-> ]] && { [[ "$cfg_ts" != <-> ]] || (( link_ts > cfg_ts )); }; then
                            cfg_ts="$link_ts"
                        fi
                        lstart=$(LC_ALL=C command ps -o lstart= -p "$lig_pid" 2>/dev/null)
                        lstart="${(j: :)${=lstart}}"
                        if [[ -n "$lstart" ]]; then
                            lig_ts=$(LC_ALL=C command date -j -f "%a %b %d %T %Y" "$lstart" +%s 2>/dev/null)
                        fi
                        if [[ "$cfg_ts" == <-> && "$lig_ts" == <-> ]] && (( cfg_ts > lig_ts )); then
                            need_respawn=1
                        fi
                    fi
                fi
                if (( need_respawn )); then
                    if command tmux respawn-pane -k -t "$TMUX_PANE" -c "$PWD"; then
                        return 0
                    fi
                fi
            fi
        fi
    fi
    exec zsh
}
