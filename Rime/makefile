RIME_HOME := $(HOME)/Library/Rime
REPO_DIR := $(CURDIR)
SQUIRREL := /Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel
RIME_DICT_MANAGER := /Library/Input Methods/Squirrel.app/Contents/MacOS/rime_dict_manager
USER_DICT := moran
FIXED_USER_DICT := moran_fixed_simp.txt
LAUNCH_AGENT_LABEL := com.edte.rime-userdb-backup
LAUNCH_AGENT_SRC := launchd/$(LAUNCH_AGENT_LABEL).plist
LAUNCH_AGENT_DST := $(HOME)/Library/LaunchAgents/$(LAUNCH_AGENT_LABEL).plist
INPUT_ANALYZE_DIR := $(HOME)/code/input-analyze
INPUT_ANALYZE_REPO := https://github.com/edte/input-analyze.git
INPUT_ANALYZE_LABEL := com.edte.input-analyze-sync
INPUT_ANALYZE_SRC := launchd/$(INPUT_ANALYZE_LABEL).plist
INPUT_ANALYZE_DST := $(HOME)/Library/LaunchAgents/$(INPUT_ANALYZE_LABEL).plist
SQUIRREL_DIR := $(HOME)/code/squirrel
SQUIRREL_REPO := https://github.com/edte/squirrel.git
SQUIRREL_PKG_URL := https://github.com/edte/squirrel/releases/latest/download/Squirrel.pkg

.PHONY: all bootstrap install-squirrel build-squirrel userdb restore-userdb install-userdb-timer uninstall-userdb-timer sync sync-rime sync-input-analyze setup-input-analyze install-input-analyze-timer uninstall-input-analyze-timer

bootstrap: all restore-userdb install-userdb-timer

install-squirrel:
	@set -e; \
	tmp_dir="$$(mktemp -d)"; \
	trap 'rm -rf "$$tmp_dir"' EXIT; \
	pkg="$$tmp_dir/Squirrel.pkg"; \
	curl -fsSL "$(SQUIRREL_PKG_URL)" -o "$$pkg"; \
	sudo installer -pkg "$$pkg" -target /

build-squirrel:
	@set -e; \
	if [ -d "$(SQUIRREL_DIR)/.git" ]; then \
		git -C "$(SQUIRREL_DIR)" pull --ff-only; \
	elif [ -e "$(SQUIRREL_DIR)" ]; then \
		echo "error: $(SQUIRREL_DIR) exists but is not a git repository" >&2; \
		exit 1; \
	else \
		mkdir -p "$(dir $(SQUIRREL_DIR))"; \
		git clone "$(SQUIRREL_REPO)" "$(SQUIRREL_DIR)"; \
	fi; \
	cd "$(SQUIRREL_DIR)" && \
	SQUIRREL_BUNDLED_RECIPES="lotem/rime-octagram-data lotem/rime-octagram-data@hant" ./action-install.sh
	$(MAKE) -C "$(SQUIRREL_DIR)" install

all:
	mkdir -p "$(RIME_HOME)"
	stow . -t "$(RIME_HOME)"
	$(MAKE) setup-input-analyze
	$(MAKE) install-input-analyze-timer
	@if [ -x "$(SQUIRREL)" ]; then "$(SQUIRREL)" --reload || true; fi


userdb:
	@set -e; \
	mkdir -p "sync/current"; \
	if [ -d "$(RIME_HOME)/$(USER_DICT).userdb" ]; then \
		base_tmp="$${TMPDIR:-/tmp}"; \
		work=$$(mktemp -d "$${base_tmp%/}/rime-userdb.XXXXXX"); \
		trap 'rm -rf "$$work"' EXIT; \
		mkdir -p "$$work/rime" "$$work/sync"; \
		printf 'installation_id: current\nsync_dir: "%s/sync"\n' "$$work" > "$$work/rime/installation.yaml"; \
		cp -R "$(RIME_HOME)/$(USER_DICT).userdb" "$$work/rime/$(USER_DICT).userdb"; \
		rm -f "$$work/rime/$(USER_DICT).userdb/LOCK"; \
		(cd "$$work/rime" && "$(RIME_DICT_MANAGER)" -b "$(USER_DICT)"); \
		tmp_out="$$work/sync/current/$(USER_DICT).userdb.txt"; \
		test -s "$$tmp_out"; \
		cp "$$tmp_out" "sync/current/$(USER_DICT).userdb.txt.tmp"; \
		mv "sync/current/$(USER_DICT).userdb.txt.tmp" "sync/current/$(USER_DICT).userdb.txt"; \
		echo "wrote sync/current/$(USER_DICT).userdb.txt"; \
	fi; \
	if [ -f "$(RIME_HOME)/$(FIXED_USER_DICT)" ]; then \
		cp "$(RIME_HOME)/$(FIXED_USER_DICT)" "sync/current/$(FIXED_USER_DICT)"; \
		echo "wrote sync/current/$(FIXED_USER_DICT)"; \
	fi

restore-userdb:
	"$(SQUIRREL)" --quit || true
	sleep 1
	@for file in sync/current/*.userdb.txt; do \
		[ -f "$$file" ] || continue; \
		(cd "$(RIME_HOME)" && "$(RIME_DICT_MANAGER)" -r "$(REPO_DIR)/$$file"); \
	done
	@if [ -f "sync/current/$(FIXED_USER_DICT)" ]; then \
		cp "sync/current/$(FIXED_USER_DICT)" "$(RIME_HOME)/$(FIXED_USER_DICT)"; \
		echo "restored $(RIME_HOME)/$(FIXED_USER_DICT)"; \
	fi
	@if [ -x "$(SQUIRREL)" ]; then "$(SQUIRREL)" --reload || true; fi

install-userdb-timer:
	@set -e; \
	mkdir -p "$(HOME)/Library/LaunchAgents" "$(HOME)/Library/Logs"; \
	tmp_plist="$$(mktemp)"; \
	trap 'rm -f "$$tmp_plist"' EXIT; \
	sed "s|/Users/edte|$(HOME)|g" "$(LAUNCH_AGENT_SRC)" > "$$tmp_plist"; \
	plutil -lint "$$tmp_plist" >/dev/null; \
	launchctl bootout "gui/$$(id -u)/$(LAUNCH_AGENT_LABEL)" 2>/dev/null || true; \
	launchctl bootout "gui/$$(id -u)" "$(LAUNCH_AGENT_DST)" 2>/dev/null || true; \
	install -m 644 "$$tmp_plist" "$(LAUNCH_AGENT_DST)"; \
	launchctl bootstrap "gui/$$(id -u)" "$(LAUNCH_AGENT_DST)"; \
	launchctl enable "gui/$$(id -u)/$(LAUNCH_AGENT_LABEL)"; \
	echo "installed $(LAUNCH_AGENT_LABEL)"

uninstall-userdb-timer:
	@set -e; \
	launchctl bootout "gui/$$(id -u)/$(LAUNCH_AGENT_LABEL)" 2>/dev/null || true; \
	launchctl bootout "gui/$$(id -u)" "$(LAUNCH_AGENT_DST)" 2>/dev/null || true; \
	rm -f "$(LAUNCH_AGENT_DST)"; \
	echo "uninstalled $(LAUNCH_AGENT_LABEL)"

sync: sync-rime sync-input-analyze

sync-rime: userdb
	@set -e; \
	if [ -n "$$(git status --porcelain -- .)" ]; then \
		git add -- .; \
		git commit -m "chore(rime): sync $$(date '+%Y-%m-%d %H:%M')" -- .; \
	fi; \
	if ! git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then \
		exit 0; \
	fi; \
	git fetch --quiet; \
	behind="$$(git rev-list --count 'HEAD..@{u}')"; \
	if [ "$$behind" -gt 0 ]; then \
		if ! git rebase '@{u}'; then \
			git rebase --abort >/dev/null 2>&1 || true; \
			echo "sync-rime failed: could not rebase onto upstream" >&2; \
			exit 1; \
		fi; \
	fi; \
	ahead="$$(git rev-list --count '@{u}..HEAD')"; \
	if [ "$$ahead" -gt 0 ]; then \
		git push; \
	fi

sync-input-analyze:
	sh "$(INPUT_ANALYZE_DIR)/sync.sh"

setup-input-analyze:
	@set -e; \
	if [ -d "$(INPUT_ANALYZE_DIR)/.git" ]; then \
		echo "input-analyze already exists at $(INPUT_ANALYZE_DIR), skipping clone"; \
	elif [ -e "$(INPUT_ANALYZE_DIR)" ]; then \
		echo "error: $(INPUT_ANALYZE_DIR) exists but is not a git repository" >&2; \
		exit 1; \
	else \
		mkdir -p "$(dir $(INPUT_ANALYZE_DIR))"; \
		git clone "$(INPUT_ANALYZE_REPO)" "$(INPUT_ANALYZE_DIR)"; \
	fi

install-input-analyze-timer:
	@set -e; \
	mkdir -p "$(HOME)/Library/LaunchAgents" "$(HOME)/Library/Logs"; \
	tmp_plist="$$(mktemp)"; \
	trap 'rm -f "$$tmp_plist"' EXIT; \
	sed "s|/Users/edte|$(HOME)|g" "$(INPUT_ANALYZE_SRC)" > "$$tmp_plist"; \
	plutil -lint "$$tmp_plist" >/dev/null; \
	launchctl bootout "gui/$$(id -u)/$(INPUT_ANALYZE_LABEL)" 2>/dev/null || true; \
	launchctl bootout "gui/$$(id -u)" "$(INPUT_ANALYZE_DST)" 2>/dev/null || true; \
	install -m 644 "$$tmp_plist" "$(INPUT_ANALYZE_DST)"; \
	launchctl bootstrap "gui/$$(id -u)" "$(INPUT_ANALYZE_DST)"; \
	launchctl enable "gui/$$(id -u)/$(INPUT_ANALYZE_LABEL)"; \
	echo "installed $(INPUT_ANALYZE_LABEL)"

uninstall-input-analyze-timer:
	@set -e; \
	launchctl bootout "gui/$$(id -u)/$(INPUT_ANALYZE_LABEL)" 2>/dev/null || true; \
	launchctl bootout "gui/$$(id -u)" "$(INPUT_ANALYZE_DST)" 2>/dev/null || true; \
	rm -f "$(INPUT_ANALYZE_DST)"; \
	echo "uninstalled $(INPUT_ANALYZE_LABEL)"
