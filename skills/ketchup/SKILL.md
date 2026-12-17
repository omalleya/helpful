---
name: ketchup
description: Read-only catch-up. Use for “ketchup”, “where are we?”, “where were we?”, “catch me up”, “what changed?”, “what needs me?” or returning to a long task. Lead with decisions and report changes since the user last checked in.
---

# Ketchup

Make it possible to resume without rereading the thread. Stay read-only. Use the current task unless the user asks across sessions. For an already verified handoff, format the evidence in hand; don't rerun checks just to summarize.

1. Find the user's last substantive check-in before this request. Ignore automated notices, worker relays and pasted transcripts as check-ins. Collect meaningful changes since then, including worker results. Carry forward **all still-open user decisions**, even older ones. If history is incomplete, label the boundary rather than guessing.
2. Distinguish what was observed, what a worker reported and what's unknown. Recheck a changing status only when needed, using the narrowest read-only source. For an explicit cross-session request, use available session summaries, Rex or worker status and relevant PR state. Group by task, collapse relays and disclose missing coverage. Don't scan unrelated histories, start new work, fix, publish or stop anything.
3. Lead with **Needs you**: the actual question, recommended answer and consequence of the alternative. Put access and permission blockers here too. If nothing needs the user, say so and name the current state. Don't ask for routine choices the agent owns.
4. Follow with **Since you left**: brief outcome bullets, proof or links where useful, not tool narration. For a wait, name the event, who is actually watching and what happens automatically. If no watcher is active, say stopped. End with the single next action and its owner. Skip empty sections; group independent decisions without losing any.

A specific factual question such as “did it merge?” deserves a direct answer, not a full recap.
