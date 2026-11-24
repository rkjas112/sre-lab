# No logs arriving from the shop

**Severity:** page · **Alert uid:** `telemetry-no-logs` · **Owner:** SRE

## What it means
No shop log lines reached Loki in 10 minutes: the log pipeline (Alloy DaemonSet / collector > Loki) is broken.

## First checks
1. Alloy pods in telemetry-agents: running on every node? Their logs (permission denied on /var/log/pods? 401 from Loki?).
2. Loki pod: ingestion errors, S3 errors, disk full.

## Mitigate
- Restart Alloy/Loki; fix the tenant or NetworkPolicy; Alloy resumes from its position file.

## Escalate / communicate
Logs lost while the pipeline was down are gone unless the agents kept their positions.
