# Bug fix

1. Reproduce the reported behavior using the closest practical path to the real user experience. Record the failing result before editing. If reproduction is unavailable, explain the limit and identify the strongest observable proxy.
2. Trace the failing path to a cause. Check competing explanations when more than one fits the evidence. Avoid a guard or retry that merely hides the symptom.
3. Add a focused regression check when there is a cheap, meaningful test path. Confirm it fails for the intended reason. Fix the cause with the smallest change that preserves nearby contracts.
4. Run the original reproduction again, followed by relevant tests or checks. If the change reaches beyond the edited code, inspect its callers and use `blast-radius` for the remaining risk.
5. Deliver the endpoint the user requested. Report the failing-before and passing-after evidence. Do not claim the defect is fixed if the original path was never checked.
