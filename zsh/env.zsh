#!/bin/zsh

# 切换目录时自动压入目录栈（配合 dirs / cd - 使用）：
setopt AUTO_PUSHD

# export DYLD_LIBRARY_PATH="$(brew --prefix)/lib:$DYLD_LIBRARY_PATH"

# PATH 设置 - 统一在下方去重并按优先级排列
export GOPATH=/Users/edte/go
export GOBIN=/Users/edte/go/bin

export LANG=zh_CN.UTF-8
export LANGUAGE=zh_CN.UTF-8
export LC_ALL=zh_CN.UTF-8

# export DYLD_LIBRARY_PATH=/usr/local/lib

# export LIBRIME_LIB_DIR=/usr/local/lib
# export LIBRIME_INCLUDE_DIR=/usr/local/include

# export BOOST_ROOT="$(pwd)/deps/boost-1.84.0"

export ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=#586e75'
export HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_FOUND='fg=#2cfc03'
export HISTORY_SUBSTRING_SEARCH_HIGHLIGHT_NOT_FOUND='fg=#fc0303'
export HISTORY_SUBSTRING_SEARCH_PREFIXED=1

# export YSU_MESSAGE_POSITION="after"
# export YSU_MESSAGE_FORMAT="%alias_type %command: %alias"

# Add RVM to PATH for scripting. Make sure this is the last PATH variable change.
# export PATH="$PATH:$HOME/.rvm/bin"

export ESCDELAY=0
export EDITOR=nvim

# export DYLD_FALLBACK_LIBRARY_PATH="$(brew --prefix)/lib:$DYLD_FALLBACK_LIBRARY_PATH"

# [ -f ~/.fzf.zsh ] && source ~/.fzf.zsh

# source <(fzf --zsh)

# export PNPM_HOME="/Users/edte/Library/pnpm"
# case ":$PATH:" in
# *":$PNPM_HOME:"*) ;;
# *) export PATH="$PNPM_HOME:$PATH" ;;
# esac

# 保留原有 JetBrains VM options 环境变量（原由 ~/.bash_profile 加载）
[[ -f "$HOME/.jetbrains.vmoptions.sh" ]] && source "$HOME/.jetbrains.vmoptions.sh"

# 优先使用本地 bin、独立安装的 Atuin 和官方 Neovim Nightly，然后是 Homebrew 和 /usr/local/bin。
typeset -U path PATH
path=(
    "$HOME/.local/bin"
    "$HOME/.atuin/bin"
    "$HOME/nvim-macos-arm64/bin"
    /opt/homebrew/bin
    "$HOME/bin"
    /usr/local/bin
    "$HOME/.cargo/bin"
    $path
    "$GOPATH/bin"
    "$HOME/dotfiles/zsh/shell"
    /Users/edte/.iwiki
)

export NVIM_SOCKET_PATH=/tmp/nvim

export AGY_CLI_HIDE_ACCOUNT_INFO=1
export AGY_CLI_HIDE_LOGO=1
