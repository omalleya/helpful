#!/usr/bin/env bash
# Preserve existing hook commands while recording each pane's lifecycle events.
set -euo pipefail
[ -n "${TMUX_PANE:-}" ] || exit 0
exec python3 "$(cd "$(dirname "$0")" && pwd)/agent-state.py" "$@"
