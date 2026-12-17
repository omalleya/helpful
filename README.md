# helpful

A grab-bag of personal dev configs and tools (Neovim, tmux, zsh, a worktree
helper, and Claude/Codex skills), copied or symlinked onto each machine.

## Neovim

A Neovim configuration using Lua and [lazy.nvim](https://github.com/folke/lazy.nvim) as the plugin manager.

## Shared Skills

Reusable, non-work-specific Claude/Codex skills live in `skills/`.

Install or refresh local symlinks with:

```sh
./scripts/install-skills.sh
```

The installer links each skill into both `~/.claude/skills` and `~/.agents/skills`.
It also (re)creates `~/.helpful`, a symlink to wherever this repo is actually
cloned — hardcoded paths inside hooks reference `~/.helpful/...` so they work
no matter where you keep the repo. `install-dotfiles.sh` creates the same
symlink, so running either installer is enough.

## Setup

1. Copy `init.lua` to your Neovim config directory:

   ```sh
   mkdir -p ~/.config/nvim
   cp init.lua ~/.config/nvim/init.lua
   ```

2. Open Neovim — lazy.nvim will bootstrap itself and install all plugins automatically on first launch.

3. Treesitter parsers will also install automatically on first use.

## What's Included

| Plugin              | Purpose                                               |
| ------------------- | ----------------------------------------------------- |
| **mini.files**      | Column-based alternate explorer (`<Space>E`)           |
| **nvim-treesitter** | Syntax highlighting and indentation                   |
| **conform.nvim**    | Format on save (eslint_d/eslint for JS/TS)            |
| **nvim-lint**       | Linting on save and insert leave (eslint_d for JS/TS) |
| **emmet-vim**       | Emmet expansion in HTML/CSS/JSX (`<Tab>,`)            |

## Key Settings

- **Leader key**: `<Space>`
- **Tabs**: 2 spaces, auto/smart indent
- **Clipboard**: uses system clipboard
- **Search**: case-insensitive unless uppercase is used

## Keybindings

| Key        | Action                    |
| ---------- | ------------------------- |
| `<Space>b` | Find open buffers         |
| `<Space>e` | Open Snacks Explorer      |
| `<Space>E` | Toggle mini.files         |
| `<Space>f` | Format current buffer     |
| `<Tab>,`   | Expand Emmet abbreviation |

## Prerequisites

- [Neovim](https://neovim.io/) >= 0.12
- A [Nerd Font](https://www.nerdfonts.com/) (for file icons in mini.files)
- `tree-sitter-cli` >= 0.26.1 (for compiling Tree-sitter parsers)
- `eslint_d` or `eslint` on your PATH (for JS/TS formatting and linting)

## tmux session switcher & board

Two popup views over the same sessions, plus an optional persistent sidebar:

- **`prefix + s`** — `tmux/session-switcher.sh`, an fzf list with a vim-style
  `/` search, a live pane preview, and drag-free reordering.
- **`prefix + b`** — `tmux/session-board.sh`, a kanban board: one card per
  session, in stage columns you move them between.

The optional modern list uses two-line rows, a 40% list / 60% preview split,
colored stage/PR/Linear metadata, and worktree/branch/path details above the live
preview. Colors follow your terminal palette, with merged items in GitLab Dark
Grey's lavender (`#ad95e9`). Untracked sessions appear first without a header,
followed by collapsible Merged, In review, Self-review, In progress, and
Experimental groups. Headers are unnumbered; their sessions are indented.
`j`/`k` move through visible rows, `h`/`l` collapse/expand a group, and Enter
toggles a header or switches to a session. Open Linear with `L` in the modern
view (`l` in classic). Expanded groups are remembered between opens, with the
current session's group revealed automatically. Search includes collapsed
sessions. `?` shows the full key list. Choose a style, then reopen the popup
(no tmux restart needed):

```sh
~/.config/tmux/session-switcher.sh --style modern
~/.config/tmux/session-switcher.sh --style classic  # restore the original UI
```

The preference is saved in `~/.config/tmux/session-switcher-style`. Without a
preference, the original style is used. `HELPFUL_SWITCHER_STYLE=classic` or
`modern` overrides it for a single launch. Both styles share the same session
order, stages, agent tracking, and board. Keep `session-switcher-render.py`
beside the switcher source; the standard symlink install finds it automatically.
Titles stay fixed while a popup is open; agent states and PR metadata continue
updating. Each popup shares its session data between the list and preview.

Icons require Nerd Fonts 3.5.1 or newer, including the Claude, OpenAI, and code-review
glyphs. In Ghostty, use `JetBrainsMono Nerd Font Mono` for text. To give the selected
icons more room, install the regular `JetBrainsMono Nerd Font` variant too and set:

```ini
font-family = JetBrainsMono Nerd Font Mono
font-codepoint-map = U+EA79,U+EB2C,U+EBB1,U+EC15,U+EC37,U+EC81-U+EC82=JetBrainsMono Nerd Font
```

Font mappings apply to new Ghostty tabs/windows after reloading its config.

### Sidebar

- **`prefix + B`** (uppercase) toggles a left sidebar in the current window.
- **`prefix + g`** opens or focuses that window's sidebar.
- **Tab** returns to the work pane without closing the sidebar. Normal tmux pane
  navigation also works (`Ctrl-h`/`Ctrl-l` with this repository's configuration).
- **Esc** or **q** closes it while in hotkey mode; Esc first exits search when
  searching. The toggle binding also closes it from another pane.
- `j`/`k`, `h`/`l`, numeric jumps, and Enter retain the grouped list controls.
  Selecting a session leaves the sidebar alive and focuses a work pane in the
  destination session, not its sidebar.

This mode always uses the modern grouped list and omits the preview. Sidebars
belong to individual windows: switching windows or sessions does not move the
sidebar with you. Use the binding to open one in the destination if desired.
The popup bindings remain unchanged. Keep `session-sidebar.py` beside the other
switcher source files; the standard symlink installation finds it automatically.

### Stages

Every session sits in one stage, shown as a colored icon/label and the board's
column. It is **derived from the worktree's GitHub PR**, so the board mostly
keeps itself in order:

| Stage          | Codicon / color | Derived when                   |
| -------------- | --------------- | ------------------------------ |
| `unclassified` | coffee only / gold | no branch, or the repo's trunk |
| `in-progress`  | play / blue | a feature branch with no PR    |
| `self-review`  | code-review / amber | a draft PR                     |
| `in-review`    | check-all / cyan | an open, non-draft PR          |
| `merged`       | check-all / lavender | a merged or closed PR          |
| `experimental` | beaker / pink | never derived — set it by hand |

PR chips distinguish merged (lavender) from closed without merging (red).

Moving a card (or pressing a stage key in the list) writes an override to the
session's `@state` option, which wins from then on; `d` clears it and hands the
session back to derivation. Two exceptions keep the two rules from fighting: a
**merged PR is terminal** and outranks a pipeline override, so a landed branch
can't sit in `in-review` on a stale keypress — and **`experimental` is exempt**
from that, since it parks a session outside the pipeline rather than placing it
inside one.

Stage logic lives only in `session-switcher.sh`, which the board reads via
`--json`; the board is a renderer, so the two views cannot disagree.

### Setup

```sh
mkdir -p ~/.config/tmux
ln -sfn "$PWD/tmux/tmux.conf"           ~/.config/tmux/tmux.conf
ln -sfn "$PWD/tmux/session-switcher.sh" ~/.config/tmux/session-switcher.sh
ln -sfn "$PWD/tmux/session-board.sh"    ~/.config/tmux/session-board.sh
tmux source-file ~/.config/tmux/tmux.conf   # or restart tmux
```

`scripts/install-dotfiles.sh` does exactly this, so on a new machine just run
that. Symlinks rather than copies: `session-board.sh` resolves its own path back
to this repo to find the board bundle (falling back to `~/.helpful`), and edits
here then take effect immediately.

The board ships as a committed, self-contained bundle
(`tmux/board/dist/session-board.mjs`), so a machine needs only `node` — no
install, no network. Rebuild it after editing `tmux/board/src`:

```sh
cd tmux/board && npm install && npm run build
```

For the `l` key, name your Linear workspace — the slug in your issue URLs,
`https://linear.app/<slug>/issue/…`. Like `~/.zshrc.local`, this file is
per-machine and never committed:

```sh
echo your-workspace-slug > ~/.config/tmux/linear-workspace
```

`$LINEAR_WORKSPACE` overrides it, but exporting it from `~/.zshrc.local` won't
reach the popup — `display-popup` runs a non-interactive shell that never sources
`.zshrc`, so use the file.

### Prerequisites

| Tool               | Why                                       | Notes                                                                                                                                                                  |
| ------------------ | ----------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **fzf ≥ 0.73**     | the `prefix + s` popup and its `/` search | the search mode uses `enable-search`/`change-header`/`rebind`/`backward-eof`/`$FZF_INPUT_STATE`; older fzf errors out. `brew install fzf`.                             |
| **tmux ≥ 3.2**     | `display-popup` used by `bind s`          | `brew install tmux`.                                                                                                                                                   |
| **Python ≥ 3.9**   | pane-level agent status and hook handling | Uses the standard library; no Python packages to install. |
| **node ≥ 20**      | the `prefix + b` board                    | only to run the committed bundle. tmux inherits `PATH` from the shell that started the server, so a node installed since then needs `tmux kill-server` to be seen.     |
| **gh**             | PR chips, and every derived stage         | authenticated (`gh auth login`). Without it stages fall back to branch-only: `unclassified` or `in-progress`.                                                          |
| **TPM** (optional) | `tmux-resurrect` + `tmux-continuum`       | `git clone https://github.com/tmux-plugins/tpm ~/.config/tmux/plugins/tpm`, then `prefix + I`. Without it the switcher still works; only session save/restore is lost. |

### Keys — list (`prefix + s`)

| Key                               | Action                                                                                  |
| --------------------------------- | --------------------------------------------------------------------------------------- |
| digits                            | jump to that row                                                                        |
| `j` / `k`                         | move cursor                                                                             |
| `C-j` / `C-k`                     | reorder the session up / down                                                           |
| `u` / `a` / `s` / `r` / `m` / `e` | set stage: unclassified / in-progress / self-review / in-review / merged / experimental |
| `d`                               | clear the override — back to the PR-derived stage                                       |
| `b`                               | switch to the board view                                                                |
| `Tab`                             | cycle the previewed pane                                                                |
| `o`                               | open the session's GitHub PR — or its branch, if no PR                                  |
| `l`                               | open the session's Linear issue                                                         |
| `C-x`                             | clean the work session: worktree, branch, tmux session                                  |
| `/`                               | vim-style search: type to filter; empty ⌫ or `Esc` exits                                |
| `↵`                               | switch to the session                                                                   |

### Keys — board (`prefix + b`)

| Key                    | Action                                                 |
| ---------------------- | ------------------------------------------------------ |
| `h` / `l` or `←` / `→` | move between columns                                   |
| `j` / `k` or `↑` / `↓` | move between cards                                     |
| `H` / `L`              | **move the card** to the previous / next column        |
| `d`                    | clear the override — back to the PR-derived stage      |
| `p`                    | toggle a live preview strip of the selected session    |
| `o`                    | open the session's GitHub PR — or its branch, if no PR |
| `i`                    | open the session's Linear issue                        |
| `C-x` / `X`            | clean the work session: worktree, branch, tmux session |
| `/`                    | search: type to filter across all columns; `Esc` exits |
| `Tab`                  | switch to the list view                                |
| `↵`                    | switch to the session                                  |
| `q` / `Esc`            | close the board                                        |

The cursor is anchored to a session, not a slot: when a PR lands and its card
jumps columns under you, the cursor follows it.

### Agent indicators

The Nerd Font Claude and OpenAI icons identify Claude and Codex: `!` needs input, `▶` is working,
`✓` finished, and `·` is idle. Status is recorded per pane and summarized per
session in that priority order, so a working agent cannot hide another agent's
input request. The list refreshes every two seconds; the board uses the same data.

Hooks live in `codex/hooks.json` and the Claude settings template. Keep the live
`~/.claude/settings.json` status hooks in sync with the template. Review newly
added Codex hooks in `/hooks` before using them; existing hook command definitions
are preserved. Existing agents populate pane status on their next lifecycle event.

Interruptions, tool failures, session exits, and subagent events have separate
handling. Claude has no interrupt hook, so its explicit transcript interruption
marker is used as a best-effort fallback. Permission status may remain waiting
until the approved tool returns, because there is no approval-resolved hook.

Run status regression tests with `python3 -m unittest discover -s tmux/tests -v`.

### Stage keys outside the popups

`prefix + C-u` / `C-a` / `C-p` / `C-v` / `C-g` / `C-e` set the **attached**
session's stage (unclassified / in-progress / self-review / in-review / merged /
experimental) and `prefix + C-d` clears the override. Self-review is `C-p`
because `C-s` belongs to tmux-resurrect's save.

## zsh

`.zshrc` is the shared shell config. **Secrets and work-specific settings are
not in it** — they live in `~/.zshrc.local` (per-machine, never committed),
which `.zshrc` sources at the end.

### Setup

```sh
ln -sf "$PWD/.zshrc" ~/.zshrc   # from the repo root (or `cp` if the repo lives elsewhere)
```

Then create `~/.zshrc.local` with this machine's secrets / work bits, e.g.:

```sh
export GITHUB_PAT_TOKEN="…"
AWS_PROFILE=…
alias dev='…'
```

## Ghostty

`ghostty/config.ghostty` — terminal config (opacity, blur, working-directory
inheritance, URL linking). On macOS, Ghostty loads it from the app-support
directory:

```sh
ln -sf "$PWD/ghostty/config.ghostty" \
  ~/Library/"Application Support"/com.mitchellh.ghostty/config.ghostty
```
