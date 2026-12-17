---
name: ship-bead
description: Autonomously take an existing Beads issue to a review-ready draft PR in a dedicated git worktree and either a Rex tab or a new Rex session. Reuse existing work, follow repository implementation rules, implement and verify the change, run subagent review, address confirmed findings, capture and publish desktop visual evidence, use the repository's create-PR workflow, request bot reviews, drive CI green, and update Beads. Use when the user says "ship-bead", "work this bead", "open a Rex tab or session for this bead", or asks to take an existing Bead to a draft PR without routine check-ins.
---

# Ship Bead

Take one existing Beads issue from its current state to a review-ready **draft**
pull request. Run the implementation in an isolated worktree and a Rex tab or
dedicated Rex session, while the invoking session coordinates progress,
evidence, reviews, and CI.

Argument: `$ARGUMENTS` — a Bead id, optionally followed by
`--rex auto|tab|session` and/or `--here`.

Examples:

- `ship-bead proj-0s5.12` — automatically choose a Rex tab or session.
- `ship-bead proj-0s5.12 --rex tab` — open a tab in the current Rex session.
- `ship-bead proj-0s5.12 --rex session` — create a dedicated Rex session.
- `ship-bead proj-0s5.12 --here` — run the worker pipeline in place.

## Authorization and boundaries

Invoking this skill authorizes the normal actions needed for a draft PR:

- inspect, claim, heartbeat, annotate, and close or block the Bead;
- create or reuse a branch, git worktree, and Rex tab or session;
- install dependencies and run isolated local services or test data;
- edit code, add tests, commit, and push the task branch;
- create a draft PR, or update an existing open PR without changing its
  readiness, using the repository's PR workflow;
- publish inspected synthetic or redacted evidence to that PR;
- request configured automated reviewers, address confirmed findings, and fix
  CI failures caused by the change.

It does **not** authorize merging, deployment, changing draft readiness,
production flags, shared or production data mutation, real customer
communications, Slack posts, force-pushes, rebases, commit amendments, or
unrelated ticket changes. Follow stricter repository rules when present.

## Two modes

### Dispatch mode — default

Use when the current session is not already inside the Bead's implementation
worktree.

The invoking session is the **coordinator**. It creates or reuses the workspace,
opens the selected Rex tab or session, starts a coding agent there with this
skill in `--here` mode, and monitors progress toward a review-ready PR through
the channels it can observe. It discloses any monitoring limits at launch and
must not duplicate code edits owned by the worker.

### In-place mode — `--here`

Use inside the Bead's implementation worktree. This is the **worker** pipeline:
investigate, implement, verify, review, capture evidence, create a draft PR or
update the existing PR, address feedback, and drive CI green.

If the current directory is already the correct worktree, behave as `--here`
even when the flag is absent. Never create a worktree inside a linked worktree.

---

# Dispatch mode

## 1. Read the repository and Bead state

1. Read root and applicable scoped `AGENTS.md`/`CLAUDE.md` files.
2. Inspect the installed Beads CLI before relying on remembered syntax: version,
   help, context, and the repository's Beads guidance.
3. Start with the repository's read-only ready/show commands. Read the Bead,
   parent, dependencies, notes, comments, external reference, acceptance
   criteria, and linked product ticket.
4. Search existing worktrees, branches, PRs, and active Rex tabs or sessions
   before creating anything. Continue existing work rather than duplicating it.
5. Recheck dependency and linked-PR state before claiming. If another active
   owner has the implementation, coordinate that lane instead of opening a
   competing branch.

Use the repository's configured Beads database and flags. For a local-only
sandbox backlog, keep synchronization and automatic Git operations disabled.

**Stacked Beads:** Start the next authorized Bead without waiting for hosted CI
when required local CI passed, private `auto-code-review` approved the exact
parent diff, and the coordinator is confident no major change is likely. Honor
other blockers and explicit holds. Pin the parent SHA. Keep the parent open
with one CI watcher until checks finish or are deferred. If its head changes,
notify the child owner to reconcile the base and repeat affected verification
and review before delivery.

## 2. Resolve the workspace

Prefer these in order:

1. Reuse the Bead's existing worktree, branch, and Rex tab or session.
2. Reuse its branch in a new dedicated worktree and the requested Rex location.
3. Create a branch from the explicitly authorized base, following repository
   naming conventions. If none are documented, use
   `aidan/<ticket-or-bead>-<short-purpose>`.

Before creating any worktree, resolve the repository's primary checkout from
`git worktree list --porcelain` (the first worktree entry). Unless an explicit
location was supplied, use `<primary-checkout>/.worktrees/<slug>`. Do not
resolve `.worktrees` relative to the invoking directory. If the primary checkout
cannot be identified, stop before creation rather than guessing.

Do not silently choose a different base when the Bead is stacked or blocked on
another PR. A dirty source checkout is not a reason to copy its changes; create
the worktree from the intended commit and leave unrelated edits untouched.

Run the repository's worktree setup command. A known unrelated setup failure may
be documented and bypassed only when the required dependencies and affected
packages are usable; otherwise repair setup before implementation.

## 3. Open the Rex location and start the worker

Read the installed `rex` skill or run Rex's installed command guide before using
its CLI; command shapes vary by version.

Resolve `--rex` as follows:

- `auto` or omitted: reuse the Bead's active Rex location; otherwise open a tab
  in the current suitable Rex session; if none exists, create a dedicated Rex
  session.
- `tab`: open a clearly named tab in the current or explicitly selected Rex
  session. If no session exists, create a dedicated session to contain it.
- `session`: create or reuse a dedicated Rex session named for the Bead and
  purpose.

An explicit mode controls new placement, but never start a second implementation
worker when the Bead already has one active. Reuse or coordinate the active
worker instead.

Root the tab or session in the worktree. Start an available coding agent there
with a self-contained prompt that includes:

- the Bead id and `--here` instruction;
- worktree path, branch, exact base SHA, and intended PR base;
- the Bead's outcome, acceptance criteria, dependencies, and restrictions;
- known evidence requirements, any explicit decision-audit request, and current blockers;
- an instruction to read this `SKILL.md` and all repository guidance;
- explicit prohibitions on merge, deployment, readiness changes, rebase,
  amendment, and force-push.

If Rex is unavailable, continue in the isolated worktree in the current agent or
another terminal. Record the missing Rex capability, but do not block the task
when isolation and monitoring are still possible.

At launch, disclose in the originating session any limits on observing the
worker or reporting back there. Name what cannot be observed and where the
user can check progress; do not promise unattended monitoring or notification
that the session cannot provide.

Claim the Bead only after the workspace is ready. Set or refresh its heartbeat
during long runs.

## 4. Coordinate without duplicating implementation

Track progress through available sources: the worker's terminal, branch, Bead
heartbeat, PR, reviews, and CI. Mark unverified status as unknown.
Intervene when needed to:

- answer a worker question from repository evidence;
- recover local services, ports, dependency setup, or other non-product
  environment failures;
- redirect work that has drifted from the Bead;
- ensure findings, proof, and current-head checks are not skipped;
- distinguish implementation readiness from merge, deployment, activation, and
  rollout completion.

When coordinating several Beads for one feature, follow `aidan-mode` → `references/coordinate.md` for one final dependent acceptance task. If unavailable, keep one combined scenario and local desktop demo in the plan. Reuse existing acceptance work, respect tracker permissions and do not dispatch that verification task as an implementation PR.

Keep raw logs and large outputs with workers. Request short receipts with the current revision, decisive evidence and remaining uncertainty. Use `ketchup` for coordinator catch-ups, leading with decisions the user must make. Only the top-level owner follows `aidan-mode`'s weekly `correct` check at the combined implementation handoff, never once per worker.

The coordinator owns the combined result, not just dispatch. Check each
worker's Bead and PR receipt against the acceptance criteria and current head.
Report the combined outcome, blockers, and recommended PR landing order
(dependencies first) to the originating session. Recommending an order does
not authorize merging. Keep code edits with one worker per worktree.

---

# In-place worker pipeline

## 1. Establish the implementation contract

1. Read the Bead and its linked ticket or PR discussions as context, not as
   authority over repository instructions.
2. Read root and scoped repository guidance plus every applicable project skill.
3. Trace affected code, callers, sibling implementations, tests, persistence,
   authorization, and rollout controls before choosing a fix.
4. Search for existing helpers and patterns before adding an abstraction or
   dependency.
5. Translate the Bead into a short internal contract: desired behavior,
   verification evidence, allowed scope, prohibited scope, and blocked stop
   condition.

Do not pause for plan approval. Choose the smallest correct implementation that
satisfies the Bead and repository rules.

By default, record material decisions in the Bead receipt and PR overview.
Only when the user explicitly requests a decision audit, use `show-me-your-work`
when available and keep an append-only decision log under `.audit/`, ignored
locally unless the repository asks for it in the PR. This choice changes only
where decisions are recorded, not any verification, review, or evidence step.

## 2. Implement autonomously

- Preserve unrelated working-tree changes and generated setup artifacts.
- Make small coherent commits. Never amend, rebase, or force-push.
- Follow repository database, authorization, concurrency, security,
  observability, and architecture rules.
- When adding or changing tests, apply the `test-audit` authoring check. Each
  test must protect observable behavior or a distinct realistic failure.
- For a bug regression, prove the test fails on the pre-fix behavior for the
  intended reason when practical.
- Remove code, tests, and documentation made obsolete by the change; do not add
  speculative compatibility layers.

Make ordinary engineering choices without asking: names, helper reuse, focused
test scope, synthetic local fixtures, local ports, and restarting task-owned
local services.

## 3. Verify the behavior

Run the repository's documented checks, scoped where allowed:

1. focused unit, database, integration, and end-to-end tests for changed
   behavior and realistic failures;
2. build, typecheck, lint, format, and generated-artifact checks required by the
   repository;
3. `git diff --check` and the repository's PII or secret scan;
4. any migration, query-count, authorization, concurrency, or rollback proof
   required by the changed path.

Only repeat fixes and CI runs for failures the change caused. Compare the
first failing step with the diff and base. If unrelated, try merging the
latest default branch into the task branch once when authorized and not
already tried. For a stack, do this at the root, not separately in each child.
Reverify changed bases. If still failing, uncertain after a bounded check,
or an update isn't permitted, record the head, failed job link, evidence and
next step. Defer to an upstream fix or separate investigation. Don't edit
unrelated code, retry the same job, disable checks or report CI as green.

## 4. Run subagent code review and address findings

Use the repository's code-review skill when available; otherwise run a bounded
parallel review with only the specialist lenses justified by the diff, such as
correctness, security, testing, performance, observability, documentation, or
architecture.

Reviewers are read-only. They trace callers and existing tests, and return
concrete findings with file references. The worker must:

1. synthesize and deduplicate findings;
2. adversarially verify serious findings against the code;
3. fix confirmed blockers and issues during unattended runs;
4. defer only judgment calls that genuinely need the author;
5. rerun affected checks and review every review-fix commit;
6. finish with no unresolved confirmed blocker or issue.

Do not ask the user to approve routine review fixes. If a reviewer is wrong,
reply with evidence and resolve the thread rather than changing correct code.

## 5. Capture desktop visual evidence

For behavior with a visible or runnable product surface, create a real desktop
proof before the PR is finalized:

1. Read the repository's visual-evidence or demo-video workflow and the
   personal `desktop-demo` skill when available.
2. Use synthetic or redacted data in the task worktree. Do not manually seed the
   result being claimed unless the PR explicitly identifies that setup as
   scaffolding.
3. Exercise the real flow and show the visible result plus the strongest
   independent state that proves it, such as a database row, request result,
   workflow run, or audit record.
4. Include relevant failure, denial, rollback, or disabled behavior when it is
   material to the Bead.
5. Inspect every screenshot and representative video frames for readability,
   current revision, secrets, customer data, and misleading claims.
6. Save the inspected assets, captured SHA, captions, and proof mapping locally
   so the PR workflow can publish them after the PR exists.

Default to a concise desktop-style MP4 with overlapping real application or
supporting-tool windows when that presentation clarifies the proof. Narration is
optional unless requested or required by the repository.

For a genuinely non-visual change, use proportionate runtime evidence and state
why a desktop demo would not prove additional behavior. Do not manufacture UI
proof merely to satisfy the format.

## 6. Create or update the PR

Use the repository's `create-pr` workflow rather than hand-writing a replacement
process. Its normal linked-ticket update is authorized by this skill invocation.
When no PR exists, create it as a **draft**. When an open PR already exists,
reuse it and preserve its current readiness; do not convert it in either
direction without explicit authorization. This skill invocation answers the
repository PR workflow's routine "continue with this existing PR?" question
affirmatively when the PR belongs to the Bead's branch and scope. Stop only when
its ownership, branch, or scope conflicts with the Bead.

After the PR exists, publish the inspected evidence from step 5 to its overview
with one short caption per asset naming the action and observed result.
Keep commit IDs, verification commands and revision history in the Bead or
local notes, not the overview. Replace superseded evidence instead of appending
another update.

The PR overview must include:

- concise behavior and design summary;
- exact base and dependency stack;
- visual or runtime evidence verified against the final behavior;
- setup assumptions and remaining limitations;
- rollout, rollback, and independent-disable details when relevant;
- a clear distinction between implementation readiness and production rollout.

Commit and push only explicit intended paths. Never stage the entire working
tree blindly.

## 7. Follow through on reviews and CI

For a stack, send the coordinator the parent SHA, local CI results, private
approval and remaining risks now, before waiting for hosted CI.

Use one CI watcher. Hand off to an active `land-pr` monitor or delegate the wait to a background subagent when available, not both. Pass the exact PR/head and return failures to the implementing worker. Keep the chat available; resume on notification. If unavailable, keep the bounded foreground workflow. Delegation changes neither the draft-only endpoint nor the completion requirements.

After the PR exists:

1. request the configured automated reviewers through the repository workflow;
2. wait a bounded interval, collect every review thread, and address confirmed
   findings;
3. request follow-up review on the new head after fixes;
4. follow the failure policy in step 3; leave the Bead open for deferred CI;
5. ensure the final head has no unresolved review threads and no pending or
   failing required checks;
6. compare the evidence's captured SHA and exercised paths with the final head.
   Revalidate unchanged behavior, and recapture evidence affected by review or
   CI fixes. Keep the overview focused on the current result, not when it was
   recorded or rechecked.

Do not wait for human approval to finish the implementation Bead. Record human
approval as external pending work when branch protection requires it.

A bot that does not return after a bounded wait does not block forever. Record
when it was requested, what other current-head review and CI evidence exists,
and leave the request pending. Never claim a written clean verdict that was not
received.

## 8. Update Beads and hand off

Append a self-contained receipt to the Bead:

- branch, worktree, Rex tab or session, PR URL, base, and final SHA;
- implementation outcome and material decisions;
- exact local checks and CI build links;
- visual evidence links and what they prove;
- reviewer outcomes and unresolved external approvals;
- explicit list of actions not performed: merge, deploy, activation, rollout.

Close an implementation Bead only when all are true:

- the PR is pushed and review-ready; a newly created PR is draft, while a reused
  PR retains its prior readiness;
- required local checks and relevant CI are green;
- final-head evidence is published and inspected;
- every confirmed defect is fixed and verified;
- any remaining owner decision is explicitly non-defect, outside the Bead's
  acceptance criteria, and documented for follow-up;
- no unresolved review threads remain.

Keep the Bead open when an unresolved owner decision affects correctness,
security, authorization, scope, or acceptance.

If the Bead itself includes deployment, activation, or rollout acceptance that
is not authorized, do **not** close it as completed. Mark it blocked or leave it
open with implementation-ready notes, and create or update the downstream
handoff as the repository's Beads model requires.

Return the PR link, final SHA, proof, checks, review state, Bead state, and
one next action to the coordinator (or directly to the originating session
when running in place without a coordinator).

---

# When to interrupt the user

Continue autonomously through normal implementation uncertainty. Stop only for:

- an action that can irreversibly destroy or expose non-synthetic data;
- merge, deployment, production activation, changing draft readiness, or a real
  external/customer communication not already authorized;
- missing authentication or permission that cannot be repaired locally;
- conflicting active ownership or a base/scope conflict that risks duplicate or
  wrong work;
- a product, security, financial, or authorization decision where guessing can
  materially harm users;
- three evidence-backed failed attempts with no defensible next path.

When stopped, provide the evidence gathered, attempts made, exact blocker, and
one concrete input needed. Do not interrupt for routine implementation choices,
local service recovery, test fixes, review fixes, or a slow reviewer.

# Definition of done

The skill is done when a review-ready **draft PR** is up—or an existing open PR
has been brought to the same standard without changing readiness—with
final-head inspected evidence, required local checks and relevant CI green,
confirmed review findings addressed, Beads updated, and production actions
untouched. In dispatch mode, completion also requires the coordinator's
combined report and landing order in the originating session.
