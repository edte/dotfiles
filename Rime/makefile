RIME_HOME := /Users/edte/Library/Rime
REPO_DIR := $(CURDIR)
SQUIRREL := /Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel
RIME_DICT_MANAGER := /Library/Input Methods/Squirrel.app/Contents/MacOS/rime_dict_manager
USER_DICT := moran
FIXED_USER_DICT := moran_fixed_simp.txt
TMP_SYNC_DIR := tmp
LAUNCH_AGENT_LABEL := com.edte.rime-userdb-backup
LAUNCH_AGENT_SRC := launchd/$(LAUNCH_AGENT_LABEL).plist
LAUNCH_AGENT_DST := $(HOME)/Library/LaunchAgents/$(LAUNCH_AGENT_LABEL).plist

.PHONY: all bootstrap userdb restore-userdb install-userdb-timer uninstall-userdb-timer

bootstrap: all restore-userdb

all:
	mkdir -p $(RIME_HOME)
	stow . -t $(RIME_HOME)


userdb:
	@set -e; \
	mkdir -p "sync/current"; \
	if [ -d "$(RIME_HOME)/$(USER_DICT).userdb" ]; then \
		tmp_out="$(TMP_SYNC_DIR)/current/$(USER_DICT).userdb.txt"; \
		rm -rf "$(TMP_SYNC_DIR)/current"; \
		if pgrep -x Squirrel >/dev/null 2>&1; then \
			"$(SQUIRREL)" --sync; \
			prev_size=0; \
			i=0; \
			while [ "$$i" -lt 15 ]; do \
				if [ -s "$$tmp_out" ]; then \
					size=$$(wc -c < "$$tmp_out" | tr -d ' '); \
					if [ "$$size" -eq "$$prev_size" ] && [ "$$size" -gt 0 ]; then \
						break; \
					fi; \
					prev_size=$$size; \
				fi; \
				sleep 1; \
				i=$$((i + 1)); \
			done; \
			if [ ! -s "$$tmp_out" ]; then \
				echo "timed out waiting for $$tmp_out" >&2; \
				exit 1; \
			fi; \
		else \
			(cd "$(RIME_HOME)" && "$(RIME_DICT_MANAGER)" -b "$(USER_DICT)"); \
		fi; \
		cp "$$tmp_out" "sync/current/$(USER_DICT).userdb.txt"; \
		rm -rf "$(TMP_SYNC_DIR)/current"; \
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

install-userdb-timer:
	@set -e; \
	mkdir -p "$(HOME)/Library/LaunchAgents"; \
	plutil -lint "$(LAUNCH_AGENT_SRC)" >/dev/null; \
	launchctl bootout "gui/$$(id -u)/$(LAUNCH_AGENT_LABEL)" 2>/dev/null || true; \
	launchctl bootout "gui/$$(id -u)" "$(LAUNCH_AGENT_DST)" 2>/dev/null || true; \
	install -m 644 "$(LAUNCH_AGENT_SRC)" "$(LAUNCH_AGENT_DST)"; \
	launchctl bootstrap "gui/$$(id -u)" "$(LAUNCH_AGENT_DST)"; \
	launchctl enable "gui/$$(id -u)/$(LAUNCH_AGENT_LABEL)"; \
	echo "installed $(LAUNCH_AGENT_LABEL)"

uninstall-userdb-timer:
	@set -e; \
	launchctl bootout "gui/$$(id -u)/$(LAUNCH_AGENT_LABEL)" 2>/dev/null || true; \
	launchctl bootout "gui/$$(id -u)" "$(LAUNCH_AGENT_DST)" 2>/dev/null || true; \
	rm -f "$(LAUNCH_AGENT_DST)"; \
	echo "uninstalled $(LAUNCH_AGENT_LABEL)"
