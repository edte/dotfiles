all:
	mkdir -p ~/.config/lsd
	@test -f ~/.config/lsd/config.yaml -o -L ~/.config/lsd/config.yaml && mv ~/.config/lsd/config.yaml ~/.config/lsd/config.yaml.bk || true
	ln -sf ~/dotfiles/lsd/config.yaml ~/.config/lsd/config.yaml
