---
name: simplify-pr
description: Simplify a PR or local diff against its intended behavior. Use for “simplify this PR”, reducing scope or test bloat, or diagnosing repeated review fixes. Does not launch a review panel or publish changes.
---

# Simplify a PR

1. State the required behavior in one example. Compare the full diff against the intended base, including the actual parent for a stack. Trace callers and distinguish the author's changes from unrelated work. If the base or contract is unclear, resolve it before editing.
2. Ask what could be removed without changing that example, other required behavior or safety. Look for unnecessary responsibilities, parallel implementations, speculative branches and helpers that only pass through. If reviews keep finding problems, group them by cause. Is the problem a wrong assumption, too much scope, an unclear contract, or just independent defects? Compare the current solution with the smallest viable alternative. Don't force a rewrite or split.
3. Use `test-audit` on changed tests and fixtures only. Keep each distinct real regression covered. If unavailable, identify which failure each test uniquely catches before removing duplicates, excessive mocks or unused setup. Protect concurrency, permissions, recovery and data integrity even when cases are rare.
4. For a request to assess, stop with evidence and recommendations. For authorized edits, simplify only in scope, rerun affected checks and verify the example against the changed artifact. Report what became simpler and what risk justified keeping the rest. Return to the caller; any changed diff needs fresh review. Do not start another review loop, commit, push or edit a hosted PR.
