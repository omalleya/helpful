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
        self.env = dict(os.environ, HELPFUL_SWITCHER_RUNTIME=str(self.root))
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

    def session(self, name):
        return {"name": name, "display": name, "stage": "in-progress",
                "windows": 1, "attached": False, "claude": "", "codex": "",
                "ticket": "", "pr": {"number": "", "title": ""}}

    def test_cached_startup_filters_deleted_sessions_and_seeds_preview(self):
        self.cache.write_text(json.dumps([self.session("deleted"), self.session("live")]))
        rows = self.render("cached-list", self.cache)
        self.assertEqual([row.split("\t")[0] for row in rows.split("\0") if row], ["live"])
        preview = json.loads((self.root / "sessions.json").read_text())
        self.assertEqual([session["name"] for session in preview], ["live"])

    def test_missing_or_corrupt_cache_allows_empty_startup(self):
        self.assertEqual(self.render("cached-list", self.cache), "")
        self.cache.write_text("{incomplete")
        self.assertEqual(self.render("cached-list", self.cache), "")

    def test_fresh_rows_persist_for_next_open(self):
        self.env["HELPFUL_SWITCHER_SNAPSHOT"] = str(self.cache)
        sessions = [self.session("live")]
        self.render("list", data=json.dumps(sessions))
        self.assertEqual(json.loads(self.cache.read_text()), sessions)
        self.assertTrue(self.render("cached-list", self.cache).startswith("live\t"))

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
