all:
	mkdir -p ~/.snipaste
	@test -f ~/.snipaste/config.ini -o -L ~/.snipaste/config.ini && mv ~/.snipaste/config.ini ~/.snipaste/config.ini.bk || true
	ln -sf ~/dotfiles/snipaste/config.ini ~/.snipaste/config.ini
