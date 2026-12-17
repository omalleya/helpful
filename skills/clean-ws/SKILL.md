---
name: clean-ws
description: Tear down a git worktree once its work is merged — run the repo's per-worktree teardown, stop processes still running in it, kill its tmux session, remove the worktree and delete its local branches. The counterpart to create-ws; works in any repo and any agent harness. Use when the user says "clean-ws", "/clean-ws", "clean up this worktree", "tear down the workspace", or asks whether a worktree's work is merged so it can be removed.
---

# clean-ws

Remove a finished workspace: the git worktree, everything still running in it,
its tmux session, and its local branches. It refuses to remove a worktree whose
work isn't merged unless the user explicitly asks to discard it.

Argument: `$ARGUMENTS` — zero or more worktrees, each a path, a worktree
directory name (the slug create-ws made), or a branch. Empty means the worktree
containing the current directory.

## Steps

1. **Preview.** Run the bundled script with `--dry-run` from inside the repo:

   ```bash
   bash "<skill base dir>/clean-ws.sh" --dry-run [target ...]
   ```

   (`<skill base dir>` is the directory this SKILL.md lives in.) For each
   worktree it checks:
   - no uncommitted or untracked changes;
   - the branch is merged: an ancestor of the default branch, or, for squash
     and rebase merges, the head of a merged pull request (via `gh`) with no
     commits after it.

   It then prints what it would do: the teardown command, the processes it
   would stop, the tmux session and the branches it would delete. It exits 2
   when a worktree is not safe to remove, and lists why.

   Also inventory task-owned items outside the worktree; the script cannot
   infer these. If the project uses Beads, check its existing backlog for
   the exact ticket, PR or branch and inspect matching issues. For demos,
   use exact local paths from the task's conversation, capture output or
   Beads handoff, including exports and temporary recordings. A similar
   filename alone is not proof of ownership. Include the bead IDs and demo
   paths in the preview. Dry runs never close issues or remove files.

2. **Report and confirm.** Show the user the plan in a short table: worktree,
   pull request state, what will be deleted. Removal is not reversible, so get
   an explicit go-ahead unless the user's request already was one ("clean it
   up"). If anything was blocked, say exactly what (uncommitted files, commits
   after the merged PR, no PR) and stop. Use `--force` only when the user
   explicitly says to discard that work.

3. **Look for repo-specific teardown.** The script runs the repo's
   `package.json` `worktree:destroy` script automatically (answering `y` to a
   confirmation prompt). If the repo's agent instructions (`AGENTS.md`,
   `CLAUDE.md`, README) name a different per-worktree teardown — databases,
   containers, port reservations — pass it with `--teardown "<cmd>"`. Use
   `--no-teardown` to skip it.

4. **Clean task artifacts and run teardown.** After the checks pass and
   removal is authorized, close only completed implementation beads with
   `bd close` from the owning backlog; record the merged PR and verification
   there first if missing. Preserve closed issues, unfinished follow-ups and
   shared trackers. Remove confirmed task-owned local demo files by exact
   path, including exports outside the checkout. Do not use wildcards, touch
   published attachments or remove the only copy of required evidence; report
   uncertain ownership or missing required proof instead. Verify each file is
   absent and each closed bead shows closed before removing the current
   worktree. Report any items retained and why.

   Run the same script command without `--dry-run`. It:
   - runs the teardown inside the worktree;
   - stops every process whose working directory is in the worktree (children
     first, then `kill -9` for anything left). It never stops the agent running
     the cleanup: it skips its own ancestors and the whole tree under the
     highest ancestor that started in the worktree;
   - kills the tmux session named after the worktree, unless it's the session
     the script is running in;
   - removes the worktree (deleting leftover build output such as
     `node_modules`) and prunes git's worktree list;
   - deletes the local branch and any `backup/<worktree-name>*` branches.

   It never touches the remote: no remote branch deletion, no pull request or
   ticket changes.

5. **Clean up the current worktree last.** If the agent's own working
   directory is one of the targets, remove it in the final command of the
   turn, and include any verification (`git worktree list`, `git branch`) in
   that same command, run against the main checkout. Later tool calls may fail
   because their working directory no longer exists.

6. **Relay the result**: what was removed, what was skipped and why, and
   anything left for the user (a current tmux session to close, a remote
   branch still present, a task tracker item to close).

## Notes

- A teardown that fails prints a warning and the cleanup continues, since the
  worktree's work is already merged. Mention the warning in the report.
- A worktree outside the main checkout's directory is unregistered from git
  but left on disk; tell the user its path.
- The script is the source of truth for the checks; read it before changing
  the behavior described here.
