# Feature

1. Identify the user-visible result and its acceptance checks. Read the current path, nearby conventions, and any explicit requirements.
2. Choose the smallest design that satisfies the result. Settle ownership, data shape, and interfaces before edits that cross module boundaries. Explore alternatives only when the choice is consequential or contested.
3. Implement in verifiable units. Use bounded delegation for independent work when the host supports it, with a clear file scope and success check. Review delegated changes directly.
4. Exercise the feature through the same surface its users will use when practical. Run targeted tests, type checks, and lint as relevant. Check downstream effects with `blast-radius` when the change alters a shared contract.
5. Inspect the final diff for unrelated changes. Deliver only what the user requested, such as code, a draft PR, or a ready PR. Report what works and how it was checked.
