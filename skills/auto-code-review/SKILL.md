---
name: auto-code-review
description: Use when the user invokes auto-code-review. Submit an evidence-backed approval or change request on another author’s ready GitHub PR; review your own PRs and local changes privately. Include weighted merge risk.
---

# Code review

Invoking this skill on a specific GitHub PR authorizes one formal review without further confirmation, unless the user requests a preview or chat-only review. Compare the PR author with the authenticated GitHub user who would submit the review. For the user's own PR, an uncertain identity, or a local branch or working tree, keep the review in chat. Never edit code or merge as part of a review.

For another author’s PR, check it is open and not a draft before reviewing and immediately before submitting. Defer drafts without consuming the request, even if the head stays unchanged. Recheck base and head; if either changed, update the assessment first. Submit the review body against the reviewed head commit using GitHub’s Approve event for Yes or Request changes event for No. Verify submission and return the review link; if blocked, give the recommendation in chat and state that nothing was submitted. If submission status is uncertain, check existing reviews before retrying.

1. Identify the intended behavior, base and head (or working tree, including untracked changes). Read the issue, trusted base review rules, existing feedback, and relevant checks. Use local Git when hosting tools are unavailable; disclose missing context rather than inventing it.
2. Start with the highest-consequence behavior. Trace callers and consumers for shared contracts, sensitive paths, and durable writes. Compare parity changes against actual previous behavior, including which inputs a permission policy governs. Keep small, reversible reviews short.
3. Inspect or run the smallest check that distinguishes correct behavior from regression on this revision. Look for weakened tests. Inspect screenshots or recordings of the actual interaction for UX changes and profiling for material performance claims. For persistent effects, check how to detect, stop, and recover from a bad rollout.
4. Try to disprove each finding using the actual caller, guards, and supported inputs. Cite file:line, reachable scenario, consequence, and fix. For test evidence, identify the revision, input, expected result and basis, observed result, and command or link. Distinguish synthetic checks from production observations. Group repeated defects; separate confirmed regressions from unknowns and give the smallest check that resolves each material unknown.
5. On follow-up, compare with the last reviewed base/head, verify previous blockers, and revisit conclusions affected by changed callers, tests, or stack dependencies. Ask for an owner decision if the same unresolved contract question recurs.

## Decision and score

Use this scorecard only in the private report (chat or an authorized Slack message). Fill in every row with its verdict, points, and one concrete reason. Never publish the scorecard on GitHub: omit its recommendation and reason headings, merge risk, reviewed revision, and rating table.

**Approval recommendation** · Yes or No  
**Reason** · Deciding evidence; for No, the fix or check that would change the call  
**Merge risk** · Low / Medium / High (score/3)  
**Reviewed** · Base and head, or working tree state

| Category | Rating (1 / 2 / 3) | Weight | Reason to assess |
| --- | --- | --- | --- |
| Alignment | Good / Decent / Poor | 1× | Does behavior match the intended scope? |
| Impact | Small / Medium / Large | 2× | Which users, shared callers, data, or permissions change? |
| Verification | Good / Decent / Poor | 2× | Which evidence demonstrates the behavior on this revision? |
| Rollback cost | Low / Medium / High | 1.5× | Does reverting code also undo data and external effects? |
| Error detection | Good or N/A / Decent / Poor | 1× | What signal detects failure before users report it? |

Divide the sum of points times weights by 7.5. Classify before rounding: Low below 1.5, Medium from 1.5 to below 2.25, High otherwise. Display two decimals. Use N/A only when detection is genuinely inapplicable.

List material blockers and evidence gaps below the table with links where available. The score communicates risk, not approval: recommend No for a material defect or a specific unknown that could change the decision. Routine CI status alone is not a reason for No. Merge conflicts are a mergeability issue for the PR author to resolve. Do not use conflict status alone to withhold approval, recommend No, or raise the risk score. Mention conflicts separately only if useful. If resolving a conflict changes the diff or its behavior, review the affected changes against the new base and head. A low-consequence edge case can earn Yes when evidence explains why few users are affected, how they can recover in production, and why a later fix needs no data repair. Name the follow-up trigger.

For an authorized GitHub review, submit one formal Approve or Request changes review with a short, natural summary and actionable findings on their relevant lines. Put a blocking point that has no useful line anchor in the summary, and link existing threads instead of repeating them. Do not add a separate PR comment. Write published review text and inline comments informally, directly, and in lowercase. Preserve exact case only where it matters for code, function and variable names, filenames, paths, commands, and link targets. For example: “could we return early here? `loadUser` retries after `saveUser` has already succeeded.” Describe what the code does and why it matters, not what the author should have known. If a requested change depends on context you couldn't verify, name the assumption and ask a genuine question instead of presenting it as a defect: “i could be missing something here. if the first write succeeds but the response times out, what prevents a retry from writing twice?” Ask before prescribing a fix. For a confirmed blocker, state the consequence plainly and suggest a concrete fix without blame. Don't add a disclaimer to every comment. End with the finding, question, or next step. Do not append a signature, agent name, attribution footer, or “generated by” line. Respect hosting requirements. When asked to improve review rules, describe the diff trigger, invariant, and example; check a violation, a safe counterexample, and an unrelated change. Prefer deterministic enforcement where practical.

Credit: [Matt Pocock’s PR skill](https://github.com/mattpocock/skills/blob/main/skills/engineering/pr/SKILL.md); five-category risk model credited to Warp.
