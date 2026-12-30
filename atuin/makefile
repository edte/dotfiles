all:
	mkdir -p ~/.config/atuin
	@test -f ~/.config/atuin/config.toml -o -L ~/.config/atuin/config.toml && mv ~/.config/atuin/config.toml ~/.config/atuin/config.toml.bk || true
	ln -sf ~/dotfiles/atuin/config.toml ~/.config/atuin/config.toml
