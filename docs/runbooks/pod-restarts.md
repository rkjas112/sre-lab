# Container restarting repeatedly

**Severity:** ticket · **Alert uid:** `pod-restarts` · **Owner:** SRE

## What it means
More than 3 restarts in 10 minutes without (yet) being stuck. Often OOMKilled or a failing liveness probe.

## First checks
1. `kubectl describe pod`: Last State reason (OOMKilled? Error?), exit code.
2. Mimir: memory working set vs limit for the container.

## Mitigate
- Right-size the memory limit, fix the leak, or relax a too-aggressive liveness probe.

## Escalate / communicate
If users are affected, the SLO alerts page.
