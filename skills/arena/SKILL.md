---
name: arena
description: Compare independent solutions to one consequential technical decision. Use for “arena”, competing approaches, or when Aidan mode identifies a costly unresolved design choice. Not ordinary implementation or a code review panel.
---

# Arena

One comparison per disputed choice across planning, implementation, handoffs and review. Check the existing plan or handoff first; reuse the prior comparison instead of launching another. Record the choice and result there within existing permissions, otherwise in the conversation. Never split ownership of production code. Respect the current plan, review and execution permissions.

1. Name the disputed choice, constraints, current baseline and one discriminating example. Decide what wins before seeing answers: correctness first, then measurable cost or simplicity. If a cheap local check settles it, run that instead. A missing product decision belongs to the user.
2. Give **two** fresh agents the same short brief independently, without the other answer or the coordinator's favorite. Use different configured subscription models when available; never enable new providers or paid fallbacks. No recursion. If independent workers aren't available, label the comparison single-agent. Don't claim a second opinion.
3. Default to read-only designs. Ask each for the smallest viable solution, a concrete failure case and the check that could disprove it. Limit each return to 200 words plus evidence references. Only run competing prototypes if explicitly authorized, with separate disposable locations, no shared mutable services and the same inputs. No publishing or changes to the live working diff.
4. The coordinator checks the deciding claim against the real caller or identical benchmark. Distinguish observed results from predictions. Reject inadmissible options and prefer the smaller design on a tie. If evidence cannot distinguish them, say what remains unknown. Don't pick by vote or combine both designs by default.
5. Put the recommendation, decisive evidence and trade-off in the existing plan or handoff. Use Plannotator for plan review, not a second approval step. Return to the original owner; a comparison never authorizes implementation, new review rounds or an expanded scope.
