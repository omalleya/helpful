#!/usr/bin/env bash
# Tear down a git worktree once its work is merged: run the repo's own
# per-worktree teardown, stop processes still running inside it, kill its tmux
# session, remove the worktree and delete its local branches. The counterpart
# to create-ws. Works in any git repo.
#
# Usage:
#   clean-ws.sh [--dry-run] [--force] [--teardown <cmd> | --no-teardown] \
#     [--repo <path>] [target ...]
#
#   target           worktree path, worktree directory name, or branch.
#                    Default: the worktree containing the current directory.
#
# Options:
#   --dry-run        run the checks and print the plan; change nothing.
#   --force          skip the merged/clean checks (uncommitted or unmerged work
#                    is lost).
#   --teardown <cmd> command to run inside the worktree before removing it.
#                    Default: the package.json "worktree:destroy" script, if any.
#   --no-teardown    skip the teardown command.
#   --repo <path>    repo to resolve targets in (default: current directory).
set -euo pipefail

DRY_RUN=""
FORCE=""
TEARDOWN=""
NO_TEARDOWN=""
REPO_ARG=""
TARGETS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --force) FORCE=1; shift ;;
    --teardown) TEARDOWN="${2:-}"; shift 2 ;;
    --teardown=*) TEARDOWN="${1#*=}"; shift ;;
    --no-teardown) NO_TEARDOWN=1; shift ;;
    --repo) REPO_ARG="${2:-}"; shift 2 ;;
    --repo=*) REPO_ARG="${1#*=}"; shift ;;
    -*) echo "error: unknown option: $1" >&2; exit 1 ;;
    *) TARGETS+=("$1"); shift ;;
  esac
done

REPO_CWD="${REPO_ARG:-$PWD}"
if ! git -C "$REPO_CWD" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "error: not a git repository: $REPO_CWD" >&2
  exit 1
fi
MAIN_ROOT="$(git -C "$REPO_CWD" worktree list --porcelain | awk '/^worktree /{print $2; exit}')"
[ ${#TARGETS[@]} -eq 0 ] && TARGETS=("$(git -C "$REPO_CWD" rev-parse --show-toplevel)")

detect_default_branch() {
  local head
  head="$(git -C "$MAIN_ROOT" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  if [ -n "$head" ]; then printf '%s' "$head"; return; fi
  if git -C "$MAIN_ROOT" show-ref --verify --quiet refs/remotes/origin/main; then
    printf 'origin/main'; return
  fi
  printf 'origin/master'
}

# Prints "<path> <branch>" for the worktree matching a path, directory name or
# branch. The branch is empty for a detached worktree.
resolve_target() {
  local want="$1" abs="" path="" branch=""
  [ -d "$want" ] && abs="$(cd "$want" && pwd -P)"
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) path="${line#worktree }"; branch="" ;;
      "branch refs/heads/"*) branch="${line#branch refs/heads/}" ;;
      "")
        if [ "$path" = "$abs" ] || [ "${path##*/}" = "$want" ] || [ "$branch" = "$want" ]; then
          printf '%s %s\n' "$path" "$branch"
          return 0
        fi ;;
    esac
  done < <(git -C "$MAIN_ROOT" worktree list --porcelain; echo)
  return 1
}

ANCESTORS=""
pid=$$
while [ -n "$pid" ] && [ "$pid" -gt 1 ]; do
  ANCESTORS="$ANCESTORS $pid"
  pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')"
done

cwd_of() {
  lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p'
}

# The root of the process tree to leave running: the highest ancestor of this
# script that started inside the worktree (the agent session doing the
# cleanup), or this script when none did.
protected_root() {
  local dir="$1" root=$$ pid cwd
  for pid in $ANCESTORS; do
    cwd="$(cwd_of "$pid")"
    case "$cwd" in "$dir"|"$dir"/*) root="$pid" ;; esac
  done
  echo "$root"
}

is_under() {
  local pid="$1" root="$2"
  while [ -n "$pid" ] && [ "$pid" -gt 1 ]; do
    [ "$pid" = "$root" ] && return 0
    pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')"
  done
  return 1
}

# PIDs whose working directory is inside the worktree, outside the protected
# tree and not an ancestor of this script.
processes_in() {
  local dir="$1" root pid="" line
  root="$(protected_root "$dir")"
  lsof -a -d cwd -F pn 2>/dev/null | while IFS= read -r line; do
    case "$line" in
      p*) pid="${line#p}" ;;
      n*)
        case "${line#n}" in
          "$dir"|"$dir"/*)
            case "$ANCESTORS " in *" $pid "*) continue ;; esac
            # A pid that already exited was one of this script's subshells.
            kill -0 "$pid" 2>/dev/null || continue
            is_under "$pid" "$root" || is_under "$pid" $$ || echo "$pid" ;;
        esac ;;
    esac
  done | sort -u
}

kill_tree() {
  local child
  for child in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$child"; done
  kill "$1" 2>/dev/null || true
}

# Why a worktree is not safe to remove; prints nothing when it is.
merge_blockers() {
  local dir="$1" branch="$2" default="$3" status pr_head
  status="$(git -C "$dir" status --porcelain)"
  [ -n "$status" ] && echo "uncommitted changes:" && echo "$status" | head -10 | sed 's/^/    /'
  [ -z "$branch" ] && return 0
  if git -C "$MAIN_ROOT" merge-base --is-ancestor "$branch" "$default" 2>/dev/null; then
    return 0
  fi
  # Squash and rebase merges leave the branch's commits off the default
  # branch, so fall back to the merged pull request's head.
  if command -v gh >/dev/null 2>&1; then
    pr_head="$(cd "$MAIN_ROOT" && gh pr list --head "$branch" --state merged --limit 1 \
      --json headRefOid --jq '.[0].headRefOid // ""' 2>/dev/null || true)"
    if [ -n "$pr_head" ]; then
      git -C "$MAIN_ROOT" merge-base --is-ancestor "$branch" "$pr_head" 2>/dev/null && return 0
      echo "commits after the merged pull request:"
      git -C "$MAIN_ROOT" log --oneline "$pr_head..$branch" | head -10 | sed 's/^/    /'
      return 0
    fi
  fi
  echo "branch '$branch' is not merged into $default and has no merged pull request"
}

git -C "$MAIN_ROOT" fetch origin --quiet --prune || true
DEFAULT="$(detect_default_branch)"
status=0

for target in "${TARGETS[@]}"; do
  if ! resolved="$(resolve_target "$target")"; then
    echo "error: no worktree matches '$target'" >&2
    status=1
    continue
  fi
  dir="${resolved%% *}"
  branch="${resolved#* }"
  name="${dir##*/}"
  echo "== $name ($dir, branch ${branch:-detached})"

  if [ "$dir" = "$MAIN_ROOT" ]; then
    echo "   skipped: this is the main checkout"
    status=1
    continue
  fi

  blockers="$(merge_blockers "$dir" "$branch" "$DEFAULT")"
  if [ -n "$blockers" ] && [ -z "$FORCE" ]; then
    echo "   not removed:"
    echo "$blockers" | sed 's/^/   /'
    status=2
    continue
  fi
  [ -n "$blockers" ] && echo "   --force: discarding:" && echo "$blockers" | sed 's/^/   /'

  teardown="$TEARDOWN"
  if [ -z "$teardown" ] && [ -z "$NO_TEARDOWN" ] && [ -f "$dir/package.json" ] \
    && grep -q '"worktree:destroy"' "$dir/package.json"; then
    pm=npm
    [ -f "$dir/pnpm-lock.yaml" ] && pm=pnpm
    [ -f "$dir/yarn.lock" ] && pm=yarn
    teardown="$pm run worktree:destroy"
  fi
  [ -n "$NO_TEARDOWN" ] && teardown=""
  pids="$(processes_in "$dir" | tr '\n' ' ')"
  session=""
  if command -v tmux >/dev/null 2>&1 && tmux has-session -t "=$name" 2>/dev/null; then
    session="$name"
  fi
  backups="$(git -C "$MAIN_ROOT" for-each-ref --format='%(refname:short)' "refs/heads/backup/$name*" | tr '\n' ' ')"

  echo "   teardown : ${teardown:-none}"
  echo "   processes: ${pids:-none}"
  echo "   tmux     : ${session:-none}"
  echo "   branches : ${branch:-none} ${backups}"
  [ -n "$DRY_RUN" ] && continue

  if [ -n "$teardown" ]; then
    # Answer a y/N confirmation if the teardown asks for one.
    (cd "$dir" && printf 'y\n' | eval "$teardown") || echo "   warning: teardown failed; continuing"
  fi

  for pid in $(processes_in "$dir"); do kill_tree "$pid"; done
  sleep 2
  for pid in $(processes_in "$dir"); do kill -9 "$pid" 2>/dev/null || true; done

  if [ -n "$session" ]; then
    if [ -n "${TMUX:-}" ] && [ "$(tmux display-message -p '#S')" = "$session" ]; then
      echo "   tmux session '$session' is the current one; close it yourself"
    else
      tmux kill-session -t "=$session"
    fi
  fi

  # --force is safe here: the checks above (or the caller's --force) already
  # cleared uncommitted work, and anything left is build output.
  git -C "$MAIN_ROOT" worktree remove --force "$dir" 2>/dev/null || true
  if [ -d "$dir" ]; then
    case "$dir" in
      "$MAIN_ROOT"/*) rm -rf "$dir" ;;
      *) echo "   warning: $dir is outside the repo; left in place" ;;
    esac
  fi
  git -C "$MAIN_ROOT" worktree prune

  for b in $branch $backups; do
    git -C "$MAIN_ROOT" branch -D "$b" >/dev/null && echo "   deleted branch $b"
  done
  echo "   removed $dir"
done

exit "$status"
