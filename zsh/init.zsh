#!/bin/zsh

# 禁用 lig argv mirror（避免外层 lig 伪装成 tmux，导致 tmux-continuum 误判多 server 而跳过自动恢复和自动保存）
export LIG_NO_MIRROR=1

# >>> lig pre >>>
if [[ -x /opt/homebrew/bin/lig ]]; then
    eval "$(/opt/homebrew/bin/lig init zsh pre)"
elif (( $+commands[lig] )); then
    eval "$(lig init zsh pre)"
fi
# <<< lig pre <<<

# https://apple.stackexchange.com/questions/10467/how-to-increase-keyboard-key-repeat-rate-on-os-x
# mac 优化速度
# defaults write -g InitialKeyRepeat -int 10 # normal minimum is 15 (225 ms)
# defaults write -g KeyRepeat -int 1 # normal minimum is 2 (30 ms)

# https://github.com/tmux/tmux/issues/353

# 优化启动时间
# https://blog.skk.moe/post/make-oh-my-zsh-fly/
# 按需开启以排查启动耗时（配合 benchplugin 使用）
# zmodload zsh/zprof

# ----------------- zinit 基础,不要动 ------------------------------------------------------------------------------------------------------------
# PATH 统一在 env.zsh 中维护和去重
# source your own zsh file if exists
# [ -f ~/.config/.zsh.sh ] && source ~/.config/.zsh.sh

### Added by Zinit's installer
if [[ ! -f $HOME/.local/share/zinit/zinit.git/zinit.zsh ]]; then
    print -P "%F{33} %F{220}Installing %F{33}ZDHARMA-CONTINUUM%F{220} Initiative Plugin Manager (%F{33}zdharma-continuum/zinit%F{220})…%f"
    command mkdir -p "$HOME/.local/share/zinit" && command chmod g-rwX "$HOME/.local/share/zinit"
    command git clone https://github.com/zdharma-continuum/zinit "$HOME/.local/share/zinit/zinit.git" &&
        print -P "%F{33} %F{34}Installation successful.%f%b" ||
        print -P "%F{160} The clone has failed.%f%b"
fi

source "$HOME/.local/share/zinit/zinit.git/zinit.zsh"
autoload -Uz _zinit
# (( ${+_comps} )) && _comps[zinit]=_zinit

### End of Zinit's installer chunk

source $HOME/dotfiles/zsh/env.zsh
source $HOME/dotfiles/zsh/plugin.zsh
source $HOME/dotfiles/zsh/alias.zsh
source $HOME/dotfiles/zsh/func.zsh
source $HOME/dotfiles/zsh/keymap.zsh
source $HOME/dotfiles/zsh/eval.zsh
[[ -f "$HOME/dotfiles/zsh/private/config.zsh" ]] && source "$HOME/dotfiles/zsh/private/config.zsh" # 本机的一些私密配置，不同步到github
source $HOME/dotfiles/zsh/fzf-git.sh

# >>> lig post >>>
if (( $+commands[lig] )); then
    eval "$(lig init zsh post)"
fi
# <<< lig post <<<
