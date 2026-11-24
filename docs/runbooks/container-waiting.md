# Container stuck waiting

**Severity:** page · **Alert uid:** `container-waiting` · **Owner:** SRE

## What it means
A container has been unable to start for 3 minutes: CrashLoopBackOff, a missing Secret/ConfigMap (CreateContainerConfigError) or an image pull failure.

## First checks
1. `kubectl -n <ns> describe pod <pod>`: the Events and the waiting reason.
2. CrashLoopBackOff: `kubectl logs <pod> --previous`. Config error: does the referenced Secret exist (External Secrets synced?). ImagePull: tag/digest, ECR permissions, architecture.

## Mitigate
- Roll back the change that introduced it; fix the Secret/ExternalSecret; correct the image reference.

## Escalate / communicate
A known startup race (External Secrets syncing after the pod starts) resolves itself in under a minute; if it does not, escalate.
