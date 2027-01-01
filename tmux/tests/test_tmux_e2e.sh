#!/bin/bash
set -euo pipefail

# End-to-end integration test against an isolated temporary tmux server.
# Does not touch the user's live tmux server or ~/.local/share/tmux/resurrect.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS_DIR="$ROOT_DIR/scripts"
RESURRECT_DIR_PLUGIN="${HOME}/.tmux/plugins/tmux-resurrect"

TMP_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/tmux-resurrect-e2e-XXXXXX")
SOCK="$TMP_ROOT/tmux.sock"
RESURRECT_DATA="$TMP_ROOT/resurrect"
LOG_FILE="$TMP_ROOT/agent.log"
mkdir -p "$RESURRECT_DATA"

cleanup() {
    tmux -S "$SOCK" kill-server >/dev/null 2>&1 || true
    rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

t() {
    tmux -S "$SOCK" "$@"
}

# Use a minimal interactive shell without user's ~/.zshrc so tests are fast and deterministic.
TEST_SHELL="/bin/sh"
SPACE_DIR="$TMP_ROOT/dir with  two spaces"
mkdir -p "$SPACE_DIR" "$TMP_ROOT/jce_push" "$TMP_ROOT/cnb_jce"

t -f /dev/null new-session -d -s "jce" -c "$SPACE_DIR" "$TEST_SHELL -i"
t set-option -g base-index 1
t set-option -g pane-base-index 1
t set-option -g default-command "$TEST_SHELL -i"
t set-option -g @resurrect-dir "$RESURRECT_DATA"
t set-option -g @resurrect-save-command-strategy "$SCRIPTS_DIR/resurrect_save_cmd.sh"
t set-option -g @resurrect-processes "false"
t set-option -g @resurrect-hook-post-save-all "$SCRIPTS_DIR/resurrect_hook_save.sh"
t set-option -g @resurrect-hook-post-restore-all "$SCRIPTS_DIR/resurrect_hook_restore.sh"
t move-window -s "=jce:0" -t "=jce:1"

t new-session -d -s "jce-push" -c "$TMP_ROOT/jce_push" "$TEST_SHELL -i"
t new-session -d -s "cnb-jce" -c "$TMP_ROOT/cnb_jce" "$TEST_SHELL -i"
t rename-window -t "=jce:1" "jce"
t rename-window -t "=jce-push:1" "jce-push"
t rename-window -t "=cnb-jce:1" "cnb-jce"

# Export TMUX pointing to our isolated server so tmux-resurrect scripts target it.
SERVER_PID=$(t display-message -p '#{pid}')
export TMUX="${SOCK},${SERVER_PID},0"
export TMUX_RESURRECT_LOG_FILE="$LOG_FILE"
export TMUX_RESURRECT_RESTORE_SYNC=1
export TMUX_RESURRECT_READY_MAX_STEPS=20
export TMUX_RESURRECT_READY_POLL_INTERVAL=0.1

echo "[1/5] Test save + incremental restore with session prefix collision (jce vs jce-push) and multi-space dir"
"$RESURRECT_DIR_PLUGIN/scripts/save.sh" quiet
test -f "$RESURRECT_DATA/last"

orig_jce_push_pane=$(t display-message -p -t "=jce-push:1.1" '#{pane_id}')
orig_cnb_jce_pane=$(t display-message -p -t "=cnb-jce:1.1" '#{pane_id}')

t kill-session -t "=jce"
if t has-session -t "=jce" 2>/dev/null; then
    echo "FAIL: jce should have been killed"
    exit 1
fi

"$RESURRECT_DIR_PLUGIN/scripts/restore.sh" >/dev/null 2>&1 || true

t has-session -t "=jce" || { echo "FAIL: jce was not restored despite jce-push existing"; exit 1; }
restored_dir=$(t display-message -p -t "=jce:1.1" '#{pane_current_path}')
real_space_dir=$(cd "$SPACE_DIR" && pwd -P)
real_restored_dir=$(cd "$restored_dir" && pwd -P)
[ "$real_restored_dir" = "$real_space_dir" ] || {
    echo "FAIL: multi-space dir mismatch: got '$real_restored_dir' want '$real_space_dir'"
    exit 1
}
[ "$(t display-message -p -t "=jce-push:1.1" '#{pane_id}')" = "$orig_jce_push_pane" ] || {
    echo "FAIL: jce-push pane changed"
    exit 1
}
[ "$(t display-message -p -t "=cnb-jce:1.1" '#{pane_id}')" = "$orig_cnb_jce_pane" ] || {
    echo "FAIL: cnb-jce pane changed"
    exit 1
}
echo "  PASS"

echo "[2/5] Test agent_state.sh conversationId capture and restored-state guard"
t new-session -d -s "agy_wait" -c "$TMP_ROOT" "$TEST_SHELL -i"
t new-window -d -t "=agy_wait:2" -n "agy_wait-shell" -c "$TMP_ROOT" "$TEST_SHELL -i"
t new-session -d -s "agy_run" -c "$TMP_ROOT" "$TEST_SHELL -i"

wait_pane=$(t display-message -p -t "=agy_wait:1.1" '#{pane_id}')
run_pane=$(t display-message -p -t "=agy_run:1.1" '#{pane_id}')

TMUX_PANE="$wait_pane" "$SCRIPTS_DIR/agent_state.sh" session_start <<< '{"conversationId":"conv-wait-111"}' >/dev/null
TMUX_PANE="$wait_pane" "$SCRIPTS_DIR/agent_state.sh" waiting <<< '{"conversationId":"conv-wait-111"}' >/dev/null
TMUX_PANE="$run_pane" "$SCRIPTS_DIR/agent_state.sh" pre_invocation <<< '{"conversationId":"conv-run-222"}' >/dev/null

[ "$(t display-message -p -t "$wait_pane" '#{@agent_conv_id}')" = "conv-wait-111" ] || {
    echo "FAIL: @agent_conv_id not captured on agy_wait"
    exit 1
}
[ "$(t display-message -p -t "$wait_pane" '#{@agent_state}')" = "waiting" ] || {
    echo "FAIL: @agent_state not set to waiting"
    exit 1
}
echo "  PASS"

echo "[3/5] Test post-restore hook: window state restoration, restored guard, suffix-safe idempotency, and send-keys"
# Reset window options to simulate freshly recreated windows
t set-option -wu -t "=agy_wait:1" @agent_state
t set-option -wu -t "=agy_wait:1" @agent_state_ts
t set-option -wu -t "=agy_run:1" @agent_state
t set-option -wu -t "=agy_run:1" @agent_state_ts
t set-option -pu -t "$wait_pane" @agent_conv_id

m_wait="$TMP_ROOT/wait.marker"
m_jce="$TMP_ROOT/jce.marker"
m_cnb="$TMP_ROOT/cnb.marker"

cat > "$RESURRECT_DATA/agent_state.tsv" <<EOF
pane	agy_wait	1	1	agy	conv-wait-111	touch '$m_wait'
pane	agy_run	1	1	agy	conv-run-222	true
pane	jce	1	1	nvim		touch '$m_jce'
pane	cnb-jce	1	1	codex	cid-1	touch '$m_cnb'
window	agy_wait	1	waiting	1700000123	
window	agy_wait	2			1
window	agy_run	1	running	1700000456	
EOF

# Mark cnb-jce:1:1 as pre-existing, but NOT jce:1:1 (tests exact tab-delimited matching!)
d=$'\t'
TMUX_RESURRECT_EXISTING_PANES="${d}cnb-jce:1:1${d}" \
    "$SCRIPTS_DIR/resurrect_hook_restore.sh"

# Wait briefly for shell command execution inside panes
sleep 0.5

[ "$(t display-message -p -t "=agy_wait:1" '#{@agent_state}')" = "waiting" ] || {
    echo "FAIL: agy_wait @agent_state not restored to waiting"
    exit 1
}
[ "$(t display-message -p -t "=agy_wait:1" '#{@agent_state_ts}')" = "1700000123" ] || {
    echo "FAIL: agy_wait @agent_state_ts not preserved"
    exit 1
}
[ "$(t display-message -p -t "=agy_wait:1" '#{@agent_state_restored}')" = "1" ] || {
    echo "FAIL: @agent_state_restored flag missing"
    exit 1
}
[ "$(t display-message -p -t "$wait_pane" '#{@agent_conv_id}')" = "conv-wait-111" ] || {
    echo "FAIL: @agent_conv_id not pre-populated on restored pane"
    exit 1
}
[ "$(t display-message -p -t "=agy_wait:2" '#{@is_companion}')" = "1" ] || {
    echo "FAIL: @is_companion not restored on agy_wait:2"
    exit 1
}
[ "$(t display-message -p -t "=agy_run:1" '#{@agent_state}')" = "idle" ] || {
    echo "FAIL: interrupted running state should downgrade to idle"
    exit 1
}
[ -f "$m_wait" ] || { echo "FAIL: agy_wait command was not executed"; exit 1; }
[ -f "$m_jce" ] || { echo "FAIL: jce command was skipped (suffix collision bug!)"; exit 1; }
[ ! -f "$m_cnb" ] || { echo "FAIL: pre-existing cnb-jce should NOT have executed restore command"; exit 1; }

# Now simulate restored agy firing SessionStart: waiting must NOT be wiped to idle!
TMUX_PANE="$wait_pane" "$SCRIPTS_DIR/agent_state.sh" session_start <<< '{"conversationId":"conv-wait-111"}' >/dev/null
[ "$(t display-message -p -t "=agy_wait:1" '#{@agent_state}')" = "waiting" ] || {
    echo "FAIL: session_start wiped restored waiting state"
    exit 1
}
[ -z "$(t display-message -p -t "=agy_wait:1" '#{@agent_state_restored}')" ] || {
    echo "FAIL: @agent_state_restored should be cleared after first session_start"
    exit 1
}
# Subsequent PreInvocation transitions normally to running
TMUX_PANE="$wait_pane" "$SCRIPTS_DIR/agent_state.sh" pre_invocation <<< '{"conversationId":"conv-wait-111"}' >/dev/null
[ "$(t display-message -p -t "=agy_wait:1" '#{@agent_state}')" = "running" ] || {
    echo "FAIL: pre_invocation did not transition to running"
    exit 1
}
echo "  PASS"

echo "[4/5] Test live save command strategy on real running child process"
# Run a benign long-lived command in jce:1.1 and verify save.sh captures full command without truncation
t send-keys -t "=jce:1.1" "sleep 30" C-m
sleep 0.3
jce_pid=$(t display-message -p -t "=jce:1.1" '#{pane_pid}')
captured=$("$SCRIPTS_DIR/resurrect_save_cmd.sh" "$jce_pid")
[ "$captured" = "sleep 30" ] || {
    echo "FAIL: expected 'sleep 30', got '$captured'"
    exit 1
}
echo "  PASS"

echo "[5/5] Test concurrent save.sh invocations never leave a dangling 'last' symlink"
"$RESURRECT_DIR_PLUGIN/scripts/save.sh" quiet &
p1=$!
"$RESURRECT_DIR_PLUGIN/scripts/save.sh" quiet &
p2=$!
wait "$p1" "$p2"
[ -f "$RESURRECT_DATA/last" ] && [ -s "$RESURRECT_DATA/last" ] || {
    echo "FAIL: concurrent save broke 'last' symlink"
    exit 1
}
echo "  PASS"

echo "ALL E2E TESTS PASSED!"
