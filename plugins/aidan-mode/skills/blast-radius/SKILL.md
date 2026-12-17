---
name: blast-radius
description: Investigate what a proposed or actual code change could break outside its diff. Use when a change looks small but touches shared behavior, contracts, timing, or downstream consumers.
---

# Blast radius

Find the important behavior beyond the changed lines, then test the fact on which the change's safety depends.

1. Read the diff or proposed edit and state the behavior that changes. If no change is specified, ask for the target only after checking the current branch and conversation context.
2. Follow direct callers and less visible consumers: serialized data, APIs, database state, configuration, background work, and other languages or packages that read the result. Check only paths plausibly affected by this change.
3. Identify the one or two assumptions that make the change safe. Verify them with the strongest cheap evidence available: a real test, a small script that calls production code, or a runtime check. Source inspection alone is weaker evidence; label it as such.
4. Report confirmed risks, assumptions you verified, and any assumption that remains unproven. Give the cheapest check that would settle a material open risk.

Do not manufacture a long list of speculative risks. If the investigation is read-only, leave production files unchanged.
