#!/bin/zsh

# ----------------- keymap ------------------------------------------------------------------------------------------------------------
bindkey -e
# Option+Left / Option+Right（含 Karabiner Ctrl+, / Ctrl+.）按词左右跳
bindkey '^[[1;3D' backward-word
bindkey '^[[1;3C' forward-word
# bindkey "jj" clear-screen
# bindkey "jk" clear-screen
# bindkey -M viins jk vi-cmd-mode
bindkey ',' autosuggest-accept
bindkey '\t' menu-select
bindkey -M menuselect '\t' menu-complete
if [[ -n "$terminfo[kcbt]" ]]; then
    bindkey "$terminfo[kcbt]" menu-select
    bindkey -M menuselect "$terminfo[kcbt]" reverse-menu-complete
fi

# Ctrl+R 由 eval.zsh 中的 atuin init zsh 接管

# History menu.
zstyle ':autocomplete:history-search-backward:*' list-lines 1024

# 上下键查看相同前缀的历史命令
# bindkey "^[[A" history-beginning-search-backward
# bindkey "^[[B" history-beginning-search-forward

# what is this
# source /Users/edte/.config/broot/launcher/bash/br

# 可以输入time命令，查看shell启动时间
# export PATH="/opt/homebrew/bin:$PATH"
# export PATH="/Users/edte/.cargo/bin:$PATH"

zstyle ':autocomplete:*' frecent-dirs off

autoload -Uz add-zle-hook-widget
add-zle-hook-widget zle-line-init _update_cursor_shape
add-zle-hook-widget zle-line-finish _update_cursor_shape
add-zle-hook-widget zle-keymap-select _update_cursor_shape

# c-z
fancy-ctrl-z() {
    if [[ $#BUFFER -eq 0 ]]; then
        BUFFER="fg"
        zle accept-line
        zle clear-screen
    else
        zle push-input
        zle clear-screen
    fi
}
zle -N fancy-ctrl-z
bindkey '^Z' fancy-ctrl-z

# 复制多行按键是用
autoload edit-command-line
zle -N edit-command-line
bindkey '^x^e' edit-command-line

# EDITOR=vim
# export EDITOR

# 禁止空命令行按 Ctrl+D 直接退出 shell（防止连按误关 tmux pane/window）
setopt IGNORE_EOF
