# Pods stuck Pending

**Severity:** ticket · **Alert uid:** `pods-pending` · **Owner:** SRE

## What it means
Pods in the namespace have been Pending for 10 minutes: the scheduler found no node that fits, and no new node arrived.
Running pods keep serving, but a scale-up, a deploy or a replacement for a lost pod is blocked.

## First checks
1. **Why the scheduler refused:** `kubectl -n <ns> describe pod <pod>` → Events, e.g.
   `0/5 nodes are available: 3 Insufficient cpu, 2 node(s) had untolerated taint {CriticalAddonsOnly}`.
2. **Why Karpenter added no node** (Grafana → Explore → Loki):
   `{namespace="kube-system", app="karpenter"} |= "error" or "could not schedule"`.
   Common causes: NodePool CPU limit reached (`limits.cpu: 10` in the lab), no instance type fits the request,
   a missing subnet/security-group discovery tag, or the account's vCPU quota.
3. **Is it the pod's own constraints?** An unbound PVC (volume in another AZ), a nodeSelector/affinity nothing
   matches, or a request bigger than any allowed instance type.

## Mitigate
- Requests too big: lower them (check real use in Grafana: `container_memory_working_set_bytes`).
- NodePool limit: raise `limits` in Git (cost decision), or consolidate other workloads.
- PVC in the wrong AZ: the StorageClass must be `WaitForFirstConsumer` (gp3 here is).

## Escalate / communicate
If a production Deployment is short of replicas, the rollout-stuck or SLO alerts page as well; treat it as an incident then.
