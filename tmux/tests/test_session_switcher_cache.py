"""Cached startup rows must refer to live sessions and preserve selection."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

RENDERER = Path(__file__).resolve().parents[1] / "session-switcher-render.py"


@unittest.skipUnless(shutil.which("tmux"), "tmux is required")
class SwitcherCacheTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.socket = str(self.root / "tmux.sock")
        self.env = dict(os.environ, HELPFUL_SWITCHER_RUNTIME=str(self.root),
                        HELPFUL_SWITCHER_GROUPS=str(self.root / "preferences.json"))
        self.env.pop("TMUX", None)
        subprocess.run(
            ["tmux", "-S", self.socket, "-f", "/dev/null", "new-session", "-d", "-s", "live"],
            env=self.env, check=True,
        )
        self.addCleanup(subprocess.run, ["tmux", "-S", self.socket, "kill-server"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.env["TMUX"] = f"{self.socket},0,0"
        self.cache = self.root / "cache.json"

    def render(self, *args, data=""):
        return subprocess.run(
            ["python3", str(RENDERER), *map(str, args)], input=data,
            text=True, capture_output=True, env=self.env, check=True,
        ).stdout

    def session(self, name, stage="in-progress"):
        return {"name": name, "display": name, "stage": stage,
                "windows": 1, "attached": False, "claude": "", "codex": "",
                "ticket": "", "pr": {"number": "", "title": ""}}

    def test_cached_startup_filters_deleted_sessions_and_seeds_preview(self):
        self.cache.write_text(json.dumps([self.session("deleted"), self.session("live")]))
        rows = self.render("cached-list", self.cache)
        self.assertEqual(self.identities(rows), [":stage:in-progress", "live"])
        preview = json.loads((self.root / "sessions.json").read_text())
        self.assertEqual([session["name"] for session in preview], ["live"])

    def test_stage_shortcuts_set_and_clear_session_override(self):
        switcher = RENDERER.with_name("session-switcher.sh")
        for stage in ("unclassified", "in-progress", "self-review", "in-review",
                      "merged", "experimental", "derive"):
            with self.subTest(stage=stage):
                subprocess.run(
                    ["bash", str(switcher), "--stage", "live", stage],
                    env=self.env, check=True, capture_output=True, text=True,
                )
                state = subprocess.run(
                    ["tmux", "-S", self.socket, "show-options", "-qv", "-t", "live", "@state"],
                    env=self.env, check=True, capture_output=True, text=True,
                ).stdout.strip()
                self.assertEqual(state, "" if stage == "derive" else stage)

    def test_missing_or_corrupt_cache_allows_empty_startup(self):
        self.assertEqual(self.render("cached-list", self.cache), "")
        self.cache.write_text("{incomplete")
        self.assertEqual(self.render("cached-list", self.cache), "")

    def test_fresh_rows_persist_for_next_open(self):
        self.env["HELPFUL_SWITCHER_SNAPSHOT"] = str(self.cache)
        sessions = [self.session("live")]
        self.render("list", data=json.dumps(sessions))
        self.assertEqual(json.loads(self.cache.read_text()), sessions)
        self.assertIn("live", self.identities(self.render("cached-list", self.cache)))

    def identities(self, rows):
        return [row.split("\t")[0] for row in rows.split("\0") if row]

    def test_group_navigation_and_search_preserve_hidden_sessions(self):
        sessions = [self.session("review", "in-review"), self.session("live")]
        rows = self.render("list", data=json.dumps(sessions))
        self.assertEqual(self.identities(rows),
                         [":stage:in-review", "review", ":stage:in-progress", "live"])
        snapshot = self.root / "sessions.json"
        self.render("group-action", snapshot, "review", "collapse")
        rows = self.render("render", snapshot)
        self.assertEqual(self.identities(rows),
                         [":stage:in-review", ":stage:in-progress", "live"])
        self.assertEqual((self.root / "selection").read_text(), ":stage:in-review")
        (self.root / "search").touch()
        self.assertIn("review", self.identities(self.render("render", snapshot)))
        (self.root / "search").unlink()
        self.assertNotIn("review", self.identities(self.render("render", snapshot)))
        for action in ("expand", "toggle", "toggle"):
            self.render("group-action", snapshot, ":stage:in-review", action)
        self.assertIn("review", self.identities(self.render("render", snapshot)))

    def test_reopen_remembers_groups_but_reveals_current_session(self):
        sessions = [self.session("live"), self.session("review", "in-review")]
        self.render("list", data=json.dumps(sessions))
        snapshot = self.root / "sessions.json"
        for name in ("live", "review"):
            self.render("group-action", snapshot, name, "collapse")
        (self.root / "groups.json").unlink()
        self.env["HELPFUL_SWITCHER_CURRENT"] = "live"
        self.assertEqual(self.identities(self.render("render", snapshot)),
                         [":stage:in-review", ":stage:in-progress", "live"])
        self.render("group-action", snapshot, "live", "collapse")
        self.assertNotIn("live", self.identities(self.render("render", snapshot)))

    def test_stage_layout_and_numeric_jumps_skip_headers(self):
        import re
        stages = ["experimental", "in-progress", "self-review", "in-review", "merged", "unclassified"]
        rows = self.render("list", data=json.dumps([self.session(stage, stage) for stage in stages]))
        records = [record.split("\t", 1) for record in rows.split("\0") if record]
        expected = ["unclassified", ":stage:merged", "merged", ":stage:in-review", "in-review",
                    ":stage:self-review", "self-review", ":stage:in-progress", "in-progress",
                    ":stage:experimental", "experimental"]
        self.assertEqual([identity for identity, _ in records], expected)
        number = 0
        for row, (identity, display) in enumerate(records, 1):
            display = re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]", "", display)
            if identity.startswith(":stage:"):
                self.assertTrue(display.startswith("▾ "), display)
            else:
                number += 1
                indent = "" if identity == "unclassified" else "    "
                self.assertTrue(display.startswith(f"{indent}{number:2d}  "), display)
                self.assertEqual(self.render("jump", self.root / "rows", number).strip(), f"pos({row})")
        self.assertEqual(self.render("row-count", self.root / "rows").strip(), "6")
        self.render("group-action", self.root / "sessions.json", "unclassified", "collapse")
        self.assertIn("unclassified", self.identities(self.render("render", self.root / "sessions.json")))

    def test_reorder_moves_within_stage_even_when_other_stages_interleave(self):
        sessions = [self.session("live"), self.session("review", "in-review"),
                    self.session("second")]
        self.render("list", data=json.dumps(sessions))
        order = self.root / "order"
        self.render("reorder", self.root / "sessions.json", "live", "down", order)
        self.assertEqual(order.read_text().splitlines(), ["second", "review", "live"])

    def test_group_headers_do_not_run_session_actions(self):
        script = RENDERER.with_name("session-switcher.sh")
        for action in ("--stage", "--clean", "--move-up", "--open-pr", "--open-linear"):
            result = subprocess.run(
                ["bash", str(script), action, ":stage:in-progress", "merged"],
                text=True, capture_output=True, env=self.env, check=True, timeout=5,
            )
            self.assertEqual(result.stdout.strip(), "ignore")
        state = subprocess.check_output(
            ["tmux", "-S", self.socket, "show-options", "-qv", "-t", "live", "@state"], text=True)
        self.assertEqual(state, "")

    def test_reload_restores_identity_without_restarting_unchanged_preview(self):
        selected = self.root / "selection"
        selected.write_text("live")
        records = self.root / "rows"
        records.write_text("other\tOther\0live\tLive\0")
        self.env["FZF_POS"] = "1"
        self.assertEqual(self.render("restore", selected, records).strip(), "pos(2)")
        self.env["FZF_POS"] = "2"
        self.assertEqual(self.render("restore", selected, records).strip(), "ignore")


if __name__ == "__main__":
    unittest.main()
