# aidan-mode

A small Claude Code and Codex plugin inspired by [pstack](https://github.com/cursor/plugins/tree/main/pstack). This first port includes a task router, a codebase walkthrough, a change-risk investigation, and a decision trail with cross-agent review.

| Skill | Use |
| --- | --- |
| `aidan-mode` | Give one engineering task to the agent to route, complete, and verify. |
| `how` | Explain how a subsystem works from the source. |
| `blast-radius` | Check what a proposed or actual change could affect. |
| `show-me-your-work` | On explicit request, keep a decision log and get the other agent to flag what to check. |

The router has playbooks for investigation, bug fixes, features, and long runs. It uses the tools available in the current host. It does not assume Cursor's `Task` schema, model names, or `/loop` command.

## Install

From the `helpful` repo, run `./scripts/install-skills.sh`. It links this plugin into Claude Code's personal skills directory and its individual skills into Codex's personal skills directory. Restart either client if the new skills do not appear.

In Claude Code, use `/aidan-mode:aidan-mode <task>`, `/aidan-mode:how <question>`, `/aidan-mode:blast-radius <change>`, or `/aidan-mode:show-me-your-work`. In Codex, use `$aidan-mode`, `$how`, `$blast-radius`, or `$show-me-your-work` with the task in the same prompt.

Nontrivial engineering tasks can run autonomously without a skill invocation. The router follows the user's endpoint and repository rules without replacing a workflow that already owns the task. Bare branch names and issue keys identify work. With standing authorization, a working implementation with passing checks, code review and inspected visual evidence goes through `create-pr` to a draft without a routine prompt. Explicit `Aidan mode PROJ-1234` classifies the ticket, recommends planning or one-shot delivery, and lets you choose either. Add `plan` or `one-shot` to skip the question. Only simple tickets above 500 changed lines automatically get a simplification pass. Discuss Linear structure by product outcome, not Bead count. Decision logging and its cross-agent review run only on request, even for long runs.

## Source and license

The workflow design is adapted from pstack by Lauren Tan, licensed under MIT. See [LICENSE](LICENSE) for the upstream license text. The skill text here is rewritten for Claude Code and Codex and intentionally covers a smaller set of workflows.
