SRC        := ~/dotfiles/claude
CODEBUDDY  := ~/.codebuddy
CLAUDE     := ~/.claude
CLAUDE_INT := ~/.claude-internal
CODEX      := ~/.codex
CODEX_INT  := ~/.codex-internal
AGY        := ~/.gemini/antigravity-cli
AGY_CFG    := ~/.gemini/config

# Helper: backup existing file/symlink then create new symlink
define link
	@test -f $(2) -o -L $(2) && mv $(2) $(2).bk || true
	ln -sf $(1) $(2)
endef

# Helper: deploy skills to target directory without deleting unmanaged dirs (e.g. ~/.codex/skills/.system)
define deploy_skills
	mkdir -p $(1)/skills
	find $(1)/skills -maxdepth 1 -type l ! -exec test -e {} \; -exec sh -c 'case "$$(readlink "$$1")" in *dotfiles/claude/skills/*) rm -f "$$1" ;; esac' _ {} \;
	stow -R skills -t $(1)/skills
endef

.PHONY: all codebuddy claude claude-internal codex codex-internal agy agy-sync-trust clean

# ─── Default ────────────────────────────────────────────────────
all: codebuddy claude claude-internal codex codex-internal agy

# ─── Codebuddy ──────────────────────────────────────────────────
codebuddy:
	$(call link,$(SRC)/rules.md,$(CODEBUDDY)/CODEBUDDY.md)
	$(call link,$(SRC)/mcp.json,$(CODEBUDDY)/mcp.json)
	$(call link,$(SRC)/settings.json,$(CODEBUDDY)/settings.json)
	$(call link,$(SRC)/lsp.json,$(CODEBUDDY)/.lsp.json)
	$(call deploy_skills,$(CODEBUDDY))

# ─── Claude ─────────────────────────────────────────────────────
claude:
	@mkdir -p $(CLAUDE)
	$(call link,$(SRC)/rules.md,$(CLAUDE)/CLAUDE.md)
	$(call deploy_skills,$(CLAUDE))

# ─── Claude Internal ───────────────────────────────────────────
claude-internal:
	$(call link,$(SRC)/rules.md,$(CLAUDE_INT)/CLAUDE.md)
	$(call deploy_skills,$(CLAUDE_INT))

# ─── Codex ──────────────────────────────────────────────────────
codex:
	@mkdir -p $(CODEX)
	$(call link,$(SRC)/rules.md,$(CODEX)/AGENTS.md)
	$(call link,$(SRC)/codex.toml,$(CODEX)/config.toml)
	$(call deploy_skills,$(CODEX))

# ─── Codex Internal ────────────────────────────────────────────
codex-internal:
	$(call link,$(SRC)/rules.md,$(CODEX_INT)/AGENTS.md)
	$(call link,$(SRC)/codex.toml,$(CODEX_INT)/config.toml)
	$(call deploy_skills,$(CODEX_INT))

# ─── Antigravity (agy) ─────────────────────────────────────────
agy-sync-trust:
	@python3 -c 'import json, pathlib, tomllib; \
	src = pathlib.Path("$(SRC)").expanduser(); \
	agy_src = src / "agy-settings.json"; \
	agy_cfg = pathlib.Path("$(AGY)/settings.json").expanduser(); \
	codex = tomllib.loads((src / "codex.toml").read_text("utf-8")); \
	trusted = {p for p, v in codex.get("projects", {}).items() if isinstance(v, dict) and v.get("trust_level") == "trusted"}; \
	trusted |= {p for f in (agy_src, agy_cfg) if f.exists() for p in json.loads(f.read_text("utf-8")).get("trustedWorkspaces", [])}; \
	merged = sorted(trusted); \
	update = lambda f: f.write_text(json.dumps({**json.loads(f.read_text("utf-8")), "trustedWorkspaces": merged}, indent=4, ensure_ascii=False) + "\n", "utf-8"); \
	update(agy_src); \
	agy_cfg.exists() and agy_cfg.resolve() != agy_src.resolve() and update(agy_cfg)'

agy: agy-sync-trust
	@mkdir -p $(AGY) $(AGY_CFG)
	$(call link,$(SRC)/agy-settings.json,$(AGY)/settings.json)
	$(call link,$(SRC)/agy-hooks.json,$(AGY_CFG)/hooks.json)
	$(call link,$(SRC)/rules.md,$(AGY_CFG)/GEMINI.md)
	$(call link,$(SRC)/mcp.json,$(AGY_CFG)/mcp_config.json)
	$(call deploy_skills,$(AGY_CFG))

# ─── Clean backups ──────────────────────────────────────────────
clean:
	rm -f $(CODEBUDDY)/CODEBUDDY.md.bk $(CODEBUDDY)/mcp.json.bk \
	      $(CODEBUDDY)/settings.json.bk $(CODEBUDDY)/.lsp.json.bk
	rm -f $(CLAUDE)/CLAUDE.md.bk
	rm -f $(CLAUDE_INT)/CLAUDE.md.bk
	rm -f $(CODEX)/AGENTS.md.bk $(CODEX)/config.toml.bk
	rm -f $(CODEX_INT)/AGENTS.md.bk $(CODEX_INT)/config.toml.bk
	rm -f $(AGY)/settings.json.bk $(AGY_CFG)/hooks.json.bk $(AGY_CFG)/GEMINI.md.bk $(AGY_CFG)/mcp_config.json.bk
