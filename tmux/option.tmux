#!/bin/bash

#http://louiszhai.github.io/2017/09/30/tmux/#%E7%81%B5%E6%B4%BB%E7%9A%84%E9%85%8D%E7%BD%AE%E6%80%A7

# tell Tmux that outside terminal supports true color
# set-option -ga terminal-overrides ',xterm-kitty:cnorm=\E[?12h\E[?25h'
# set -g default-terminal "tmux-256color"
# set-option -g default-terminal "tmux-256color"

# set -g default-terminal "screen-256color"

set -g default-terminal "tmux-256color"
set -as terminal-features ",*:RGB"

setw -g mode-keys vi
set -sg escape-time 10
set -g status-interval 15

# https://dev.to/brandonwallace/make-your-tmux-status-line-100-better-with-bash-mgf

# 整个状态栏（status bar）是由以下部分组成的：
# status-left：状态栏左侧的内容，通常包括会话名和当前窗口名。
# window-status-current-format：定义当前窗口（活动窗口）在状态栏中的显示格式。
# window-status-format：定义非当前窗口（不活动窗口）在状态栏中的显示格式。
# status-right：状态栏右侧的内容，通常包括日期、时间等其他信息。

#I：窗口索引。每个窗口都有一个唯一的索引号，它可以帮助您在多个窗口之间快速切换。
#W：窗口名。这是窗口的名称，通常显示正在运行的程序或命令。
#S：会话名。这是当前 tmux 会话的名称。

#[fg=colour222,bg=colour238] 用于设置前景色和背景色

# set -g status off

set -g status-style fg=colour240,bg=default

# 其他设置保持不变
setw -g window-status-activity-style fg='colour154',bg='colour235',none
setw -g window-status-separator ''
setw -g window-status-style fg='colour121',bg='colour235',none
set -g status-left '#[fg=colour232,bg=colour154] #S #[fg=colour154,bg=colour238,nobold,nounderscore,noitalics]'
# set -g status-left ''

# 不显示非活动窗口
setw -g window-status-format ''

# 仅显示当前窗口的名称，不显示窗口索引
setw -g window-status-current-format '#[fg=colour222,bg=colour238] #W #[fg=colour238,bg=colour235]'

set -g status-right '#[fg=colour222,bg=default]#(~/dotfiles/tmux/scripts/agent_status.sh)#[fg=colour238,bg=colour235,nobold,nounderscore,noitalics]#[fg=colour222,bg=colour238] %Y-%m-%d %H:%M #[fg=colour154,bg=colour238,nobold,nounderscore,noitalics]'

# set -g default-command "reattach-to-user-namespace -l $SHELL"

set -g base-index 1      # 设置窗口的起始下标为1
set -g pane-base-index 1 # 设置面板的起始下标为1
setw -g automatic-rename off
setw -g allow-rename off

set -g history-limit 100000
set-option -g mouse on
set-option -g prefix2 ^ # 设置一个不常用的 ^ 键作为第二前缀，按键更快些

# https://github.com/3rd/image.nvim
set -gq allow-passthrough on
set -g visual-activity off

set-option -g focus-events on

# 根据当前活跃 pane 是否为 nvim/vim 自动切换状态栏（兼容 lig 包装层）
set-hook -g pane-focus-in {
    if -F '#{==:#{pane_current_command},lig}' {
        run-shell -b '$HOME/dotfiles/tmux/scripts/pane_cmd.sh sync-status #{pane_id} #{pane_pid} #{pane_current_command}'
    } {
        if -F '#{m/r:^(n?vim)$,#{pane_current_command}}' 'set status off' 'set status on'
    }
}
set-hook -g session-window-changed {
    if -F '#{==:#{pane_current_command},lig}' {
        run-shell -b '$HOME/dotfiles/tmux/scripts/pane_cmd.sh sync-status #{pane_id} #{pane_pid} #{pane_current_command}'
    } {
        if -F '#{m/r:^(n?vim)$,#{pane_current_command}}' 'set status off' 'set status on'
    }
}
set-hook -g client-session-changed {
    if -F '#{==:#{pane_current_command},lig}' {
        run-shell -b '$HOME/dotfiles/tmux/scripts/pane_cmd.sh sync-status #{pane_id} #{pane_pid} #{pane_current_command}'
    } {
        if -F '#{m/r:^(n?vim)$,#{pane_current_command}}' 'set status off' 'set status on'
    }
}
set-hook -g window-pane-changed {
    if -F '#{window_active}' {
        if -F '#{==:#{pane_current_command},lig}' {
            run-shell -b '$HOME/dotfiles/tmux/scripts/pane_cmd.sh sync-status #{pane_id} #{pane_pid} #{pane_current_command}'
        } {
            if -F '#{m/r:^(n?vim)$,#{pane_current_command}}' 'set status off' 'set status on'
        }
    }
}

# 同步当前活跃 pane 上下文（agent/copy/shell）给 Rime 自动切换中英文
set-hook -ga pane-focus-in 'run-shell -b "~/dotfiles/tmux/scripts/sync_rime_ctx.sh"'
set-hook -ga session-window-changed 'run-shell -b "~/dotfiles/tmux/scripts/sync_rime_ctx.sh"'
set-hook -ga client-session-changed 'run-shell -b "~/dotfiles/tmux/scripts/sync_rime_ctx.sh"'
set-hook -ga client-focus-in 'run-shell -b "~/dotfiles/tmux/scripts/sync_rime_ctx.sh"'
set-hook -ga window-pane-changed {
    if -F '#{&&:#{window_active},#{pane_active}}' {
        run-shell -b '~/dotfiles/tmux/scripts/sync_rime_ctx.sh'
    }
}
set-hook -ga pane-mode-changed {
    if -F '#{&&:#{window_active},#{pane_active}}' {
        run-shell -b '~/dotfiles/tmux/scripts/sync_rime_ctx.sh'
    }
}

# set -g @resurrect-strategy-vim 'session'
# set -g @resurrect-strategy-nvim 'session'

set -g @resurrect-save 'C-s'
set -g @resurrect-restore 'C-r'

# set -g @resurrect-processes 'vim nvim lvim'

set -g @continuum-save-interval '60'
set -g @continuum-restore 'on'
set -g @resurrect-capture-pane-contents 'off'

# tmux 状态栏消息仅持续约一秒：我可以延长它吗？
# set -g display-time 60
