# Error budget burning (6x)

**Severity:** page · **Alert uid:** `slo-slow-burn` · **Owner:** SRE

## What it means
A service fails more than 3% of requests over 6 hours and the last 30 minutes. Slower than a fast burn, but it eats 5% of the monthly budget every 6 hours.

## First checks
1. Same path as slo-fast-burn: metric > exemplar > trace > logs.
2. Look for a partial failure: one pod, one node, one AZ, one endpoint (group the query by pod or route).

## Mitigate
- Drain or restart the bad pod or node; roll back if it started with a deploy.

## Escalate / communicate
Same as slo-fast-burn; a slow burn may wait for business hours only if it is clearly shrinking.
