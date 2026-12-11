#!/bin/bash

# 开启 ZSH 自带的自动补全：
setopt AUTO_PUSHD

# export DYLD_LIBRARY_PATH="$(brew --prefix)/lib:$DYLD_LIBRARY_PATH"

export LANGUAGE=en_US
export LANG=en_US.UTF-8

# PATH 设置 - 从低优先级到高优先级设置(后面的会覆盖前面的)
# 1. 其他工具
export PATH=/usr/local/bin:$PATH
export PATH=/usr/local/go/bin:$PATH
# 2. Homebrew (确保 homebrew 的工具优先于系统自带的)
export PATH=/opt/homebrew/bin:$PATH
# 3. 本地 bin 目录 (最高优先级)
export PATH=/home/edte/.local/bin:$PATH
export PATH=$HOME/.local/bin:$PATH

# export HTTP_PROXY=
# export HTTPS_PROXY=
# export NO_PROXY="localhost,127.0.0.1"
# export http_proxy=$HTTP_PROXY
# export https_proxy=$HTTPS_PROXY
# export no_proxy=$NO_PROXY

export GOPATH=/Users/edte/go
export GOBIN=/Users/edte/go/bin
export PATH=$PATH:$GOPATH/bin

export LANG=zh_CN.UTF-8
export LANGUAGE=zh_CN.UTF-8
export LC_ALL=zh_CN.UTF-8

# #oh my zsh 内置了安全功能、避免 oh my zsh 插件使用不安全的目录和文件,但是这意味着插件在加载时需要通过一系列 security checker。通过禁用安全功能 (export ZSH_DISABLE_COMPFIX="true")可以使 zsh 启动速度加快 0.06s。微不足道,但值得一试。
export ZSH_DISABLE_COMPFIX="true"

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

# 优先使用本地 bin、独立安装的 Atuin 和官方 Neovim Nightly，然后是 Homebrew 和 /usr/local/bin。
PATH_CLEANED=$(echo $PATH | tr ':' '\n' | grep -v "^/usr/local/bin$" | grep -v "^/opt/homebrew/bin$" | grep -v "^$HOME/.local/bin$" | grep -v "^$HOME/.atuin/bin$" | grep -Fvx "$HOME/nvim-macos-arm64/bin" | grep -v "^/home/edte/.local/bin$" | tr '\n' ':' | sed 's/:$//')
export PATH=$HOME/.local/bin:$HOME/.atuin/bin:$HOME/nvim-macos-arm64/bin:/opt/homebrew/bin:/usr/local/bin:$PATH_CLEANED

export PATH=$PATH:~/dotfiles/zsh/shell/

export NVIM_SOCKET_PATH=/tmp/nvim

export AGY_CLI_HIDE_ACCOUNT_INFO=1
export AGY_CLI_HIDE_LOGO=1

export PATH="$PATH:/Users/edte/.iwiki"
