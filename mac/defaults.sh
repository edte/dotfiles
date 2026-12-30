#!/usr/bin/env bash
set -euo pipefail

# 键盘重复速度（Vim 手感）
defaults write -g KeyRepeat -int 1
defaults write -g InitialKeyRepeat -int 10
defaults write -g ApplePressAndHoldEnabled -bool false

# 触控板轻点点击 & 关闭自然滚动
defaults write com.apple.AppleMultitouchTrackpad Clicking -bool true
defaults write -g com.apple.swipescrolldirection -bool false

# Dock 自动隐藏 & 极小图标
defaults write com.apple.dock autohide -bool true
defaults write com.apple.dock tilesize -int 17

# Finder 显示隐藏文件与扩展名
defaults write com.apple.finder AppleShowAllFiles -bool true
defaults write -g AppleShowAllExtensions -bool true

killall Dock Finder 2>/dev/null || true
echo "macOS 系统偏好已应用（键盘重复速度可能需要注销或重启后生效）。"
