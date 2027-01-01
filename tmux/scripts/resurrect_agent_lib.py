#!/usr/bin/env python3
"""Helper utilities for tmux-resurrect agent/editor (agy, codex, nvim) save & restore."""

import glob
import os
import re
import shlex
import sqlite3
import subprocess
import sys
from datetime import datetime

CODEX_VALUE_FLAGS = {
    "-c", "--config",
    "--enable", "--disable",
    "--remote", "--remote-auth-token-env",
    "--env",
    "-i", "--image",
    "-m", "--model",
    "--local-provider",
    "-p", "--profile",
    "-s", "--sandbox",
    "-C", "--cd",
    "--add-dir",
    "-a", "--ask-for-approval",
}

AGY_RESUME_FLAGS = {"--resume", "--conversation", "-r"}
AGY_CONTINUE_FLAGS = {"--continue", "-c"}


def _split_cmd(full_args: str) -> list[str]:
    text = (full_args or "").strip()
    if not text:
        return []
    try:
        return shlex.split(text)
    except ValueError:
        return text.split()


def classify_command(ucomm: str, full_args: str) -> str:
    """Return 'agy', 'codex', 'nvim', or '' for unsupported/idle commands."""
    u = (ucomm or "").strip()
    tokens = _split_cmd(full_args)
    base0 = os.path.basename(tokens[0]) if tokens else ""

    if u == "agy" or base0 == "agy":
        return "agy"

    if (
        u == "codex"
        or u.startswith("codex-")
        or base0 == "codex"
        or base0.startswith("codex-")
    ):
        return "codex"

    if u == "node" and len(tokens) >= 2:
        for tok in tokens[1:4]:
            b = os.path.basename(tok)
            if b == "codex" or b.startswith("codex-") or b.startswith("codex."):
                return "codex"

    if u in ("nvim", "vim") or base0 in ("nvim", "vim"):
        return "nvim"

    return ""


def extract_agy_conv_id(full_args: str) -> str:
    """Extract conversation ID from agy command line if --resume/-r/--conversation is present."""
    tokens = _split_cmd(full_args)
    i = 1
    while i < len(tokens):
        tok = tokens[i]
        if tok in AGY_RESUME_FLAGS:
            if i + 1 < len(tokens):
                return tokens[i + 1]
            return ""
        for flag in ("--resume=", "--conversation="):
            if tok.startswith(flag):
                return tok[len(flag):]
        i += 1
    return ""


def build_agy_restore_cmd(full_args: str, conv_id: str) -> str:
    """Build shell command to restore agy (prefixed with 'command' to bypass zsh alias duplication)."""
    tokens = _split_cmd(full_args)
    kept: list[str] = []
    i = 1
    while i < len(tokens):
        tok = tokens[i]
        if tok in AGY_RESUME_FLAGS:
            i += 2
            continue
        if tok.startswith("--resume=") or tok.startswith("--conversation="):
            i += 1
            continue
        if tok in AGY_CONTINUE_FLAGS:
            i += 1
            continue
        kept.append(tok)
        i += 1

    out = ["command", "agy", *kept]
    if conv_id:
        out.extend(["--resume", conv_id])
    return shlex.join(out)


def _parse_codex_tokens(full_args: str) -> tuple[str, list[str], bool, str, bool]:
    """Return (bin_name, flags, has_resume, session_id, has_last)."""
    tokens = _split_cmd(full_args)
    if not tokens:
        return "codex", [], False, "", False

    base0 = os.path.basename(tokens[0])
    if base0 == "node":
        bin_name = "codex"
        start_idx = 1
        while start_idx < len(tokens) and not tokens[start_idx].startswith("-"):
            b = os.path.basename(tokens[start_idx])
            start_idx += 1
            if b == "codex" or b.startswith("codex-") or b.startswith("codex."):
                break
    else:
        bin_name = base0 if (base0 == "codex" or base0.startswith("codex-")) else "codex"
        start_idx = 1

    flags: list[str] = []
    has_resume = False
    session_id = ""
    has_last = False

    i = start_idx
    while i < len(tokens):
        tok = tokens[i]
        if tok == "--":
            break
        if not has_resume and tok == "resume":
            has_resume = True
            i += 1
            continue
        if tok == "--last":
            has_last = True
            i += 1
            continue
        if tok in CODEX_VALUE_FLAGS:
            flags.append(tok)
            if i + 1 < len(tokens):
                flags.append(tokens[i + 1])
                i += 2
            else:
                i += 1
            continue
        if tok.startswith("-"):
            flags.append(tok)
            i += 1
            continue
        if has_resume and not session_id:
            session_id = tok
        i += 1

    return bin_name, flags, has_resume, session_id, has_last


def extract_codex_session_info(full_args: str) -> tuple[str, bool]:
    """Return (session_id, has_resume_subcommand) from codex command line."""
    _, _, has_resume, session_id, _ = _parse_codex_tokens(full_args)
    return session_id, has_resume


def _find_latest_codex_state_db(codex_home: str) -> str:
    pattern = os.path.join(os.path.expanduser(codex_home), "state_*.sqlite")
    candidates = glob.glob(pattern)
    if not candidates:
        return ""

    def _ver(path: str) -> tuple[int, float]:
        name = os.path.basename(path)
        m = re.match(r"state_(\d+)\.sqlite$", name)
        num = int(m.group(1)) if m else -1
        try:
            mtime = os.path.getmtime(path)
        except OSError:
            mtime = 0.0
        return (num, mtime)

    candidates.sort(key=_ver, reverse=True)
    return candidates[0]


def lookup_codex_thread_id(
    cwd: str, min_updated_at: int = 0, codex_home: str = "~/.codex"
) -> str:
    """Find the most recent unarchived Codex thread ID for cwd (read-only sqlite lookup)."""
    if not cwd:
        return ""
    db_path = _find_latest_codex_state_db(codex_home)
    if not db_path:
        return ""

    norm_cwd = os.path.normpath(cwd)
    real_cwd = os.path.realpath(norm_cwd)
    cwds = list({norm_cwd, real_cwd})

    conn = None
    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=1.0)
        placeholders = ",".join("?" for _ in cwds)
        sql = (
            f"SELECT id FROM threads "
            f"WHERE archived = 0 AND cwd IN ({placeholders}) AND updated_at >= ? "
            f"ORDER BY updated_at DESC LIMIT 1"
        )
        row = conn.execute(sql, (*cwds, int(min_updated_at))).fetchone()
        return row[0] if row and row[0] else ""
    except sqlite3.Error:
        return ""
    finally:
        if conn is not None:
            conn.close()


def build_codex_restore_cmd(full_args: str, session_id: str) -> str:
    """Build shell command to restore codex (prefixed with 'command' to bypass zsh alias duplication)."""
    bin_name, flags, has_resume, orig_sid, has_last = _parse_codex_tokens(full_args)
    target_sid = session_id or orig_sid

    if target_sid:
        return shlex.join(["command", bin_name, "resume", *flags, target_sid])
    if has_resume or has_last:
        return shlex.join(["command", bin_name, "resume", *flags, "--last"])
    return shlex.join(["command", bin_name, *flags])


def build_nvim_restore_cmd(full_args: str) -> str:
    """Build shell command to restore nvim/vim (normalized binary, stripped --embed)."""
    tokens = _split_cmd(full_args)
    if not tokens:
        return "command nvim"

    base0 = os.path.basename(tokens[0])
    bin_name = "vim" if base0 == "vim" else "nvim"
    kept = [tok for tok in tokens[1:] if tok != "--embed"]
    return shlex.join(["command", bin_name, *kept])


def build_restore_cmd(kind: str, full_args: str, conv_id: str) -> str:
    if kind == "agy":
        return build_agy_restore_cmd(full_args, conv_id)
    if kind == "codex":
        return build_codex_restore_cmd(full_args, conv_id)
    if kind == "nvim":
        return build_nvim_restore_cmd(full_args)
    return ""


def _proc_start_epoch(pid: str) -> int:
    if not pid or not pid.isdigit():
        return 0
    try:
        env = dict(os.environ, LC_ALL="C")
        out = subprocess.check_output(
            ["ps", "-o", "lstart=", "-p", pid],
            stderr=subprocess.DEVNULL,
            text=True,
            env=env,
        ).strip()
        if not out:
            return 0
        normalized = " ".join(out.split())
        dt = datetime.strptime(normalized, "%a %b %d %H:%M:%S %Y")
        return int(dt.timestamp())
    except Exception:
        return 0


def build_state_lines(
    panes_text: str,
    windows_text: str,
    resolved_text: str,
    codex_home: str = "~/.codex",
    proc_start_fn=_proc_start_epoch,
) -> tuple[list[str], int, int]:
    """Generate TSV lines for agent_state.tsv from tmux pane/window/ps snapshots."""
    resolved_by_pid: dict[str, tuple[str, str, str]] = {}
    for line in resolved_text.splitlines():
        if not line:
            continue
        parts = line.split("\t")
        if len(parts) < 4:
            parts.extend([""] * (4 - len(parts)))
        resolved_by_pid[parts[0]] = (parts[1], parts[2], parts[3])

    out_lines: list[str] = []
    agy_windows: set[tuple[str, str]] = set()
    pane_count = 0
    window_count = 0

    for line in panes_text.splitlines():
        if not line:
            continue
        parts = line.split("|", 6)
        if len(parts) < 7:
            continue
        grouped, sess, win, pane, pid, conv_id, cwd = parts
        if grouped == "1" or not pid:
            continue

        fg_pid, ucomm, full_args = resolved_by_pid.get(pid, ("", "", ""))
        kind = classify_command(ucomm, full_args)
        if not kind:
            continue

        final_conv_id = ""
        if kind == "agy":
            final_conv_id = conv_id or extract_agy_conv_id(full_args)
            agy_windows.add((sess, win))
        elif kind == "codex":
            arg_sid, has_resume = extract_codex_session_info(full_args)
            final_conv_id = arg_sid or conv_id
            if not final_conv_id:
                start_ts = 0 if has_resume else proc_start_fn(fg_pid)
                min_ts = 0 if has_resume else max(0, start_ts - 10)
                final_conv_id = lookup_codex_thread_id(
                    cwd, min_updated_at=min_ts, codex_home=codex_home
                )

        restore_cmd = build_restore_cmd(kind, full_args, final_conv_id)
        if not restore_cmd:
            continue

        out_lines.append(
            "\t".join(["pane", sess, win, pane, kind, final_conv_id, restore_cmd])
        )
        pane_count += 1

    for line in windows_text.splitlines():
        if not line:
            continue
        parts = line.split("|", 5)
        if len(parts) < 6:
            continue
        grouped, sess, win, a_state, a_ts, is_comp = parts
        if grouped == "1":
            continue

        if (sess, win) not in agy_windows:
            a_state = ""
            a_ts = ""

        if a_state or is_comp == "1":
            out_lines.append(
                "\t".join(["window", sess, win, a_state, a_ts, is_comp])
            )
            window_count += 1

    return out_lines, pane_count, window_count


def _cli() -> int:
    if len(sys.argv) < 2:
        return 1
    action = sys.argv[1]

    if action == "save-snapshot":
        # Args: save-snapshot <panes_file> <windows_file> <resolved_file> <out_file> [codex_home]
        if len(sys.argv) < 6:
            return 1
        panes_file, windows_file, resolved_file, out_file = sys.argv[2:6]
        codex_home = sys.argv[6] if len(sys.argv) > 6 and sys.argv[6] else os.environ.get("CODEX_HOME", "~/.codex")
        with open(panes_file, "r", encoding="utf-8", errors="replace") as f:
            panes_text = f.read()
        with open(windows_file, "r", encoding="utf-8", errors="replace") as f:
            windows_text = f.read()
        with open(resolved_file, "r", encoding="utf-8", errors="replace") as f:
            resolved_text = f.read()

        lines, pane_cnt, win_cnt = build_state_lines(
            panes_text, windows_text, resolved_text, codex_home=codex_home
        )
        with open(out_file, "w", encoding="utf-8") as f:
            if lines:
                f.write("\n".join(lines) + "\n")
        print(f"{pane_cnt}\t{win_cnt}")
        return 0

    if action == "build-cmd":
        kind = sys.argv[2] if len(sys.argv) > 2 else ""
        full_args = sys.argv[3] if len(sys.argv) > 3 else ""
        conv_id = sys.argv[4] if len(sys.argv) > 4 else ""
        print(build_restore_cmd(kind, full_args, conv_id))
        return 0

    return 1


if __name__ == "__main__":
    raise SystemExit(_cli())
