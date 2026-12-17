---
name: show-me-your-work
description: Only when the user explicitly requests show-me-your-work or a decision trail, log decisions and have a second agent flag what to check. Long-running or unattended work alone does not trigger this skill.
---

# Show me your work

Keep one decision log per task so the user can trust the result by reading a short table and following its evidence, instead of reading the transcript.

## The log

A TSV file with one row per decision or checkpoint. Columns: `ts`, `phase`, `decision`, `why`, `evidence`, `result`.

- `evidence` is a pointer, never prose: a commit SHA, PR number, `file:line`, command plus exit code, or an artifact path.
- `result` is the observed outcome: `tests green`, `reverted`, `VERIFIED`, `NOT VERIFIED`, `INCONCLUSIVE`, or `open`.

Append rows with this skill's helper, `scripts/log.sh <logfile> <phase> <decision> <why> <evidence> <result>`. It stamps the time, writes the header on first use, and keeps each cell on one line.

Write rows the way you would tell a teammate what you did. Plain words, concrete actions.

## When to log

Log forks chosen, units completed with their check result, pivots and reverts with their trigger, blockers, and the final verdict. In a loop, log one row per iteration. Skip trivial actions.

The log is append-only. A wrong call gets a new row that supersedes it; never edit history.

## Where it lives

Default to `.audit/<task-slug>.tsv` at the repo root. Keep it out of git: if `git check-ignore -q .audit` fails, append `.audit/` to the file printed by `git rev-parse --git-path info/exclude`. Leave the log uncommitted unless the user explicitly asks to commit it.

## Audit before handing back

1. Walk the log against what you actually did this session. Every row maps to a real action, and every evidence pointer resolves and shows what the row claims. Add missing forks, pivots, or abandoned approaches. Cut padding and aspirational rows. Fix the log, not the story.
2. Get a cross-agent review, or the subagent fallback below. Re-reading your own log does not count.

## Cross-agent review

Pick the reviewer by host: if `$CLAUDECODE` is set, the reviewer is Codex; otherwise it is Claude.

When the host is Codex, first tell the user the review sends the log and the branch diff to Anthropic Claude and needs unsandboxed access to Claude's macOS Keychain credentials, and wait for approval. Run the command with the execution tool's escalated mode. If the user declines, use the subagent fallback.

Write the brief to a temp file: the task's goal, its finish condition, and the log path. Never include secrets or environment files. Then run one of:

```bash
codex exec --skip-git-repo-check -C "$REPO_ROOT" -s read-only -o "$ATTENTION_OUT" \
  "Read the brief at $BRIEF. Review the decision log and the branch diff it describes. Do not redo the work. Flag only what the user should check: decisions with weak or missing evidence, verification claimed without proof, risky choices (premature, scope creep, hiding a symptom), and gaps a casual skim would miss. Cite log rows or file:line. Reply 'No flags' if there are none."
```

```bash
claude -p "Read the brief at $BRIEF. Review the decision log and the branch diff it describes. Do not redo the work. Flag only what the user should check: decisions with weak or missing evidence, verification claimed without proof, risky choices (premature, scope creep, hiding a symptom), and gaps a casual skim would miss. Cite log rows or file:line. Reply 'No flags' if there are none." --permission-mode auto > "$ATTENTION_OUT"
```

If the reviewer binary is missing, the command fails, or the user declined, run the same review prompt in a fresh read-only subagent of the current agent, giving it only the brief path. It shares the host's model, so it is a weaker check than the other agent, but it has not seen this session's reasoning. If the host cannot start a subagent, say the review was not cross-checked.

Check each flag against the code before passing it on.

## Report

End the reply with an **Attention** section. First line: `reviewed by <Codex|Claude>`, `reviewed by subagent (fallback: <reason>)`, or `not cross-checked: <reason>`. Then each confirmed flag with its row or `file:line`. "No flags" is a valid result. Give the log path and `column -s$'\t' -t <logfile>` to view it.
