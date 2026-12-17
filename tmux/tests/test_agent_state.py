import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import uuid

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("agent_state", ROOT / "agent-state.py")
state = importlib.util.module_from_spec(spec)
spec.loader.exec_module(state)


def event(name, **fields):
    return {"hook_event_name": name, "session_id": "agent-a", **fields}


class LifecycleTests(unittest.TestCase):
    def apply(self, previous, name, **fields):
        return state.transition(previous, event(name, **fields), "working")

    def test_wait_survives_an_unrelated_tool(self):
        current = self.apply({}, "UserPromptSubmit")
        current = self.apply(current, "PreToolUse", tool_name="AskUserQuestion", tool_use_id="question")
        current = self.apply(current, "PostToolUse", tool_name="Bash", tool_use_id="shell")
        self.assertEqual(current["state"], "waiting")
        current = self.apply(current, "PostToolUse", tool_name="AskUserQuestion", tool_use_id="question")
        self.assertEqual(current["state"], "working")

    def test_permission_resumes_on_success_or_failure(self):
        for result in ("PostToolUse", "PostToolUseFailure", "PermissionDenied"):
            current = self.apply({}, "PermissionRequest", tool_name="Bash")
            self.assertEqual(current["state"], "waiting")
            current = self.apply(current, result, tool_name="Bash", tool_use_id="tool-1")
            self.assertEqual(current["state"], "working")

    def test_notification_types_not_message_text(self):
        current = self.apply({}, "UserPromptSubmit")
        for notification in ("auth_success", "idle_prompt", "agent_completed"):
            self.assertEqual(self.apply(current, "Notification", notification_type=notification), current)
        current = self.apply(current, "Notification", notification_type="agent_needs_input",
                             message="Claude is waiting for your input")
        self.assertEqual(current["state"], "waiting")

    def test_done_idle_error_and_exit(self):
        for name, expected in (("Stop", "done"), ("Interrupt", "idle"), ("StopFailure", "waiting")):
            current = self.apply({}, "UserPromptSubmit")
            self.assertEqual(self.apply(current, name)["state"], expected)
        self.assertEqual(self.apply(current, "SessionEnd"), {})

    def test_subagents_cannot_clear_parent_permission(self):
        current = self.apply({}, "PermissionRequest", tool_name="Bash")
        current = self.apply(current, "SubagentStart", agent_id="child")
        current = self.apply(current, "SubagentStop", agent_id="child")
        self.assertEqual(current["state"], "waiting")

    def test_late_subagent_stop_does_not_revive_parent(self):
        current = self.apply({}, "Stop")
        self.assertEqual(self.apply(current, "SubagentStop", agent_id="untracked-child"), current)

    def test_old_turn_and_old_session_events_are_ignored(self):
        current = self.apply({}, "UserPromptSubmit", turn_id="new")
        self.assertEqual(self.apply(current, "Stop", turn_id="old"), current)
        stale = event("SessionEnd", session_id="old-session")
        self.assertEqual(state.transition(current, stale, "idle"), current)

    def test_compaction_preserves_activity(self):
        current = self.apply({}, "UserPromptSubmit")
        self.assertEqual(self.apply(current, "SessionStart", source="compact"), current)

    def test_claude_interruption_requires_explicit_marker_after_hook(self):
        with tempfile.NamedTemporaryFile() as transcript:
            old = json.dumps({"type": "user", "message": {"content": "[Request interrupted by user]"}}).encode() + b"\n"
            transcript.write(old)
            transcript.flush()
            record = {"state": "working", "transcript": transcript.name, "offset": len(old)}
            self.assertEqual(state.visible_state(record, "claude", "claude"), "working")
            transcript.write(old)
            transcript.flush()
            self.assertEqual(state.visible_state(record, "claude", "claude"), "idle")

    def test_closed_agent_does_not_leave_working_indicator(self):
        record = {"owner_pid": 2147483647, "state": "working"}
        self.assertEqual(state.visible_state(record, "claude", "claude"), "")


class TmuxIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.env = dict(os.environ)
        self.env.pop("TMUX", None)
        self.env.pop("TMUX_PANE", None)
        self.base = ["tmux", "-L", "agent-test-" + uuid.uuid4().hex]
        self.a = self.tm("-f", "/dev/null", "new-session", "-d", "-s", "test", "-P", "-F", "#{pane_id}", "-c", "/tmp", "/bin/sh")
        self.b = self.tm("split-window", "-d", "-t", "test", "-P", "-F", "#{pane_id}", "-c", "/tmp", "/bin/sh")
        self.env["TMUX"] = self.tm("display-message", "-p", "#{socket_path},#{pid},0")

    def tearDown(self):
        subprocess.run(self.base + ["kill-server"], env=self.env, capture_output=True)

    def tm(self, *args):
        return subprocess.check_output(self.base + list(args), env=self.env, text=True).strip()

    def hook(self, pane, agent, name, **fields):
        subprocess.run(["bash", str(ROOT / "set-agent-state.sh"), "@" + agent, "working"],
                       env=dict(self.env, TMUX_PANE=pane), input=json.dumps(event(name, **fields)),
                       text=True, check=True)

    def snapshot(self):
        return subprocess.check_output(["python3", str(ROOT / "agent-state.py"), "--snapshot"],
                                       env=self.env, text=True).strip().split("\t")

    def test_multiple_agents_and_pane_removal(self):
        self.hook(self.a, "claude", "UserPromptSubmit")
        self.hook(self.b, "claude", "PermissionRequest", tool_name="Bash")
        self.hook(self.a, "claude", "PostToolUse", tool_name="Bash")
        self.assertEqual(self.snapshot(), ["test", "waiting", "-"])
        self.hook(self.a, "claude", "Stop")
        self.assertEqual(self.snapshot()[1], "waiting")
        self.tm("kill-pane", "-t", self.b)
        self.assertEqual(self.snapshot()[1], "done")
        self.hook(self.a, "codex", "UserPromptSubmit")
        self.assertEqual(self.snapshot(), ["test", "done", "working"])
        self.hook(self.a, "codex", "Interrupt")
        self.assertEqual(self.snapshot()[2], "idle")

    def test_switcher_json_uses_pane_state_not_legacy_session_flag(self):
        self.tm("set-option", "-t", "test", "@claude", "working")
        self.hook(self.a, "claude", "Stop")
        result = subprocess.check_output(["bash", str(ROOT / "session-switcher.sh"), "--json"],
                                         env=self.env, text=True)
        self.assertEqual(json.loads(result)[0]["claude"], "done")


if __name__ == "__main__":
    unittest.main()
