.PHONY: all brew links defaults rime

# 新机完整一键恢复（先安装软件与字体 -> 部署全部配置软链 -> 应用系统偏好 -> 安装魔改版鼠须管并恢复词库）
all: brew links defaults rime

brew:
	$(MAKE) -C mac all
	brew bundle --global

links:
	$(MAKE) -C zsh all
	$(MAKE) -C git all
	$(MAKE) -C kitty all
	$(MAKE) -C nvim all
	$(MAKE) -C tmux all
	$(MAKE) -C atuin all
	$(MAKE) -C lig all
	$(MAKE) -C lsd all
	$(MAKE) -C keyboard all
	$(MAKE) -C snipaste all
	$(MAKE) -C claude claude codex agy
	@if [ ! -d "$(HOME)/.tmux/plugins/tpm" ]; then \
		git clone https://github.com/tmux-plugins/tpm "$(HOME)/.tmux/plugins/tpm"; \
	fi

defaults:
	bash mac/defaults.sh

rime:
	$(MAKE) -C Rime install-squirrel
	$(MAKE) -C Rime bootstrap
