#!/bin/zsh

# eval $(thefuck --alias)

# eval "$(lua /Users/edte/.oh-my-zsh/plugins/z.lua/z.lua --init zsh)"

# eval "$(rbenv init - zsh)"

# eval "$(atuin init zsh)"

# zoxide import --from=z "$HOME/.zlua"
# eval "$(zoxide init zsh)"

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

[[ -x "$HOME/.local/bin/mise" ]] && _zsh_cache_eval mise "$HOME/.local/bin/mise" activate zsh
(( $+commands[atuin] )) && _zsh_cache_eval atuin "$commands[atuin]" init zsh
unfunction _zsh_cache_eval

# [ -f ~/.fzf.zsh ] && source ~/.fzf.zsh


# pnpm
# export PNPM_HOME="/Users/edte/Library/pnpm"
# case ":$PATH:" in
# *":$PNPM_HOME:"*) ;;
# *) export PATH="$PNPM_HOME:$PATH" ;;
# esac
# pnpm end
