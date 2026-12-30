all:
	mkdir -p ~/.config/karabiner
	@test -f ~/.config/karabiner/karabiner.json -o -L ~/.config/karabiner/karabiner.json && mv ~/.config/karabiner/karabiner.json ~/.config/karabiner/karabiner.json.bk || true
	ln -sf ~/dotfiles/keyboard/karabiner.json ~/.config/karabiner/karabiner.json
