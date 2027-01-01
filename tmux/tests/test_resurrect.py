#!/usr/bin/env python3
"""Unit tests for tmux-resurrect lig penetration and agy/codex/nvim save/restore."""

import os
import sqlite3
import subprocess
import sys
import tempfile
import unittest

SCRIPTS_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "scripts"))
sys.path.insert(0, SCRIPTS_DIR)

import resurrect_agent_lib as lib  # noqa: E402

SAVE_CMD_SCRIPT = os.path.join(SCRIPTS_DIR, "resurrect_save_cmd.sh")


class TestResurrectSaveCmd(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.ps_file = os.path.join(self.tmpdir.name, "ps.snap")
        # Synthetic ps snapshot covering:
        # 100: idle zsh
        # 200: zsh -> 201 agy
        # 300: lig -> 301 zsh (idle)
        # 400: lig -> 401 zsh -> 402 agy
        # 500: lig -> 501 zsh -> 502 nvim -> 503 nvim --embed
        # 600: zsh -> 601 lig -> 602 zsh -> 603 codex (long args)
        # 700: zsh -> 701 dead pgid leader (pgid 750) -> 751 codex-internal
        snapshot = "\n".join([
            "  100     1   100   100 zsh",
            "  200     1   200   201 zsh",
            "  201   200   201   201 agy",
            "  300     1   300   300 lig",
            "  301   300   301   301 zsh",
            "  400     1   400   400 lig",
            "  401   400   401   402 zsh",
            "  402   401   402   402 agy",
            "  500     1   500   500 lig",
            "  501   500   501   502 zsh",
            "  502   501   502   502 nvim",
            "  503   502   502   502 nvim",
            "  600     1   600   601 zsh",
            "  601   600   601   601 lig",
            "  602   601   602   603 zsh",
            "  603   602   603   603 codex",
            "  700     1   700   750 zsh",
            "  751   700   750   750 codex-internal",
            "__ARGS__",
            "  100 -zsh",
            "  200 -zsh",
            "  201 agy --dangerously-skip-permissions",
            "  300 /bin/zsh",
            "  301 /bin/zsh -l",
            "  400 /bin/zsh",
            "  401 /bin/zsh -l",
            "  402 agy --dangerously-skip-permissions --model auto",
            "  500 /bin/zsh",
            "  501 /bin/zsh -l",
            "  502 /Users/edte/nvim-macos-arm64/bin/nvim main.go",
            "  503 /Users/edte/nvim-macos-arm64/bin/nvim --embed main.go",
            "  600 -zsh",
            "  601 /bin/zsh",
            "  602 /opt/homebrew/bin/zsh",
            "  603 codex --dangerously-bypass-approvals-and-sandbox --no-alt-screen resume 11111111-2222-3333-4444-555555555555",
            "  700 -zsh",
            "  751 codex-internal --dangerously-bypass-approvals-and-sandbox",
        ]) + "\n"
        with open(self.ps_file, "w", encoding="utf-8") as f:
            f.write(snapshot)
        self.env = dict(os.environ, RESURRECT_PS_DUMP_FILE=self.ps_file)

    def tearDown(self):
        self.tmpdir.cleanup()

    def _run(self, *args):
        return subprocess.check_output(
            [SAVE_CMD_SCRIPT, *args], env=self.env, text=True
        ).rstrip("\r\n")

    def test_idle_shells_return_empty(self):
        self.assertEqual(self._run("100"), "")
        self.assertEqual(self._run("300"), "")
        self.assertEqual(self._run("99999"), "")

    def test_direct_and_lig_wrapped_commands(self):
        self.assertEqual(self._run("200"), "agy --dangerously-skip-permissions")
        self.assertEqual(self._run("400"), "agy --dangerously-skip-permissions --model auto")
        self.assertEqual(self._run("500"), "/Users/edte/nvim-macos-arm64/bin/nvim main.go")
        self.assertEqual(
            self._run("600"),
            "codex --dangerously-bypass-approvals-and-sandbox --no-alt-screen resume 11111111-2222-3333-4444-555555555555",
        )
        self.assertEqual(self._run("700"), "codex-internal --dangerously-bypass-approvals-and-sandbox")

    def test_resolve_pids_batch(self):
        out = self._run("--resolve-pids", "100", "300", "400", "500", "99999")
        rows = [line.split("\t") for line in out.splitlines()]
        by_pid = {r[0]: r for r in rows}
        self.assertEqual(by_pid["100"][2], "zsh")
        self.assertEqual(by_pid["300"][2], "zsh")
        self.assertEqual(by_pid["400"][1:3], ["402", "agy"])
        self.assertEqual(by_pid["500"][1:3], ["502", "nvim"])
        self.assertEqual(by_pid["99999"][1], "")


class TestAgentLib(unittest.TestCase):
    def test_classify_command(self):
        self.assertEqual(lib.classify_command("agy", "agy --dangerously-skip-permissions"), "agy")
        self.assertEqual(lib.classify_command("codex", "codex --no-alt-screen"), "codex")
        self.assertEqual(lib.classify_command("codex-internal", "codex-internal"), "codex")
        self.assertEqual(lib.classify_command("node", "node /opt/bin/codex --no-alt-screen"), "codex")
        self.assertEqual(lib.classify_command("nvim", "/Users/edte/nvim-macos-arm64/bin/nvim"), "nvim")
        self.assertEqual(lib.classify_command("vim", "vim foo.txt"), "nvim")
        self.assertEqual(lib.classify_command("zsh", "-zsh"), "")
        self.assertEqual(lib.classify_command("rg", "rg nvim foo"), "")

    def test_agy_build_and_extract(self):
        self.assertEqual(
            lib.extract_agy_conv_id("agy --dangerously-skip-permissions --resume abc-123"),
            "abc-123",
        )
        self.assertEqual(lib.extract_agy_conv_id("agy --conversation=def-456"), "def-456")
        self.assertEqual(lib.extract_agy_conv_id("agy -r ghi-789"), "ghi-789")
        self.assertEqual(
            lib.build_agy_restore_cmd(
                "agy --dangerously-skip-permissions --resume old-id --model auto",
                "new-id",
            ),
            "command agy --dangerously-skip-permissions --model auto --resume new-id",
        )
        self.assertEqual(
            lib.build_agy_restore_cmd("agy --dangerously-skip-permissions -c", ""),
            "command agy --dangerously-skip-permissions",
        )

    def test_codex_build_and_sqlite_lookup(self):
        sid, has_res = lib.extract_codex_session_info(
            "codex --dangerously-bypass-approvals-and-sandbox --no-alt-screen resume 11111111-2222-3333-4444-555555555555"
        )
        self.assertTrue(has_res)
        self.assertEqual(sid, "11111111-2222-3333-4444-555555555555")

        self.assertEqual(
            lib.build_codex_restore_cmd(
                "codex --dangerously-bypass-approvals-and-sandbox --no-alt-screen",
                "11111111-2222-3333-4444-555555555555",
            ),
            "command codex resume --dangerously-bypass-approvals-and-sandbox --no-alt-screen 11111111-2222-3333-4444-555555555555",
        )
        self.assertEqual(
            lib.build_codex_restore_cmd(
                "codex-internal --dangerously-bypass-approvals-and-sandbox resume --last",
                "",
            ),
            "command codex-internal resume --dangerously-bypass-approvals-and-sandbox --last",
        )
        self.assertEqual(
            lib.build_codex_restore_cmd(
                "codex --dangerously-bypass-approvals-and-sandbox --no-alt-screen",
                "",
            ),
            "command codex --dangerously-bypass-approvals-and-sandbox --no-alt-screen",
        )

        with tempfile.TemporaryDirectory() as tmp:
            db4 = os.path.join(tmp, "state_4.sqlite")
            db5 = os.path.join(tmp, "state_5.sqlite")
            for db, rows in [
                (db4, [("old-db-id", "/tmp/proj", 2000, 0)]),
                (
                    db5,
                    [
                        ("archived-id", "/tmp/proj", 5000, 1),
                        ("stale-id", "/tmp/proj", 1000, 0),
                        ("active-id", "/tmp/proj", 3000, 0),
                        ("other-dir-id", "/tmp/other", 9000, 0),
                    ],
                ),
            ]:
                conn = sqlite3.connect(db)
                conn.execute(
                    "CREATE TABLE threads (id TEXT PRIMARY KEY, cwd TEXT, updated_at INTEGER, archived INTEGER)"
                )
                conn.executemany("INSERT INTO threads VALUES (?, ?, ?, ?)", rows)
                conn.commit()
                conn.close()

            self.assertEqual(
                lib.lookup_codex_thread_id("/tmp/proj", min_updated_at=2500, codex_home=tmp),
                "active-id",
            )
            self.assertEqual(
                lib.lookup_codex_thread_id("/tmp/proj", min_updated_at=4000, codex_home=tmp),
                "",
            )
            self.assertEqual(
                lib.lookup_codex_thread_id("/tmp/missing", min_updated_at=0, codex_home=tmp),
                "",
            )

    def test_nvim_build(self):
        self.assertEqual(
            lib.build_nvim_restore_cmd("/Users/edte/nvim-macos-arm64/bin/nvim"),
            "command nvim",
        )
        self.assertEqual(
            lib.build_nvim_restore_cmd("nvim --embed 'my file.go'"),
            "command nvim 'my file.go'",
        )
        self.assertEqual(lib.build_nvim_restore_cmd("vim foo.txt"), "command vim foo.txt")

    def test_build_state_lines(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = os.path.join(tmp, "state_5.sqlite")
            conn = sqlite3.connect(db)
            conn.execute(
                "CREATE TABLE threads (id TEXT PRIMARY KEY, cwd TEXT, updated_at INTEGER, archived INTEGER)"
            )
            conn.execute("INSERT INTO threads VALUES (?, ?, ?, ?)", ("codex-uuid-1", "/proj/codex", 1050, 0))
            conn.commit()
            conn.close()

            panes = "\n".join([
                "0|tmux|1|1|101|agy-conv-1|/proj/tmux",
                "0|tmux|2|1|102||/proj/tmux",
                "0|codex_s|1|1|103||/proj/codex",
                "0|nvim_s|1|1|104||/proj/nvim",
                "0|stale_s|1|1|105||/proj/stale",
                "1|grouped_s|1|1|106|ignored|/proj/grp",
            ])
            windows = "\n".join([
                "0|tmux|1|waiting|1700000000|",
                "0|tmux|2|||1",
                "0|stale_s|1|done|1700000001|",
                "1|grouped_s|1|waiting|1700000002|",
            ])
            resolved = "\n".join([
                "101\t201\tagy\tagy --dangerously-skip-permissions",
                "102\t202\tzsh\t-zsh",
                "103\t203\tcodex\tcodex --dangerously-bypass-approvals-and-sandbox --no-alt-screen",
                "104\t204\tnvim\t/Users/edte/nvim-macos-arm64/bin/nvim",
                "105\t205\tzsh\t-zsh",
                "106\t206\tagy\tagy --dangerously-skip-permissions",
            ])

            lines, p_cnt, w_cnt = lib.build_state_lines(
                panes, windows, resolved, codex_home=tmp, proc_start_fn=lambda _pid: 1000
            )
            self.assertEqual(p_cnt, 3)
            self.assertEqual(w_cnt, 2)
            self.assertIn(
                "pane\ttmux\t1\t1\tagy\tagy-conv-1\tcommand agy --dangerously-skip-permissions --resume agy-conv-1",
                lines,
            )
            self.assertIn(
                "pane\tcodex_s\t1\t1\tcodex\tcodex-uuid-1\tcommand codex resume --dangerously-bypass-approvals-and-sandbox --no-alt-screen codex-uuid-1",
                lines,
            )
            self.assertIn("pane\tnvim_s\t1\t1\tnvim\t\tcommand nvim", lines)
            self.assertIn("window\ttmux\t1\twaiting\t1700000000\t", lines)
            self.assertIn("window\ttmux\t2\t\t\t1", lines)
            # Stale @agent_state on an idle zsh window must NOT be saved
            self.assertFalse(any("stale_s" in l for l in lines))
            # Grouped session must NOT be saved
            self.assertFalse(any("grouped_s" in l for l in lines))


if __name__ == "__main__":
    unittest.main(verbosity=2)
