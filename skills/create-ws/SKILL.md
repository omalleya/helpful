---
name: create-ws
description: Create a git worktree for a branch and delegate work to Pi Agent in a new Rex tab or a tmux session with shell, Pi and Codex panes. Works in whatever repo you're in (or one you name). Use when the user says "create-ws", "/create-ws branch", "spin up a worktree", "new worktree + tmux for a branch", or wants an isolated workspace to start work in.
---

# create-ws

Spin up an isolated workspace for a branch: a git worktree under
`<repo>/.worktrees/<slug>` plus a detached tmux session — left pane is a
shell, the right pane is split with **Pi on top and Codex on bottom**.

Use **Pi Agent** (`pi`) for the task regardless of which assistant invokes
this skill. For plan-first work, verify `pi --help` lists `--plan` (requires
the plan-mode extension). If unavailable, stop rather than starting unrestricted.

**For a Rex tab**, use the Rex skill instead of the tmux launcher in step 4.
Create the worktree using the repository’s setup instructions, then start Pi
in the current Rex session. Prefix a leading `@` with a space so Pi receives
text rather than a file argument:

```bash
[[ "$prompt" == @* ]] && prompt=" $prompt"
rex window new "$title" -c "$worktree" --focus=false --json -- pi --plan -- "$prompt"
```

Omit `--plan` for normal work and omit `-- "$prompt"` for an idle tab.
Verify startup using the returned block ID and report the tab and worktree.

Repo-agnostic: it operates on the git repo you're currently in unless you
name another with `--repo`. From a linked worktree, `<repo>` is the primary
checkout, not the invoking worktree.

## The work happens in the new pane — never in the invoking session

create-ws exists to run work in an **isolated agent**: Pi in the new
worktree. The invoking session must **never perform the requested work itself**
— no edits, builds or research. Its whole job is to
(1) create the workspace and (2) route the task into the new pane. When the
invocation carries a task, **initialize that task in the new pane** (`--prompt`,
plus a self-contained brief in the worktree when you hold context a cold pane
would lack — see step 3). Leave the pane idle only for a bare "make me a
workspace" with no task attached.

Argument: `$ARGUMENTS` — a **branch name** _or_ a short **task description**:

- `/create-ws aidan/proj-1234-widget` — make the ws; Pi sits **idle**.
- `/create-ws add a retry to the webhook sync` — derive a branch from the
  description, make the ws, and **start Pi on that task** (via
  `--prompt`; seed a brief first if it needs more than a one-liner). The
  invoking session never implements it.

## Steps

1. **Parse `$ARGUMENTS`.** If empty, ask what to create; do not guess.
   - **Branch vs. description.**
     - Contains a `/`, or is a single token with no spaces → treat it as the
       **branch name**, verbatim.
     - Free text (multiple words / a sentence) → derive a branch
       `aidan/<slug>`, where `<slug>` is a few kebab-case words that say what
       the task accomplishes (include any issue key if the text names a ticket
       — it stays in the branch but is dropped from the worktree/session name).

2. **Resolve the target repo.** Default is the current repo. If the user named
   a different repo in their message, pass it with `--repo <path>`.

3. **Choose the initial Pi prompt.**
   - **Task description** → the invocation
     carries work, so initialize it in the new pane. Pass
     `--prompt "<the task>"`; when you already hold context the cold pane would
     lack (a diagnosis, a plan, findings from this conversation), first write a
     self-contained brief into the worktree (`PLAN.md`/`TASK.md`, or use
     `--brief`) and `--prompt` the pane to read it and begin.
   - **Bare branch name** → omit `--prompt`; the pane
     stays idle for the user to drive. There is nothing to run.

4. **Run the bundled script** — it does everything (slug, worktree, env,
   tmux) deterministically:

   ```bash
   bash "<skill base dir>/create-ws.sh" [--repo <path>] [--setup <cmd>] \
     [--prompt "<text>"] <branch>
   ```

   (`<skill base dir>` is the directory this SKILL.md lives in.)

   Flags (all optional, may precede the branch):
   - `--repo <path>` — repo to create the worktree in (default: current repo).
   - `--setup <cmd>` — command to run in the shell pane after creation, in the
     new worktree (e.g. `--setup "pnpm install"`). Runs asynchronously so the
     session is usable immediately.
   - `--prompt <text>` — send this initial message to Pi (step 3).
     Omit it for an idle pane. Prefer this over the legacy positional
     `initial-prompt` since it doesn't force you to also pass a base-ref.
   - `--model <name>` — override the configured Pi model with `pi --model <name>`.
   - `--plan` — start Pi in restricted plan mode (`pi --plan`), usually with `--brief`.
   - `--brief <file>` — seed `<file>` into the worktree as `.handoff.md`,
     git-ignored locally (per-worktree `info/exclude`, not the tracked
     `.gitignore`). Without an explicit `--prompt`, Pi reads `.handoff.md` and
     proposes a plan. Pass `--plan` to restrict tools during planning.

   Positionals after the flags: `<branch>` and, rarely, an explicit
   `[base-ref]` start point for a _new_ branch. Omit the base-ref to default to
   the repo's own default branch (`origin/HEAD`, falling back to `origin/main`
   then `origin/master`); it's ignored when the branch already exists.

   The script:
   - derives a worktree slug from the branch — drops any `owner/` prefix and
     any leading/trailing issue key, lowercases, keeps `[a-z0-9-]`, collapses
     hyphens, and trims to ~32 chars on a hyphen boundary. The slug names the
     **task**, not the ticket (e.g. `aidan/PROJ-24909-ob-pricing` →
     `ob-pricing`). A branch that is _only_ an issue key keeps it, since
     there's nothing else to name it by;
   - fetches `origin` and creates the worktree at `<repo>/.worktrees/<slug>`,
     reusing the branch if it already exists or creating it off the base ref
     otherwise;
   - auto-discovers and copies untracked local `.env*` files from the repo
     into the worktree, preserving their relative paths (pruning
     `node_modules`/`.git`/`.worktrees`, skipping committed templates like
     `.env.example`);
   - opens a detached tmux session named `<slug>`: pane 0 = shell,
     top-right = `pi` (seeded with the initial prompt if one was passed),
     bottom-right = `codex` — all cwd'd into the worktree;
   - runs the `--setup` command in the shell pane if one was given;
   - fails fast (no clobber) if the worktree path or tmux session already
     exists.

5. **Verify Pi started** with `tmux capture-pane -p -J -t <pane>` and check
   the plan indicator if requested. Relay the repo, worktree path, branch,
   session name, and `tmux attach -t <slug>` command. Don't auto-attach
   (the session is intentionally detached so it works from inside another tmux
   session).

6. **Move the ticket to In Progress (only if one is identifiable).** If the
   branch or description encodes an issue key (`aidan/proj-1234-…` → `PROJ-1234`,
   or a key named in the description) **and** the session was created, transition
   that Linear issue to its team's _started_ workflow state. Fetch the issue for
   its team and current state; if it isn't already in a started/completed state,
   set it to the team's started-type status (e.g. "In Progress") via the Linear
   tools (`get_issue` → `list_issue_statuses` for its team → `save_issue`). Skip
   silently when no key is present or it doesn't resolve to a real issue, and
   never fail the command on a Linear error — just report it.

## Notes

- **Keep windows sized to the attached terminal.** The launcher sets
  `window-size latest` and installs a window-local `after-resize-window` hook
  that restores it after an explicit resize. `resize-window -x/-y` silently
  switches tmux to manual sizing, which leaves dotted unused space when the
  user attaches from a larger terminal. Inspect panes with
  `tmux capture-pane -p -J -t <pane>` without resizing the window for readability.
  Before handing off, verify `tmux show-options -wv -t <pane> window-size`
  returns `latest`; restore it with `tmux set-option -w -t <pane> window-size latest`
  if needed.
- A fresh worktree may need dependencies installed before builds/tests pass —
  use `--setup "pnpm install"` (or the repo's equivalent) to kick that off.
- Some projects need an extra per-worktree setup command to run multiple app
  instances side-by-side. Pass that through `--setup` when needed; it is not
  required to create the workspace or edit code.
