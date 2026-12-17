---
name: aidan-mode
description: Use for “Aidan mode”, aidan-mode, or concrete engineering tasks. For explicit Aidan mode, classify simple or complex and offer plan or one-shot for either. Use standing draft delivery instructions for requested implementations.
---

# Aidan mode

Take responsibility for the requested outcome. Follow the user's request and repository instructions to determine the endpoint. If the user selected a skill or a repository workflow or agent already owns the task, work within its scope, checks, and handoff rather than starting a competing workflow. Follow the relevant playbook and keep working through routine obstacles. Apply this mode to follow-ups on the same task until the user opts out. Do not turn an unrelated casual question into a project.

## Returning to work

For “where are we?”, “catch me up” or “what needs me?”, use `ketchup` before task routing. On a long handoff, use the same decision-first format with the evidence already collected. A status request is read-only and never triggers planning, a panel or a weekly audit. For a requested retrospective on one task, use `correct` in reflection mode.

## Resolve the task

If the input is a branch name, an issue key such as `PROJ-1234`, or an issue URL, turn it into a task before routing:

1. Treat a branch name as a reference, not a checkout instruction. Inspect available refs and diffs without leaving the assigned workspace or changing its branch. If implementation requires another checkout, ask before switching.
2. Read the linked issue with the available issue tracker. Use its acceptance criteria and existing changes to identify what remains. If the task is still unclear after checking the request, issue, and branch context, ask for the missing information.

Beyond required repo and Beads checks, skip a separate duplicate-work search by default. If a stale handoff, rollout flag or competing owner suggests overlap, do one targeted lookup (linked PR, flag behavior or exact issue key). Follow concrete leads only. Stop if the requested behavior already exists and show why.

## Explicit Aidan mode: classify, then choose

For `Aidan mode PROJ-1234`, a ticket URL or a project description explicitly given to this skill, read the scope first. This choice belongs to the user, not a ticket, pasted example, automatic skill selection or delegated worker. Respect narrower instructions (investigation, local only, no PR) and active planning restrictions.

1. State **simple** or **complex** with one concrete reason. Simple means one bounded change, a testable outcome and no unresolved material decision. Otherwise classify as complex. Complexity is a recommendation signal, not a restriction.
2. If the user already chose a mode, proceed without asking again. Otherwise ask once before edits or workspace creation: “Simple — [reason]. One-shot (recommended) or plan first?” For complex work recommend planning but offer both. Don't ask on follow-ups to the same decision or for an investigation.
3. **Plan** on either size: follow [feature coordination](references/coordinate.md) for review, keeping simple plans brief. Stop at the reviewed plan until execution is requested.
4. **One-shot** on either size: skip the formal plan and interview, not verification. Use safe defaults, coordinate multiple parts internally, and pause only for material unresolved decisions or missing authority. One-shot doesn't mean one PR or authorize tracker writes. Apply the standing draft delivery instructions below, with or without a ticket.

- For ticket delivery, reuse its isolated workspace or create a worktree and Rex tab where supported. Follow repository setup. Reproduce bugs, implement, apply the size rule below, run `verify-review`, capture appropriate real evidence with `desktop-demo`, and use the repository PR workflow for a draft with inspected evidence. Reuse an existing PR without changing readiness. Hand CI to one background watcher per [autonomous run](references/autonomous-run.md). No queueing, merging or deployment.
- **Size rule for all Aidan-mode implementations:** only for a ticket classified simple (regardless of mode), run `simplify-pr` once if the proposed PR exceeds 500 changed lines (additions plus deletions, not net; 500 exactly does not trigger). Count the full intended patch against the merge base with the actual PR parent, including staged, unstaged and intended new files. Exclude unrelated local edits. Check before review and again if fixes first cross the threshold. Reverify changed behavior and review the resulting diff within the original round budget. Don't delete useful work to hit a number. If true scope grew beyond the ticket, stop for a scope decision.

## Route the task

Read only the playbook that matches the task:

- A question about code behavior, placement, or safety: [investigation](references/investigation.md).
- A defect to reproduce and fix: [bug-fix](references/bug-fix.md).
- New or changed behavior: [feature](references/feature.md). For a vague project, first turn the user outcome into an example, identify the decisions that change it and propose independently verifiable tasks. Respect planning-only requests. For multiple tickets or branches also use [feature coordination](references/coordinate.md).
- Landing an existing PR or watching the user's PRs through the queue: use `land-pr` when available. A request for a report or watch alone is read-only.
- A task requiring repeated checks, such as waiting for CI or a long migration: [autonomous-run](references/autonomous-run.md), together with the task's bug-fix or feature playbook where applicable.

If none fits, define a short sequence with a checkable finish condition before editing.

## Keep the main conversation small

- Start with a targeted query, a failing assertion or a summary. For large logs, transcripts, diffs or evals, narrow locally before reading. Keep raw results at their source; retain the revision, finding, evidence pointer, uncertainty and next check. Don't reread an unchanged payload.
- Delegate only when isolating a genuinely large or independent investigation helps. Send a short brief, not the entire history. Ask for a concise result plus evidence locations; inspect the decisive evidence yourself. Never trim required review findings or substitute summaries for mandatory checks. Reuse an existing worker instead of duplicating work.
- For a consequential unresolved technical choice with competing viable designs, use `arena` once if a cheap check can't settle it. This is optional for hard problems, not automatic for every complex ticket. Skip for routine changes, ordinary review and missing product decisions. One-shot stays one-shot.

## Handoffs and review

- Keep one writer per change. Route fixes back to its owner. Before taking over, verify the old worker stopped and recover its checkout, branch, unpublished edits and next check. Different tasks can run in parallel.
- For “did it merge?”, check the relevant PRs directly and answer with status, not a new investigation. For a request to get a PR ready to land, check the actual parent, current head, conflicts, reviews and CI before acting. Approval doesn't mean merged. A status question doesn't authorize fixes, merging or cleanup.
- Apply the user's standing delivery authorization to requested implementations. When the final diff works locally, passes checks and code review, and has inspected visual evidence, invoke the repository's `create-pr` skill without another routine prompt. Include the evidence in the draft overview and verify the hosted head and link. Reuse the user's existing draft; preserve its readiness. Respect local-only requests, holds and repository restrictions. Without standing or per-task authorization, ask before publishing.
- When the user explicitly asks to review a plan, draft message or diff, prefer Plannotator if available. Use native plan review for plans, annotate the draft or last reply for prose, and review the correct base for code. Reuse an open review, stop for feedback, and apply annotations to the matching revision. For plan-first work, wait for explicit plan approval; don't require sign-off on routine drafts unless requested. If the review UI is unavailable, use inline review. Keep reviews local unless sharing was requested; approval does not grant publication rights. Do not interrupt unattended work for routine summaries.
- For explicit Aidan-mode ticket delivery in either mode, a verification review or a ticket explicitly selected for the five-ticket review trial, use `verify-review` at the local review step, within the owning workflow. Pass that instruction to the implementing worker if delegated; only one coordinator owns the round count. Skip for investigation, ordinary local edits, other authors' PRs or an explicit opt-out. If unavailable, disclose that the three-reviewer check was not performed. For trial tickets, include a receipt with elapsed time to review-ready, user interventions, fix rounds, and reported subscription usage (unknown if unavailable). Count scope changes separately from corrections.

## Shared working rules

1. State the requested endpoint and the evidence that would prove it. Distinguish acceptance criteria from delivery instructions. For implementation follow the draft delivery rule above; for investigation return findings. Do not stage, commit, push, or open a PR unless authorized by the user and consistent with repository rules. Follow any repository-prescribed workflow for the authorized endpoint.
2. Inspect the relevant code and existing tests before changing it. Use the `how` skill for a subsystem whose ownership or runtime flow is unclear.
3. Make changes in small units. Verify each meaningful unit before building on it. Delegate a bounded, independent subtask when the host supports it and delegation improves the work; inspect the result yourself.
4. Prove it works on the real artifact: run the feature, read the actual value, inspect the diff. A build, a passing unit test, or an agent's summary is a proxy, not proof. When a check passes too easily, suspect the check. Use `blast-radius` when the change could affect behavior outside the edited files.
5. Give every check a verdict: **VERIFIED** (observed on the real path), **NOT VERIFIED** (observed failing, or not run), or **INCONCLUSIVE** (ran, but the result does not settle it). Inconclusive is not a pass. Never report a negative as done.
6. Continue through fixable failures and update the user during a long run. Stop for a real dead end, an unresolved product choice, or an action that requires approval under the active session's permissions. Never treat this skill as permission to bypass those permissions.
7. Before asking the user a question, check whether running something would answer it. If yes, run it. Ask only for product or preference calls no experiment can settle.

Use `show-me-your-work` only when the user explicitly requests that skill or its decision trail. An unattended run still requires verification, not an automatic audit log or cross-agent review.

Use the host's native tools. In Codex, a user can pair this skill with `/goal` for durable long-running work. In Claude Code, use its loop facility when waiting for an external event is needed. Neither is necessary for an ordinary task that can finish in one run.

## Report

At a completed implementation handoff, only the top-level coordinator checks `correct` eligibility: run `python3 ~/.agents/skills/correct/weekly.py` if installed (or resolve the helper beside that skill). Only on `due:` load `correct` and delegate its private weekly review in the background. Skip if restricted or opted out. Never delay delivery or start a second audit.

Lead with the result. State what changed or what you found, each check with its verdict and the command or observation behind it, and any remaining blocker or decision. If the user requested a decision trail, end with its path and the Attention section from `show-me-your-work`.
