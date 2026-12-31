#!/bin/zsh

# eval $(thefuck --alias)

# eval "$(lua /Users/edte/.oh-my-zsh/plugins/z.lua/z.lua --init zsh)"

# eval "$(rbenv init - zsh)"

# eval "$(atuin init zsh)"

# export NVM_DIR="$HOME/.nvm"
# [ -s "/opt/homebrew/opt/nvm/nvm.sh" ] && \. "/opt/homebrew/opt/nvm/nvm.sh"                                       # This loads nvm
# [ -s "/opt/homebrew/opt/nvm/etc/bash_completion.d/nvm" ] && \. "/opt/homebrew/opt/nvm/etc/bash_completion.d/nvm" # This loads nvm bash_completion
#
# nvm use v23.6.0

_zsh_cache_eval() {
    local name="$1" bin="$2"
    shift 2
    local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
    local cache_file="$cache_dir/${name}.zsh"
    [[ -d "$cache_dir" ]] || mkdir -p "$cache_dir"
    if [[ ! -s "$cache_file" || "$bin" -nt "$cache_file" ]]; then
        local tmp="${cache_file}.tmp.$$"
        if "$bin" "$@" >| "$tmp" && [[ -s "$tmp" ]]; then
            command mv -f "$tmp" "$cache_file"
        else
            command rm -f "$tmp"
            return 1
        fi
    fi
    source "$cache_file"
}

if [[ -x "$HOME/.local/bin/mise" ]]; then
    _mise_cache_file="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/mise.zsh"
    if [[ ! -s "$_mise_cache_file" || "$HOME/.local/bin/mise" -nt "$_mise_cache_file" ]]; then
        command rm -rf "${ZINIT[SNIPPETS_DIR]:-$HOME/.local/share/zinit/snippets}/Users--edte--.cache--zsh" 2>/dev/null
        _zsh_cache_eval mise "$HOME/.local/bin/mise" activate zsh
    elif (( $+functions[zinit] )); then
        zinit ice wait'0' lucid
        zinit snippet "$_mise_cache_file"
    else
        source "$_mise_cache_file"
    fi
    unset _mise_cache_file
fi

if (( $+commands[atuin] )); then
    if [[ -z "${ATUIN_SESSION:-}" || "${ATUIN_SHLVL:-}" != "$SHLVL" ]]; then
        printf -v ATUIN_SESSION '%04x%04x-%04x-4%03x-%x%03x-%04x%04x%04x' \
            $(( (RANDOM << 1) | (RANDOM & 1) )) $(( (RANDOM << 1) | (RANDOM & 1) )) \
            $(( (RANDOM << 1) | (RANDOM & 1) )) $(( RANDOM & 0x0fff )) \
            $(( (RANDOM & 0x0003) | 8 )) $(( RANDOM & 0x0fff )) \
            $(( (RANDOM << 1) | (RANDOM & 1) )) $(( (RANDOM << 1) | (RANDOM & 1) )) \
            $(( (RANDOM << 1) | (RANDOM & 1) ))
        export ATUIN_SESSION
        export ATUIN_SHLVL=$SHLVL
    fi
    _zsh_cache_eval atuin "$commands[atuin]" init zsh
fi
if (( $+commands[zoxide] )); then
    # 解除 zinit 默认的 alias zi=zinit，避免遮蔽 zoxide 的 zi 交互跳转函数
    (( $+aliases[zi] )) && unalias zi
    _zsh_cache_eval zoxide "$commands[zoxide]" init zsh
fi
unfunction _zsh_cache_eval

# [ -f ~/.fzf.zsh ] && source ~/.fzf.zsh


# pnpm
# export PNPM_HOME="/Users/edte/Library/pnpm"
# case ":$PATH:" in
# *":$PNPM_HOME:"*) ;;
# *) export PATH="$PNPM_HOME:$PATH" ;;
# esac
# pnpm end
