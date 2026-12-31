all:
	mkdir -p ~/.config/lig
	@test -f ~/.config/lig/config.toml -o -L ~/.config/lig/config.toml && mv ~/.config/lig/config.toml ~/.config/lig/config.toml.bk || true
	ln -sf ~/dotfiles/lig/config.toml ~/.config/lig/config.toml
