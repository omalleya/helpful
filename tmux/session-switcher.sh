#!/usr/bin/env bash
#
# Interactive tmux session switcher, launched in an fzf popup by `prefix + s`.
# Browse and switch sessions, watch a live pane preview, set a per-session
# status icon, and reorder the list. fzf runs the --* subcommands below via
# its key bindings; each writes state and asks fzf to reload/refresh.
#
# Each row also shows its worktree's GitHub PR (branch glyph + number, colored
# by state) when one exists; `o` opens it in the browser. PR state is cached
# and warmed in the background, so drawing the list never blocks on gh.
#
# Rows whose branch carries a Linear issue key (`aidan/arc-215-…`) show it as a
# dim chip; `l` opens that issue in the browser.
#
# `b` hands off to the kanban board view (session-board.sh, `prefix + b`), which
# renders the same sessions as cards in stage columns. Both views share this
# script's stage vocabulary and `--json` output, so the board is a renderer only
# and stage logic lives in exactly one place.
#
set -euo pipefail
export HELPFUL_SWITCHER_MODE="${HELPFUL_SWITCHER_MODE:-popup}"

# Transient: index of the pane currently shown in the preview.
STATE_FILE="${TMPDIR:-/tmp}/tmux-session-switcher.paneidx"
# Transient: the digits typed so far for a numeric jump, plus a timestamp
# ("digits epoch") so a pause between keystrokes starts a fresh number.
DIGIT_FILE="${TMPDIR:-/tmp}/tmux-session-switcher.digits"
# Persisted: desired session order, one name per line.
ORDER_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/tmux/session-order"
# Cached PR state, one file per session (state⇥isDraft⇥number⇥url⇥title⇥ci, or the
# literal `none`). Warmed in the background by `--warm-prs`; the list only ever
# reads it, so rendering never blocks on the network.
PR_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/tmux-session-switcher/pr"
# Seconds a cached PR entry stays fresh before a warm refetches it.
PR_TTL=90
# PR cache change marker, cleared by the periodic list refresh.
PR_DIRTY="$PR_CACHE_DIR/.dirty"
# Machine-local Linear workspace slug, one line (e.g. `acme`). Kept out of this
# public repo; $LINEAR_WORKSPACE overrides it.
LINEAR_WS_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/tmux/linear-workspace"
# Transient: stamped when `l` puts a toast in the preview pane, so the periodic
# tick holds off its refresh long enough for the toast to be read.
TOAST_FILE="${TMPDIR:-/tmp}/tmux-session-switcher.toast"
TOAST_TTL=3
HELP_FILE="${TMPDIR:-/tmp}/tmux-session-switcher.help"
SELECTION_FILE="${TMPDIR:-/tmp}/tmux-session-switcher.selection"

# Absolute path to this script, so fzf key bindings can re-invoke its
# --* subcommands. Defined before the dispatch below, which references it.
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
if [ -z "${HELPFUL_SWITCHER_SOURCE_DIR:-}" ]; then
  export HELPFUL_SWITCHER_SOURCE_DIR="$(python3 -c 'import pathlib,sys; print(pathlib.Path(sys.argv[1]).resolve().parent)' "$SELF")"
fi
AGENT_STATE="$HELPFUL_SWITCHER_SOURCE_DIR/agent-state.py"
RENDERER="$(dirname "$AGENT_STATE")/session-switcher-render.py"
SIDEBAR="$HELPFUL_SWITCHER_SOURCE_DIR/session-sidebar.py"
case "${1:-}" in
  --sidebar-toggle) exec python3 "$SIDEBAR" toggle "$2" "${3:-}" ;;
  --sidebar-focus)  exec python3 "$SIDEBAR" focus "$2" "${3:-}" ;;
esac
STYLE_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/tmux/session-switcher-style"
export HELPFUL_SWITCHER_GROUPS="${XDG_CONFIG_HOME:-$HOME/.config}/tmux/session-switcher-groups.json"
if [ "${1:-}" = --style ]; then
  case "${2:-}" in
    classic|modern)
      mkdir -p "$(dirname "$STYLE_FILE")"
      printf '%s\n' "$2" > "$STYLE_FILE"
      printf 'Session switcher: %s. Reopen prefix + s.\n' "$2"
      ;;
    *) printf 'Usage: %s --style classic|modern\n' "$0" >&2; exit 2 ;;
  esac
  exit 0
fi
if [ -z "${HELPFUL_SWITCHER_STYLE:-}" ]; then
  HELPFUL_SWITCHER_STYLE=classic
  if [ -f "$STYLE_FILE" ]; then IFS= read -r HELPFUL_SWITCHER_STYLE < "$STYLE_FILE" || true; fi
fi
case "$HELPFUL_SWITCHER_STYLE" in modern) ;; *) HELPFUL_SWITCHER_STYLE=classic ;; esac
export HELPFUL_SWITCHER_STYLE

if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
  if [ -z "${1:-}" ]; then
    export HELPFUL_SWITCHER_RUNTIME="$(mktemp -d "${TMPDIR:-/tmp}/tmux-switcher.XXXXXX")"
    trap 'rm -f "$HELPFUL_SWITCHER_RUNTIME"/*; rmdir "$HELPFUL_SWITCHER_RUNTIME"' EXIT
  fi
  if [ -n "${HELPFUL_SWITCHER_RUNTIME:-}" ]; then
    STATE_FILE="$HELPFUL_SWITCHER_RUNTIME/paneidx"
    DIGIT_FILE="$HELPFUL_SWITCHER_RUNTIME/digits"
    TOAST_FILE="$HELPFUL_SWITCHER_RUNTIME/toast"
    HELP_FILE="$HELPFUL_SWITCHER_RUNTIME/help"
    SELECTION_FILE="$HELPFUL_SWITCHER_RUNTIME/selection"
  fi
fi

# ── Search mode (vim-style `/`) ─────────────────────────────────────────────
# Hotkey mode is fzf's --disabled state: the single letters below are actions,
# so typing can't filter. `/` flips to search mode (search enabled, those keys
# unbound so they type). Emptying the query or Esc flips back.
TYPING_KEYS='/,u,a,s,r,m,e,d,o,l,b,j,k,0,1,2,3,4,5,6,7,8,9'
# Ordered by importance, not by grouping: the preview window leaves the header
# around 72 columns and fzf truncates the rest, so the keys most worth
# discovering have to come first. Must stay one line — it is interpolated into
# the change-header() actions below, where a newline would break the bind spec.
HOTKEY_HEADER='#s jump  j/k move  ↵ switch  [b]oard  stage [u][a][s][r][m][e] [d]erive  [o]github↗ [l]inear↗  C-j/C-k order  Tab pane  C-x clean  / search'
SEARCH_HEADER='search: type to filter · empty ⌫ or Esc exits'
HOTKEY_PROMPT='session ▸ '
if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
  TYPING_KEYS="$TYPING_KEYS,?,h,L"
  if [ "$HELPFUL_SWITCHER_MODE" = sidebar ]; then TYPING_KEYS="$TYPING_KEYS,q"; fi
  HOTKEY_HEADER=''
  HOTKEY_PROMPT='▸ '
fi
ENTER_SEARCH="clear-query+enable-search+change-prompt(search ▸ )+change-header($SEARCH_HEADER)+unbind($TYPING_KEYS)"
EXIT_SEARCH="clear-query+disable-search+change-prompt($HOTKEY_PROMPT)+change-header($HOTKEY_HEADER)+rebind($TYPING_KEYS)+reload($SELF --list)"
if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
  ENTER_SEARCH="execute-silent($SELF --search-on)+$ENTER_SEARCH+reload($SELF --render)"
  EXIT_SEARCH="execute-silent($SELF --search-off)+$EXIT_SEARCH"
fi

# Sibling board view, launched by `b` (and by `prefix + b` directly).
BOARD="$(cd "$(dirname "$0")" && pwd)/session-board.sh"

# ── Stages ─────────────────────────────────────────────────────────────────
# A session's stage is the single status axis shared by both views: the board's
# columns, in order, and the list's icons. It is derived from the worktree's PR
# state, with a manual override in the session's `@state` user option.

STAGES='unclassified in-progress self-review in-review merged experimental'

stage_label() {
  case "$1" in
    in-progress)  printf '\033[34m  In progress\033[0m' ;;
    self-review)  printf '\033[33m  Self-review\033[0m' ;;
    in-review)    printf '\033[36m  In review\033[0m' ;;
    merged)       printf '\033[38;2;173;149;233m  Merged\033[0m' ;;
    experimental) printf '\033[35m  Experimental\033[0m' ;;
    *)            printf '\033[93m \033[0m' ;;
  esac
}

# True when $1 is one of the stages above, so a legacy or hand-typed `@state`
# value can't put a session in a column that doesn't exist.
is_stage() {
  case " $STAGES " in *" $1 "*) return 0 ;; esac
  return 1
}

# The stage a session sits in: its `@state` override when that names a real
# stage, else derived from the PR of the branch checked out in its worktree.
#
#   no branch, or the repo's trunk  → unclassified   (main checkout, non-repos)
#   a branch with no PR             → in-progress
#   draft PR                        → self-review
#   open PR                         → in-review
#   merged or closed PR             → merged
#
# A merged PR is terminal: it outranks a pipeline override, so a landed branch
# can't be stuck in `in-review` by a stale keypress. `experimental` is exempt —
# it parks a session outside the pipeline rather than placing it inside one, so
# it stays put whatever the PR does.
stage_for() {
  local override="$1" state="$2" isDraft="$3" branch="$4"
  [ "$override" = experimental ] && { printf 'experimental'; return 0; }
  case "$state" in
    MERGED | CLOSED) printf 'merged'; return 0 ;;
  esac
  if [ -n "$override" ] && is_stage "$override"; then
    printf '%s' "$override"
    return 0
  fi
  case "$state" in
    OPEN)
      if [ "$isDraft" = true ]; then printf 'self-review'; else printf 'in-review'; fi
      return 0
      ;;
  esac
  case "$branch" in
    '' | master | main | trunk) printf 'unclassified' ;;
    *)                         printf 'in-progress' ;;
  esac
}

session_path() {
  tmux display-message -p -t "=$1:" -F '#{?@helpful_sidebar,#{@helpful_sidebar_path},#{pane_current_path}}' 2>/dev/null
}

# Resolve HEAD through ordinary repos or linked worktrees without a git process.
session_branch() {
  local dir="${1:-}" gitdir="" line=""
  while [ -n "$dir" ] && [ "$dir" != / ]; do
    if [ -f "$dir/.git" ]; then
      IFS= read -r line < "$dir/.git" || true
      gitdir="${line#gitdir: }"
      case "$gitdir" in /*) ;; *) gitdir="$dir/$gitdir" ;; esac
      break
    elif [ -d "$dir/.git" ]; then
      gitdir="$dir/.git"
      break
    fi
    dir="${dir%/*}"
  done
  { [ -n "$gitdir" ] && [ -f "$gitdir/HEAD" ]; } || return 0
  line=""
  IFS= read -r line < "$gitdir/HEAD" || true
  case "$line" in
    ref:\ refs/heads/*) printf '%s' "${line#ref: refs/heads/}" ;;
    ?*)                 printf 'HEAD' ;;
  esac
  return 0
}

# The stage of $1 (session name) given its raw `@state` ($2) and branch ($3),
# reading PR state from cache only — never the network.
resolve_stage() {
  local name="$1" override="$2" branch="$3" cache state="" isDraft=""
  cache="$(pr_cache_file "$name")"
  if [ -f "$cache" ]; then
    IFS=$'\t' read -r state isDraft _ _ _ < "$cache" 2>/dev/null || true
  fi
  [ "$state" = none ] && state=""
  stage_for "$override" "$state" "$isDraft" "$branch"
}

# ── Session list ───────────────────────────────────────────────────────────

# Agent status is independent of the worktree's manual/PR-derived stage.
agent_glyph() {
  case "$2" in
    working) printf '\033[36m%s\356\251\267 \033[0m' "$1" ;;
    waiting) printf '\033[31m%s\356\252\242 \033[0m' "$1" ;;
    done)    printf '\033[32m%s\356\252\262 \033[0m' "$1" ;;
    idle)    printf '\033[90m%s\356\256\212 \033[0m' "$1" ;;
  esac
}

session_agent_states() {
  local name claude codex
  while IFS=$'\t' read -r name claude codex; do
    if [ "$name" = "$1" ]; then
      printf '%s %s\n' "$claude" "$codex"
      return
    fi
  done <<< "$agent_states"
  printf '%s\n' '- -'
}

# Display copy of a session name, capped at 20 columns so long worktree names
# don't shove the windows/agent/PR columns off the right edge; the full name
# stays in field 1 (the identity key). Padded to a fixed 20 columns by hand,
# since printf's width counts the ellipsis's bytes rather than its one column.
NAME_WIDTH=20
fit_name() {
  local n="$1"
  [ "${#n}" -gt "$NAME_WIDTH" ] && n="${n:0:$((NAME_WIDTH - 1))}…"
  printf '%s%*s' "$n" "$((NAME_WIDTH - ${#n}))" ''
}

# Display copy of a session name with a leading Linear key ($2) stripped, since
# that key already shows as its own chip — so `lc-26833-rfc-118-…` reads as
# `rfc-118-…` at a glance. Case-insensitive; the match must leave text behind,
# so a name that is only the key stays whole. Visual only — field 1 keeps the
# real name, so switching, reordering, and cleanup are unaffected.
strip_ticket() {
  local name="$1" key="$2" lname lkey
  [ -n "$key" ] || { printf '%s' "$name"; return 0; }
  lname=$(printf '%s' "$name" | tr 'A-Z' 'a-z')
  lkey=$(printf '%s' "$key" | tr 'A-Z' 'a-z')
  case "$lname" in
    "$lkey"-?*) printf '%s' "${name:$((${#key} + 1))}" ;;
    *)          printf '%s' "$name" ;;
  esac
}

# One line per session, expanded from tmux format $1, in display order: saved
# order first (skipping any session that no longer exists), then live sessions
# not yet in the order file, appended. Field 1 of the format must be the
# session name — it is the join key against the order file. A single tmux call
# and pure bash matching, since this runs on every render and keypress.
ordered_rows() {
  local fmt="$1" rows order="" name row
  rows=$(tmux list-sessions -F "$fmt" 2>/dev/null) || return 0
  if [ -f "$ORDER_FILE" ]; then order=$(<"$ORDER_FILE") || true; fi
  if [ -n "$order" ]; then
    while IFS= read -r name || [ -n "$name" ]; do
      [ -n "$name" ] || continue
      while IFS= read -r row; do
        [ "${row%%$'\t'*}" = "$name" ] && printf '%s\n' "$row"
      done <<< "$rows"
    done <<< "$order"
  fi
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    name="${row%%$'\t'*}"
    case $'\n'"$order"$'\n' in
      *$'\n'"$name"$'\n'*) ;;
      *) printf '%s\n' "$row" ;;
    esac
  done <<< "$rows"
}

# Session names in display order (see ordered_rows).
effective_order() {
  ordered_rows '#{session_name}'
}

# One fzf row per session: tab-separated name (field 1, the identity key)
# and the icon-prefixed display column (field 2), prefixed with a 1-based
# row number so digit keys can jump straight to it.
list_sessions() {
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
    emit_json | python3 "$RENDERER" list
    return
  fi
  local agent_states
  agent_states=$(python3 "$AGENT_STATE" --snapshot)
  ordered_rows '#{session_name}	#{?@state,#{@state},none}	#{session_windows}	#{?session_attached,*,-}	#{?@claude,#{@claude},-}	#{?@codex,#{@codex},-}	#{?@helpful_sidebar,#{@helpful_sidebar_path},#{pane_current_path}}' \
  | { index=0; while IFS=$'\t' read -r name state windows attached claude codex path; do
      index=$((index + 1))
      [ "$attached" = - ] && attached=""
      read -r claude codex <<< "$(session_agent_states "$name")"
      [ "$claude" = - ] && claude=""
      [ "$codex" = - ] && codex=""
      [ "$state" = none ] && state=""
      agents="$(agent_glyph '  ' "$claude") $(agent_glyph '  ' "$codex")"
      agents="${agents% }"; agents="${agents# }"
      # Resolved once: the stage and the Linear chip both want the branch.
      branch="$(session_branch "$path")"
      key="$(ticket_key "$name" "$path" "$branch")"
      lchip="$(linear_chip "$key")"
      chip="$(pr_chip "$name")"
      printf '%s\t%2d  %s  %s %sw%s%s%s%s\n' \
        "$name" "$index" "$(stage_label "$(resolve_stage "$name" "$state" "$branch")")" \
        "$(fit_name "$(strip_ticket "$name" "$key")")" "$windows" \
        "${attached:+  (attached)}" "${agents:+  $agents}" "${lchip:+  $lchip}" "${chip:+  $chip}"
    done; }
}

# ── Board data (--json) ────────────────────────────────────────────────────
# One JSON array of every session in display order, with its resolved stage and
# everything a card needs. The board view consumes only this, so both views
# agree on stage by construction and the board never reimplements the rules.

emit_json() {
  local first=1
  local target="${1:-}"
  local agent_states
  agent_states=$(python3 "$AGENT_STATE" --snapshot)
  printf '['
  # Every conditional needs a non-empty false-branch: tmux swallows the tab that
  # follows a `#{?cond,x,}`, which would silently shift every later field.
  ordered_rows '#{session_name}	#{?@state,#{@state},-}	#{session_windows}	#{?session_attached,1,0}	#{?@claude,#{@claude},-}	#{?@codex,#{@codex},-}	#{?@helpful_sidebar,#{@helpful_sidebar_path},#{pane_current_path}}' \
  | while IFS=$'\t' read -r name state windows attached claude codex path; do
      [ -z "$target" ] || [ "$name" = "$target" ] || continue
      local branch cache prState="" prDraft="" prNumber="" prUrl="" prTitle="" prCi=""
      read -r claude codex <<< "$(session_agent_states "$name")"
      [ "$state" = - ] && state=""
      [ "$claude" = - ] && claude=""
      [ "$codex" = - ] && codex=""
      branch="$(session_branch "$path")"
      cache="$(pr_cache_file "$name")"
      if [ -f "$cache" ]; then
        IFS=$'\t' read -r prState prDraft prNumber prUrl prTitle prCi < "$cache" 2>/dev/null || true
      fi
      [ "$prState" = none ] && prState=""
      [ "$first" = 1 ] || printf ','
      first=0
      local ticket
      ticket="$(ticket_key "$name" "$path" "$branch")"
      printf '{"name":"%s","display":"%s","stage":"%s","override":"%s","windows":%s,"attached":%s' \
        "$(json_escape "$name")" \
        "$(json_escape "$(strip_ticket "$name" "$ticket")")" \
        "$(stage_for "$state" "$prState" "$prDraft" "$branch")" \
        "$(json_escape "$state")" \
        "${windows:-0}" \
        "$([ "$attached" = 1 ] && printf 'true' || printf 'false')"
      printf ',"claude":"%s","codex":"%s","path":"%s","branch":"%s","ticket":"%s"' \
        "$(json_escape "$claude")" "$(json_escape "$codex")" \
        "$(json_escape "$path")" "$(json_escape "$branch")" \
        "$ticket"
      printf ',"pr":{"state":"%s","isDraft":%s,"number":"%s","url":"%s","title":"%s","ci":"%s"}}' \
        "$(json_escape "$prState")" \
        "$([ "$prDraft" = true ] && printf 'true' || printf 'false')" \
        "$(json_escape "$prNumber")" "$(json_escape "$prUrl")" \
        "$(json_escape "$prTitle")" "$(json_escape "$prCi")"
    done
  printf ']\n'
}

# JSON-safe copy of $1: backslash and quote escaped, then the whitespace control
# characters dropped — those are the ones that would actually break a JSON string
# and the only ones reachable here. Deliberately pure parameter expansion: the
# board re-reads this every couple of seconds, and piping each of ~150 fields per
# refresh through sed and tr cost well over a second in subprocesses alone.
#
# The bracket list is spelled out rather than written as the range
# `[$'\001'-$'\037']`, which silently matches nothing in bash 3.2 (macOS).
json_escape() {
  local value=${1//\\/\\\\}
  value=${value//\"/\\\"}
  printf '%s' "${value//[$'\t\r\n']/}"
}

# The stage vocabulary, one per line, in column order — so the board takes its
# columns from here rather than hardcoding a second copy of the list.
emit_stages() {
  printf '%s\n' $STAGES
}

# ── Git / PR state ─────────────────────────────────────────────────────────
# Each session's worktree branch may have a GitHub PR. Its state is cached per
# session (never fetched during render) so the list draws instantly; a
# background `--warm-prs` refetches stale entries. Colors: open=green,
# draft=gray, merged=purple, closed=red. Open PRs also get a CI mark:
# yellow running, red failed, green passed.

# Colored branch-glyph + PR-number chip for $1 (session name), read from cache.
# Prints nothing when there is no cache entry or the branch has no PR.
pr_chip() {
  local name="$1" cache state isDraft number ci="" color
  cache="$(pr_cache_file "$name")"
  [ -f "$cache" ] || return 0
  IFS=$'\t' read -r state isDraft number _ _ ci < "$cache" || return 0
  { [ -z "$state" ] || [ "$state" = none ]; } && return 0
  case "$state" in
    MERGED) color='38;2;173;149;233' ;;
    CLOSED) color=31 ;;
    OPEN)   if [ "$isDraft" = true ]; then color=90; else color=32; fi ;;
    *)      color=37 ;;
  esac
  printf '\033[%sm\356\251\244  %s\033[0m' "$color" "#$number"
  [ "$state" = OPEN ] || return 0
  case "$ci" in
    pending) printf ' \033[33m\356\251\261 \033[0m' ;;
    fail)    printf ' \033[31m\356\251\266 \033[0m' ;;
    pass)    printf ' \033[32m\356\252\262 \033[0m' ;;
  esac
  return 0
}

# Open $1's PR in the browser, falling back to its branch page when it has no
# PR (or the URL isn't cached yet). Backgrounded so fzf never waits on it.
open_pr() {
  local name="$1" cache url path branch
  cache="$(pr_cache_file "$name")"
  if [ -f "$cache" ]; then
    IFS=$'\t' read -r _ _ _ url _ < "$cache" 2>/dev/null || true
  fi
  if [ -n "${url:-}" ]; then
    open "$url" >/dev/null 2>&1 || xdg-open "$url" >/dev/null 2>&1 || true
    return 0
  fi
  path=$(session_path "$name") || return 0
  branch=$(git -C "$path" rev-parse --abbrev-ref HEAD 2>/dev/null) || return 0
  [ -n "$branch" ] || return 0
  ( cd "$path" 2>/dev/null && gh browse -b "$branch" >/dev/null 2>&1 ) &
}

# ── Linear ─────────────────────────────────────────────────────────────────
# A worktree's branch carries its Linear issue key (`aidan/arc-215-…` → ARC-215),
# rendered as a dim chip and opened by `l`.

# Issue key for $1 (session name) / $2 (worktree path): the first TEAM-123 token
# in the branch's last path segment, else the whole branch, else the session
# name. Match in-process; tr handles uppercasing on macOS Bash 3.2.
#
# $3 is the branch, when the caller already resolved it; omitted, it is looked up
# here.
ticket_key() {
  local name="$1" path="${2:-}" branch="${3:-}" src key=""
  [ -n "$branch" ] || branch="$(session_branch "$path")"
  for src in "${branch##*/}" "$branch" "$name"; do
    if [[ "$src" =~ ([A-Za-z]{2,}-[0-9]+) ]]; then
      key="${BASH_REMATCH[1]}"
      break
    fi
  done
  [ -n "$key" ] || return 0
  printf '%s' "$key" | tr 'a-z' 'A-Z'
}

# The workspace slug, from $LINEAR_WORKSPACE else a one-line machine-local file,
# so the slug never lands in this public repo. Empty when unconfigured.
linear_workspace() {
  local ws=""
  if [ -n "${LINEAR_WORKSPACE:-}" ]; then printf '%s' "$LINEAR_WORKSPACE"; return 0; fi
  if [ -f "$LINEAR_WS_FILE" ]; then
    # `|| true`, not `|| ws=""`: read returns 1 at EOF *after* setting ws, so a
    # file without a trailing newline would otherwise read as empty.
    IFS= read -r ws < "$LINEAR_WS_FILE" || true
    printf '%s' "$ws"
  fi
  return 0
}

# Dim issue-key chip for a pre-computed key ($1, see ticket_key). Prints nothing
# for an empty key. Always exits 0, like pr_chip.
linear_chip() {
  local key="$1"
  [ -n "$key" ] || return 0
  printf '\033[2m%s\033[0m' "$key"
}

# Open $1's Linear issue. Bound via transform, so stdout here is an fzf action
# list — every subcommand must be silenced. Nothing to do on success; a one-off
# toast when the branch has no key or no workspace is configured.
open_linear() {
  local name="$1" path key ws
  path=$(session_path "$name") || path=""
  key=$(ticket_key "$name" "$path") || key=""
  [ -n "$key" ] || { toast no-ticket; return 0; }
  ws=$(linear_workspace) || ws=""
  [ -n "$ws" ] || { toast no-workspace; return 0; }
  open "https://linear.app/$ws/issue/$key" >/dev/null 2>&1 \
    || xdg-open "https://linear.app/$ws/issue/$key" >/dev/null 2>&1 || true
  printf 'ignore\n'
}

# Linear issue URL for $1 (session name), or nothing when the branch carries no
# issue key or no workspace is configured. The board opens the browser itself, so
# unlike open_linear this prints a URL rather than fzf actions.
linear_url() {
  local name="$1" path key ws
  path=$(session_path "$name") || path=""
  key=$(ticket_key "$name" "$path") || key=""
  [ -n "$key" ] || return 0
  ws=$(linear_workspace) || ws=""
  [ -n "$ws" ] || return 0
  printf 'https://linear.app/%s/issue/%s\n' "$ws" "$key"
}

# Show $1's message in the preview pane. `preview` is fzf's one-off form, so the
# next refresh restores the live pane; TOAST_FILE holds tick() off until then.
toast() {
  : > "$TOAST_FILE"
  printf 'preview(%s --toast %s)\n' "$SELF" "$1"
}

# True while a toast is still fresh enough to stay on screen.
toast_active() {
  [ -f "$TOAST_FILE" ] || return 1
  [ "$(( $(date +%s) - $(mtime "$TOAST_FILE") ))" -lt "$TOAST_TTL" ]
}

# Body of a toast, rendered into the preview pane by `preview(…)` above.
toast_text() {
  case "$1" in
    no-ticket)    printf '\n  \342\232\240  no Linear issue key on this branch\n' ;;
    no-workspace) printf '\n  \342\232\240  no Linear workspace configured\n\n  echo your-slug > %s\n' "$LINEAR_WS_FILE" ;;
  esac
}

# Refetch every session whose cache is missing or older than PR_TTL, in
# parallel. Lock-guarded (self-healing after 30s) so overlapping runs — the
# synchronous warm on open and the periodic background one — don't collide.
warm_prs() {
  command -v gh >/dev/null 2>&1 || return 0
  mkdir -p "$PR_CACHE_DIR"

  local lock="$PR_CACHE_DIR/.lock" now
  now=$(date +%s)
  if [ -d "$lock" ] && [ "$((now - $(mtime "$lock")))" -gt 30 ]; then
    rmdir "$lock" 2>/dev/null || true
  fi
  mkdir "$lock" 2>/dev/null || return 0

  reap_pr_cache

  local name path cache
  while read -r name; do
    cache="$(pr_cache_file "$name")"
    if [ -f "$cache" ] && [ "$((now - $(mtime "$cache")))" -lt "$PR_TTL" ]; then
      continue
    fi
    path=$(session_path "$name") || continue
    git -C "$path" rev-parse --abbrev-ref HEAD >/dev/null 2>&1 || continue
    fetch_pr "$name" "$path" &
  done < <(tmux list-sessions -F '#{session_name}' 2>/dev/null)
  wait

  rmdir "$lock" 2>/dev/null || true
}

# Keep agent status live while fzf preserves the selected session with --track.
tick() {
  if [ "$HELPFUL_SWITCHER_MODE" = sidebar ]; then
    python3 "$SIDEBAR" sync "$TMUX_PANE" >/dev/null 2>&1 || true
  fi
  ( "$SELF" --warm-prs >/dev/null 2>&1 & )
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ] && [ -f "$HELP_FILE" ]; then printf 'ignore\n'; return 0; fi
  if toast_active; then printf 'ignore\n'; return 0; fi
  rm -f "$PR_DIRTY"
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
    printf 'reload-sync(%s --list)\n' "$SELF"
  else
    printf 'refresh-preview+reload(%s --list)\n' "$SELF"
  fi
}

# Query gh for the PR of the branch checked out in $2 (worktree path) and cache
# the result under $1 (session name). Caches the `none` sentinel when the
# branch has no PR, so it isn't retried until the entry goes stale.
#
# The title comes along for the board's card summaries; tabs and carriage
# returns are stripped from it because the cache line is tab-delimited.
#
# ci collapses statusCheckRollup to fail > pending > pass; a PR with no checks
# counts as pass. It goes last so older 5-field readers still parse the line.
fetch_pr() {
  local name="$1" path="$2" cache tmp line new old
  cache="$(pr_cache_file "$name")"
  new=none
  if line=$(cd "$path" 2>/dev/null && gh pr view \
        --json state,isDraft,number,url,title,statusCheckRollup \
        --jq '((.statusCheckRollup // []) | map(if .__typename == "StatusContext" then .state
                elif .status != "COMPLETED" then "PENDING" else .conclusion end)) as $c
              | (if any($c[]; IN("FAILURE","ERROR","TIMED_OUT","CANCELLED","ACTION_REQUIRED","STARTUP_FAILURE")) then "fail"
                 elif any($c[]; IN("PENDING","EXPECTED")) then "pending"
                 else "pass" end) as $ci
              | [.state,(.isDraft|tostring),(.number|tostring),.url,.title,$ci]|@tsv' \
        2>/dev/null | tr -d '\r' | head -1) && [ -n "$line" ]; then
    new="$line"
  fi
  old=""
  if [ -f "$cache" ]; then IFS= read -r old < "$cache" || true; fi
  tmp="$cache.$$"
  # `trap`-free cleanup: a killed warm would otherwise leave `<session>.<pid>`
  # litter in the cache dir forever, since nothing else knows the name.
  if printf '%s\n' "$new" > "$tmp" 2>/dev/null; then
    mv "$tmp" "$cache" 2>/dev/null || rm -f "$tmp"
  else
    rm -f "$tmp"
  fi
  [ "$new" = "$old" ] || : > "$PR_DIRTY"
}

# Drop cache entries for sessions that no longer exist, plus any `.<pid>` temp
# files left behind by a warm that was killed mid-write. Cheap, so it runs on
# every warm rather than needing its own schedule.
reap_pr_cache() {
  local name expected="" entry base
  while read -r name; do
    [ -n "$name" ] || continue
    expected="$expected$(basename "$(pr_cache_file "$name")")"$'\n'
  done < <(tmux list-sessions -F '#{session_name}' 2>/dev/null) || return 0
  [ -n "$expected" ] || return 0
  for entry in "$PR_CACHE_DIR"/*; do
    [ -f "$entry" ] || continue
    base=${entry##*/}
    case "$base" in .*) continue ;; esac
    grep -qxF "$base" <<< "$expected" || rm -f "$entry"
  done
}

# Cache-file path for a session name (slashes flattened for a safe filename).
pr_cache_file() {
  local key="$1"
  key=${key//\//_}
  printf '%s/%s' "$PR_CACHE_DIR" "$key"
}

# Modification time in epoch seconds, portable across BSD (macOS) and GNU stat.
mtime() { stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null || echo 0; }

# ── Reordering (Ctrl-j / Ctrl-k) ───────────────────────────────────────────

# Swap $target one slot up/down in the saved order and persist the result.
reorder() {
  local target="$1" dir="$2"
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
    python3 "$RENDERER" reorder "$HELPFUL_SWITCHER_RUNTIME/sessions.json" "$target" "$dir" "$ORDER_FILE"
    return
  fi
  local names=()
  while read -r name; do names+=("$name"); done < <(effective_order)

  local pos=-1 idx
  for idx in "${!names[@]}"; do
    [ "${names[$idx]}" = "$target" ] && pos=$idx
  done

  if [ "$pos" -ge 0 ]; then
    local swap=-1
    if [ "$dir" = up ] && [ "$pos" -gt 0 ]; then
      swap=$((pos - 1))
    elif [ "$dir" = down ] && [ "$pos" -lt $((${#names[@]} - 1)) ]; then
      swap=$((pos + 1))
    fi
    if [ "$swap" -ge 0 ]; then
      local tmp="${names[$pos]}"
      names[$pos]="${names[$swap]}"
      names[$swap]="$tmp"
    fi
  fi

  mkdir -p "$(dirname "$ORDER_FILE")"
  printf '%s\n' "${names[@]}" > "$ORDER_FILE"
}

# ── Clean a work session (Ctrl-x) ───────────────────────────────────────────

# Fully tear down a finished work session: remove each linked git worktree the
# session's panes live in, force-delete its branch, then kill the tmux session.
# Behind a y/N confirm. Pure git + tmux (no workmux, no hardcoded paths) so it
# works on any repo/computer. The main checkout is never removed, and the
# session the popup is attached to is never killed.
clean_session() {
  local name="$1"

  local current
  current=$(tmux display-message -p '#{session_name}' 2>/dev/null || true)
  if [ "$name" = "$current" ]; then
    printf 'Cannot clean "%s" — it is the session you are in. Switch away first.\n' "$name"
    read -rsn1 -p 'Press any key… ' </dev/tty || true
    return 0
  fi

  local roots=() branches=() mains=() path top main branch
  while IFS= read -r path; do
    top=$(git -C "$path" rev-parse --show-toplevel 2>/dev/null) || continue
    main=$(git -C "$path" worktree list --porcelain 2>/dev/null \
      | awk '/^worktree /{print $2; exit}')
    [ -z "$main" ] && continue
    [ "$top" = "$main" ] && continue
    case " ${roots[*]-} " in *" $top "*) continue ;; esac
    branch=$(git -C "$top" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
    roots+=("$top"); branches+=("$branch"); mains+=("$main")
  done < <(tmux list-panes -s -t "=$name" -f '#{!=:#{@helpful_sidebar},1}' -F '#{pane_current_path}' | sort -u)

  printf 'Clean work session "%s"?\n' "$name"
  printf '  kill tmux session : %s\n' "$name"
  local idx
  if [ "${#roots[@]}" -eq 0 ]; then
    printf '  (no linked worktree found — only the tmux session will be killed)\n'
  else
    for idx in "${!roots[@]}"; do
      printf '  remove worktree   : %s\n' "${roots[$idx]}"
      printf '  delete branch     : %s (force)\n' "${branches[$idx]:-<detached>}"
    done
    printf '  NOTE: --force discards any uncommitted changes / unmerged commits.\n'
  fi

  local ans
  printf 'Proceed? [y/N] '
  read -rn1 ans </dev/tty || true
  printf '\n'
  case "$ans" in
    y|Y) ;;
    *) printf 'cancelled\n'; return 0 ;;
  esac

  for idx in "${!roots[@]}"; do
    top="${roots[$idx]}"; main="${mains[$idx]}"; branch="${branches[$idx]}"
    if git -C "$main" worktree remove --force "$top"; then
      git -C "$main" worktree prune
      if [ -n "$branch" ] && [ "$branch" != HEAD ]; then
        git -C "$main" branch -D "$branch" || true
      fi
    else
      printf 'error: failed to remove worktree %s — leaving "%s" intact\n' "$top" "$name"
      read -rsn1 -p 'Press any key… ' </dev/tty || true
      return 0
    fi
  done

  tmux kill-session -t "=$name"

  rm -f "$(pr_cache_file "$name")"

  if [ -f "$ORDER_FILE" ] && grep -qxF "$name" "$ORDER_FILE"; then
    grep -vxF "$name" "$ORDER_FILE" > "$ORDER_FILE.tmp" && mv "$ORDER_FILE.tmp" "$ORDER_FILE"
  fi
}

# ── Live pane preview ──────────────────────────────────────────────────────

# Render one pane of $name: the one selected by STATE_FILE's offset, with the
# active pane first. Tab cycles the offset; `follow` mode anchors to the last
# real line so the newest output stays visible.
preview_session() {
  local name="$1" offset=0
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then reset_pane "$name"; fi
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ] && [ -f "$HELP_FILE" ]; then
    cat <<'HELP'
 SESSION SHORTCUTS                         ? close

 j / k        Move selection
 1–9          Jump by number (12 → row 12)
 h / l        Collapse / expand group
 Enter        Toggle group / switch session
 /            Search; Esc leaves search
 Tab          Next preview pane
 Ctrl-d / u   Scroll preview
 Ctrl-j / k   Reorder within group

 u / a        Unclassified / In progress
 s / r        Self-review / In review
 m / e        Merged / Experimental
 d            Derive stage from PR
 o / L        Open GitHub / Linear
 b            Open board
 Ctrl-x       Clean session (confirmation)
 Esc          Close switcher

 Restore the old style from your shell:
 ~/.config/tmux/session-switcher.sh --style classic
HELP
    return
  fi
  case "$name" in
    :stage:*) python3 "$RENDERER" group-preview "$HELPFUL_SWITCHER_RUNTIME/sessions.json" "$name"; return ;;
  esac
  [ -f "$STATE_FILE" ] && offset=$(cat "$STATE_FILE" 2>/dev/null || echo 0)

  local panes=()
  while read -r pane_id; do panes+=("$pane_id"); done < <(session_panes "$name")
  local count=${#panes[@]}
  [ "$count" -eq 0 ] && return 0

  local idx=$(( offset % count ))
  local pane_id="${panes[$idx]}"

  if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
    if [ -n "${HELPFUL_SWITCHER_RUNTIME:-}" ] && [ -f "$HELPFUL_SWITCHER_RUNTIME/sessions.json" ]; then
      python3 "$RENDERER" cached-preview "$HELPFUL_SWITCHER_RUNTIME/sessions.json" "$name" "$pane_id" "$((idx + 1))" "$count"
    else
      emit_json "$name" | python3 "$RENDERER" preview "$pane_id" "$((idx + 1))" "$count"
    fi
    return
  fi

  tmux display-message -p -t "$pane_id" \
    -F "  pane $((idx + 1))/$count  ▸ #{window_index}.#{pane_index} #{window_name} [#{pane_current_command}]"
  printf '\033[2m%s\033[0m\n' '──────────────────────────────────────────'
  tmux capture-pane -ep -t "$pane_id" | strip_trailing_blank_lines
}

# Pane ids for a session, active pane first, then window/pane order.
session_panes() {
  tmux list-panes -s -t "$1" -f '#{!=:#{@helpful_sidebar},1}' \
    -F '#{?pane_active,0,1}	#{window_index}	#{pane_index}	#{pane_id}' \
  | sort -n -k1,1 -k2,2 -k3,3 | cut -f4
}

# Drop trailing blank rows (ANSI-aware) so `follow` lands on real content.
strip_trailing_blank_lines() {
  awk '
    { line[NR] = $0 }
    END {
      last = 0
      for (i = 1; i <= NR; i++) {
        stripped = line[i]
        gsub(/\033\[[0-9;?]*[a-zA-Z]/, "", stripped)
        if (stripped !~ /^[[:space:]]*$/) last = i
      }
      for (i = 1; i <= last; i++) print line[i]
    }'
}

# ── Numeric jump (digit keys) ──────────────────────────────────────────────

# Accumulate typed digits into a row number and echo the fzf action that moves
# the cursor there, so numbers past 9 are reachable (type 1 then 2 → row 12).
# Keystrokes more than 2s apart start a fresh number, as does a value that
# would overshoot the list; a lone leading 0 is ignored.
jump_digit() {
  local digit="$1" buffer="" prev_epoch=0 now
  now=$(date +%s)
  if [ -f "$DIGIT_FILE" ]; then
    read -r buffer prev_epoch < "$DIGIT_FILE" 2>/dev/null || true
    [ "$((now - ${prev_epoch:-0}))" -gt 2 ] && buffer=""
  fi

  local total value
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
    total=$(python3 "$RENDERER" row-count "$HELPFUL_SWITCHER_RUNTIME/rows")
  else
    total=$(effective_order | wc -l | tr -d ' ' || true)
  fi
  value=$((10#${buffer}${digit}))
  [ "$value" -gt "$total" ] && value=$((10#$digit))

  if [ "$value" -lt 1 ]; then
    : > "$DIGIT_FILE"
    return 0
  fi

  printf '%s %s\n' "$value" "$now" > "$DIGIT_FILE"
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
    python3 "$RENDERER" jump "$HELPFUL_SWITCHER_RUNTIME/rows" "$value"
  else
    printf 'pos(%d)\n' "$value"
  fi
}

reset_pane() {
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ] && [ -n "${1:-}" ]; then
    local previous=""
    [ ! -f "$SELECTION_FILE" ] || previous=$(<"$SELECTION_FILE")
    [ "$previous" != "$1" ] || return 0
    printf '%s' "$1" > "$SELECTION_FILE"
  fi
  rm -f "$TOAST_FILE" "$HELP_FILE" 2>/dev/null || true
  echo 0 > "$STATE_FILE"
}

group_action() {
  if [ ! -f "$HELPFUL_SWITCHER_RUNTIME/sessions.json" ]; then
    printf 'ignore\n'
    return
  fi
  python3 "$RENDERER" group-action "$HELPFUL_SWITCHER_RUNTIME/sessions.json" "$1" "$2"
  printf 'reload-sync(%s --render)\n' "$SELF"
}

# ── Subcommand dispatch (called by the fzf key bindings) ────────────────────

case "${1:-}" in
  --stage|--move-up|--move-down|--clean|--open-pr|--open-linear|--linear-url)
    case "${2:-}" in :stage:*) printf 'ignore\n'; exit 0 ;; esac ;;
esac

case "${1:-}" in
  --render)       if [ -f "$HELPFUL_SWITCHER_RUNTIME/sessions.json" ]; then
                    python3 "$RENDERER" render "$HELPFUL_SWITCHER_RUNTIME/sessions.json"
                  fi
                  exit 0 ;;
  --search-on)    : > "$HELPFUL_SWITCHER_RUNTIME/search"; exit 0 ;;
  --search-off)   rm -f "$HELPFUL_SWITCHER_RUNTIME/search"; exit 0 ;;
  --group)        group_action "$2" "$3"; exit 0 ;;
  --enter)        case "$2" in
                    :stage:*) group_action "$2" toggle ;;
                    *) if [ "$HELPFUL_SWITCHER_MODE" = sidebar ]; then
                         python3 "$SIDEBAR" switch "$2" "$TMUX_PANE" || true
                         printf 'ignore\n'
                       elif tmux switch-client -t "=$2"; then printf 'accept\n'; else printf 'ignore\n'; fi ;;
                  esac
                  exit 0 ;;
  --stage)        if [ "$3" = derive ]; then tmux set-option -t "=$2:" -u @state
                  else tmux set-option -t "=$2:" @state "$3"; fi
                  exit 0 ;;
  --list)         list_sessions; exit 0 ;;
  --json)         emit_json; exit 0 ;;
  --stages)       emit_stages; exit 0 ;;
  --preview)      preview_session "$2"; exit 0 ;;
  --next-pane)    offset=0; [ -f "$STATE_FILE" ] && offset=$(cat "$STATE_FILE" 2>/dev/null || echo 0)
                  rm -f "$HELP_FILE"
                  echo $((offset + 1)) > "$STATE_FILE"; exit 0 ;;
  --reset-pane)   reset_pane "${2:-}"; exit 0 ;;
  --sidebar-focus-row)
                  if [ -f "$HELPFUL_SWITCHER_RUNTIME/initial-refresh" ]; then reset_pane "$2"; fi
                  exit 0 ;;
  --restore-selection)
                  actions=$(python3 "$RENDERER" restore "$SELECTION_FILE" "$2")
                  if [ ! -f "$HELPFUL_SWITCHER_RUNTIME/initial-refresh" ]; then
                    : > "$HELPFUL_SWITCHER_RUNTIME/initial-refresh"
                    printf '%s+reload(%s --list)\n' "$actions" "$SELF"
                  else
                    printf '%s\n' "$actions"
                  fi
                  exit 0 ;;
  --toggle-help)  if [ -f "$HELP_FILE" ]; then rm -f "$HELP_FILE"; else : > "$HELP_FILE"; fi
                  exit 0 ;;
  --digit)        jump_digit "$2"; exit 0 ;;
  --reset-digits) : > "$DIGIT_FILE"; exit 0 ;;
  --move-up)      reorder "$2" up; exit 0 ;;
  --move-down)    reorder "$2" down; exit 0 ;;
  --clean)        clean_session "$2"; exit 0 ;;
  --open-pr)      open_pr "$2"; exit 0 ;;
  --open-linear)  open_linear "$2"; exit 0 ;;
  --linear-url)   linear_url "$2"; exit 0 ;;
  --toast)        toast_text "$2"; exit 0 ;;
  --warm-prs)     warm_prs; exit 0 ;;
  --tick)         tick; exit 0 ;;
  --esc)          [ "${FZF_INPUT_STATE:-}" = enabled ] \
                    && printf '%s\n' "$EXIT_SEARCH" || printf 'abort\n'
                  exit 0 ;;
esac

# ── Interactive UI ─────────────────────────────────────────────────────────

echo 0 > "$STATE_FILE"
: > "$DIGIT_FILE"
rm -f "$PR_DIRTY" "$TOAST_FILE" "$HELP_FILE" "$SELECTION_FILE" 2>/dev/null || true

# Start the cursor on the session we launched from, not row 1. The popup is
# attached to that session, so display-message reports it.
CURRENT_INFO=$(tmux display-message -p '#{session_name}	#{pid}')
CURRENT=${CURRENT_INFO%%$'\t'*}
export HELPFUL_SWITCHER_SNAPSHOT="${XDG_CACHE_HOME:-$HOME/.cache}/tmux-session-switcher/sessions-${CURRENT_INFO##*$'\t'}.json"
# Each digit key feeds jump_digit, which returns the pos() action to run.
digit_binds=()
for digit in 0 1 2 3 4 5 6 7 8 9; do
  digit_binds+=(--bind="$digit:transform:$SELF --digit $digit")
done

if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
  export HELPFUL_SWITCHER_CURRENT="$CURRENT"
  style_args=(
    --read0 --print0 --gap=1 --gap-line=' ' --highlight-line --no-bold --no-hscroll
    --pointer=' ' --marker=' ' --gutter=' ' --info=inline-right --padding=1,1
    --preview-window='right,60%,border-left,follow,wrap,~10'
    --preview-label='' --no-track
    --footer='h/l fold  ↵ toggle/switch  / search  ? keys'
    --bind="h:transform:$SELF --group {1} collapse"
    --bind="l:transform:$SELF --group {1} expand"
    --bind="enter:transform:$SELF --enter {1}"
    --bind="L:transform:$SELF --open-linear {1}"
    --bind="?:execute-silent($SELF --toggle-help)+refresh-preview"
    # Restore by session name after loading; --track blocks input during reload.
    --bind="load:transform:$SELF --restore-selection {*f}"
    --bind="start:execute-silent($SELF --warm-prs >/dev/null 2>&1 &)"
    --bind="resize:reload($SELF --list)"
    --bind="focus:ignore"
  )
else
  start_pos=1
  if [ -n "$CURRENT" ]; then
    found=$(effective_order | grep -nxF -- "$CURRENT" | head -1 | cut -d: -f1 || true)
    [ -n "$found" ] && start_pos=$found
  fi
  style_args=(
    --track
    --preview-window='right,60%,follow'
    --preview-label=' Tab: next pane · live '
    --bind="start:pos($start_pos)+execute-silent($SELF --warm-prs >/dev/null 2>&1 &)"
    --bind="enter:execute-silent(tmux switch-client -t ={1})+accept"
    --bind="l:transform:$SELF --open-linear {1}"
    --bind="focus:execute-silent($SELF --reset-pane {1})+refresh-preview"
  )
fi

if [ "$HELPFUL_SWITCHER_MODE" = sidebar ]; then
  style_args+=(
    --preview-window=hidden --padding=0,1
    --bind="focus:execute-silent($SELF --sidebar-focus-row {1})"
    --footer='Tab work · Esc/q close'
    --bind="tab:execute-silent(python3 $SIDEBAR leave $TMUX_PANE)"
    --bind="q:abort"
    --bind="b:ignore"
    --bind="?:execute-silent(tmux display-message 'Sidebar: j/k move · h/l fold · Enter switch · / search · L Linear · Tab work · Esc/q close')"
  )
fi

initial_list() {
  if [ "$HELPFUL_SWITCHER_STYLE" = modern ]; then
    python3 "$RENDERER" cached-list "$HELPFUL_SWITCHER_SNAPSHOT"
  else
    list_sessions
  fi
}

initial_list | fzf \
  "${digit_binds[@]}" \
  --sync \
  --ansi \
  --disabled \
  --layout=reverse \
  --delimiter='\t' --with-nth=2 --no-sort \
  --id-nth=1 \
  --prompt="$HOTKEY_PROMPT" \
  --header="$HOTKEY_HEADER" \
  --bind="/:$ENTER_SEARCH" \
  --bind="backward-eof:$EXIT_SEARCH" \
  --bind="esc:transform:$SELF --esc" \
  --preview="$SELF --preview {1}" \
  --bind="j:execute-silent($SELF --reset-digits)+down,k:execute-silent($SELF --reset-digits)+up" \
  --bind="u:execute-silent($SELF --stage {1} unclassified)+reload($SELF --list)" \
  --bind="a:execute-silent($SELF --stage {1} in-progress)+reload($SELF --list)" \
  --bind="s:execute-silent($SELF --stage {1} self-review)+reload($SELF --list)" \
  --bind="r:execute-silent($SELF --stage {1} in-review)+reload($SELF --list)" \
  --bind="m:execute-silent($SELF --stage {1} merged)+reload($SELF --list)" \
  --bind="e:execute-silent($SELF --stage {1} experimental)+reload($SELF --list)" \
  --bind="d:execute-silent($SELF --stage {1} derive)+reload($SELF --list)" \
  --bind="b:become($BOARD)" \
  --bind="o:execute-silent($SELF --open-pr {1})" \
  --bind="ctrl-j:execute-silent($SELF --move-down {1})+reload($SELF --list)" \
  --bind="ctrl-k:execute-silent($SELF --move-up {1})+reload($SELF --list)" \
  --bind="ctrl-x:execute($SELF --clean {1})+reload($SELF --list)" \
  --bind="every(2):transform:$SELF --tick" \
  --bind="tab:execute-silent($SELF --next-pane)+refresh-preview" \
  --bind="ctrl-d:preview-half-page-down,ctrl-u:preview-half-page-up" \
  "${style_args[@]}"
