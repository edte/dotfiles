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

function gitbranch() {
    git branch --show-current | pbcopy
}

function backup() {
    (cd ~/dotfiles/ && git add . && git commit && git push origin master)
}

function commit() {
    git add .
    git commit
    git push
}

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

# 光标改为线格式
function zle-keymap-select zle-line-init zle-line-finish
{
    case $KEYMAP in
    vicmd) print -n '\033[1 q' ;;        # block cursor
    viins | main) print -n '\033[5 q' ;; # line cursor
    esac
}

function github_config {
    git config user.name edte
    git config user.email zzzzip6@gmail.com
}

unalias ls 2>/dev/null
function ls() {
    [[ -t 1 && $# -eq 0 ]] && command clear
    command lsd "$@"
}

function pwd() {
    [[ -t 1 && $# -eq 0 ]] && command clear
    builtin pwd "$@"
}

function gs() {
    [[ -t 1 && $# -eq 0 ]] && command clear
    if git status &>/dev/null; then
        git status -s
    else
        command lsd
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

len() {
    if [[ -f $1 ]]; then
        wc -c <"$1"
    else
        print -n -- "$1" | wc -c
    fi
}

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

gm() {
    git add .
    git commit
    git push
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
    local selected=(${(f)"$(printf '%s\n' "${files[@]}" | fzf -m --cycle \
        --layout=reverse \
        --bind 'start:disable-search' \
        --bind 'j:down,k:up' \
        --bind 'ctrl-d:preview-half-page-down,ctrl-u:preview-half-page-up' \
        --bind 'tab:toggle+down' \
        --bind '/:enable-search' \
        --bind 'esc:abort' \
        --bind 'q:abort' \
        --preview 'if git ls-files --error-unmatch -- {} >/dev/null 2>&1; then git diff -- {}; else git diff --no-index -- /dev/null {}; fi | DELTA_FEATURES=+ delta --width=$FZF_PREVIEW_COLUMNS' \
        --preview-window=left:87%)"})
    [[ ${#selected} -eq 0 ]] && return
    nvim "${selected[@]}"
}
