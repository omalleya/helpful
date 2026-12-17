#!/usr/bin/env python3
"""Pane-local agent events and session summaries for the tmux switcher."""

import fcntl
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

PRIORITY = {"": 0, "idle": 1, "done": 2, "working": 3, "waiting": 4}
OPTION = "@helpful_agent_"
WAIT_TOOLS = {"AskUserQuestion", "ExitPlanMode", "request_user_input", "request_user_input_async"}
WAIT_NOTIFICATIONS = {"permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"}


def tmux(*args):
    result = subprocess.run(["tmux", *args], text=True, capture_output=True)
    if result.returncode:
        raise RuntimeError(result.stderr.strip())
    return result.stdout.strip()


def transition(previous, event, fallback):
    name = event.get("hook_event_name", "")
    session = event.get("session_id", "")
    if name == "SubagentStop" and event.get("agent_id") not in previous.get("actors", {}):
        return previous
    record = json.loads(json.dumps(previous))
    if session and record.get("session") not in (None, session):
        if name not in ("SessionStart", "UserPromptSubmit"):
            return previous
        record = {}
    turn = event.get("turn_id")
    if turn and record.get("turn") not in (None, turn) and name != "UserPromptSubmit":
        return previous
    if name == "SessionStart" and event.get("source") == "compact":
        return previous
    if name in ("SessionStart", "UserPromptSubmit") and not event.get("agent_id"):
        record = {"session": session, "actors": {}}
        if turn:
            record["turn"] = turn
    if name == "SessionEnd":
        return {}
    record.setdefault("session", session)
    actors = record.setdefault("actors", {})
    actor_id = event.get("agent_id") or "main"
    actor = actors.setdefault(actor_id, {"state": "idle", "waiting": {}})
    waiting = actor.setdefault("waiting", {})
    tool = event.get("tool_name", "")
    token = event.get("tool_use_id") or tool or "permission"

    if name == "Notification":
        notification = event.get("notification_type")
        if notification not in WAIT_NOTIFICATIONS:
            return previous
        if not waiting:
            waiting["notification"] = "notification"
    elif name in ("PermissionRequest", "Elicitation"):
        waiting[token] = tool
    elif name == "PreToolUse":
        if tool in WAIT_TOOLS:
            waiting[token] = tool
        else:
            actor["state"] = "working"
    elif name in ("PostToolUse", "PostToolUseFailure", "PermissionDenied", "ElicitationResult"):
        waiting.pop(token, None)
        waiting.pop(tool, None)
        waiting.pop("notification", None)
        if name == "ElicitationResult":
            waiting.pop("permission", None)
        actor["state"] = "idle" if event.get("is_interrupt") else "working"
    elif name in ("Stop", "SubagentStop", "Interrupt", "StopFailure"):
        waiting.clear()
        actor["state"] = {"Interrupt": "idle", "StopFailure": "waiting"}.get(name, "done")
        if name == "Interrupt":
            actors = record["actors"] = {"main": actor}
    elif name == "SessionStart":
        actor["state"] = "idle"
    elif name in ("UserPromptSubmit", "SubagentStart"):
        actor["state"] = "working"
    elif not name:
        if fallback not in PRIORITY:
            return previous
        actor["state"] = fallback
        waiting.clear()
    else:
        return previous

    record["state"] = max(
        ("waiting" if a.get("waiting") else a["state"] for a in actors.values()),
        key=PRIORITY.get, default="idle",
    )
    return record


def agent_parent(agent, pane_pid):
    rows = subprocess.check_output(["ps", "-axo", "pid=,ppid=,comm="], text=True)
    processes = {}
    for row in rows.splitlines():
        parts = row.strip().split(None, 2)
        if len(parts) == 3:
            processes[int(parts[0])] = (int(parts[1]), Path(parts[2]).name.lower())
    pid = os.getppid()
    owner = None
    while pid in processes:
        parent, command = processes[pid]
        if owner is None and (command == agent or command.startswith(agent + "-")):
            owner = pid
        if pid == pane_pid:
            return owner
        if parent == pid:
            break
        pid = parent
    return None


def update(agent, fallback, event):
    pane = os.environ.get("TMUX_PANE")
    if not pane:
        return
    identity = tmux("display-message", "-p", "-t", pane, "#{socket_path}:#{pid}:#{pane_id}")
    key = hashlib.sha256(identity.encode()).hexdigest()
    lock_dir = Path(tempfile.gettempdir()) / f"helpful-agent-state-{os.getuid()}"
    lock_dir.mkdir(mode=0o700, exist_ok=True)
    with (lock_dir / key).open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        raw = tmux("show-options", "-pqv", "-t", pane, OPTION + agent)
        previous = json.loads(raw) if raw else {}
        record = transition(previous, event, fallback)
        if record == previous:
            return
        if not record:
            tmux("set-option", "-pu", "-t", pane, OPTION + agent)
            return
        pane_pid, command = tmux("display-message", "-p", "-t", pane,
                                 "#{pane_pid}\t#{pane_current_command}").split("\t")
        record["pane_command"] = command
        owner = agent_parent(agent, int(pane_pid))
        if owner:
            record["owner_pid"] = owner
        transcript = event.get("transcript_path")
        if transcript:
            record["transcript"] = transcript
            try:
                record["offset"] = Path(transcript).stat().st_size
            except OSError:
                pass
        tmux("set-option", "-p", "-t", pane, OPTION + agent, json.dumps(record, separators=(",", ":")))


def interrupted(record):
    # Claude has no Interrupt hook; recognize only its explicit transcript marker.
    path, offset = record.get("transcript"), record.get("offset")
    if not path or offset is None:
        return False
    try:
        with open(path, "rb") as transcript:
            size = os.fstat(transcript.fileno()).st_size
            start = max(offset, size - 131072)
            transcript.seek(start)
            if start > offset:
                transcript.readline()
            for line in transcript:
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                if entry.get("type") != "user":
                    continue
                content = entry.get("message", {}).get("content")
                if isinstance(content, list):
                    content = "".join(item.get("text", "") for item in content if item.get("type") == "text")
                if content in ("[Request interrupted by user]", "[Request interrupted by user for tool use]"):
                    return True
    except OSError:
        pass
    return False


def visible_state(record, agent, command):
    shells = ("bash", "zsh", "fish", "sh")
    if record.get("pane_command") not in (*shells, None) and command in shells:
        return ""
    owner = record.get("owner_pid")
    if owner:
        try:
            os.kill(owner, 0)
        except ProcessLookupError:
            return ""
        except PermissionError:
            pass
        if command in shells:
            return ""
    if agent == "claude" and record.get("state") in ("working", "waiting") and interrupted(record):
        return "idle"
    return record.get("state", "")


def snapshot():
    rows = tmux("list-panes", "-a", "-f", "#{!=:#{@helpful_sidebar},1}", "-F",
                "#{session_name}\t#{pane_current_command}\t#{@helpful_agent_claude}\t#{@helpful_agent_codex}")
    sessions = {}
    for row in rows.splitlines():
        name, command, *values = row.split("\t")
        states = sessions.setdefault(name, ["", ""])
        for index, agent in enumerate(("claude", "codex")):
            try:
                record = json.loads(values[index]) if index < len(values) and values[index] else {}
                state = visible_state(record, agent, command)
            except (ValueError, TypeError):
                continue
            if PRIORITY.get(state, 0) > PRIORITY.get(states[index], 0):
                states[index] = state
    for name, states in sessions.items():
        print("\t".join([name, *(state or "-" for state in states)]))


def main():
    if sys.argv[1:] == ["--snapshot"]:
        snapshot()
        return
    agent = sys.argv[1].lstrip("@")
    if agent not in ("claude", "codex"):
        raise ValueError("expected @claude or @codex")
    if not os.environ.get("TMUX_PANE"):
        return
    data = "" if sys.stdin.isatty() else sys.stdin.read()
    event = json.loads(data) if data.strip() else {}
    update(agent, sys.argv[2] if len(sys.argv) > 2 else "idle", event)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError) as error:
        print(f"agent-state: {error}", file=sys.stderr)
        sys.exit(1)
