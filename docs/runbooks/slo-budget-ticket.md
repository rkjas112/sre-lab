# Error budget on track to run out

**Severity:** ticket · **Alert uid:** `slo-budget-ticket` · **Owner:** SRE

## What it means
Errors have been above the SLO rate for 3 days. Nobody is woken up; the team plans reliability work.

## First checks
1. Which service, which error types (group by status message in Tempo)?
2. Is it a steady background error that should be fixed or a broken SLI?

## Mitigate
- Prioritise the fix in the next sprint; if the budget is exhausted, freeze risky releases (error budget policy).

## Escalate / communicate
Review in the weekly reliability meeting.
