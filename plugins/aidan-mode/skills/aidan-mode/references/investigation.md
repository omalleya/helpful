# Investigation

Use for read-only questions. A request to investigate does not authorize code edits.

1. Restate the question as one answerable claim or decision. Identify the code and runtime path that can answer it.
2. Follow the path from entry point to result. Read callers, state changes, tests, and relevant history when they explain why the behavior exists. Use `how` for a broad subsystem and `blast-radius` for a change-safety question.
3. Verify claims with source locations or a safe, read-only command. Separate observed facts from inference. If evidence is missing, name the missing fact.
4. Answer the question directly, then give only the context needed to trust the answer.
