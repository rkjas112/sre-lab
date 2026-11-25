# Runbook: drain stuck / PDB allows no evictions

Alerts: `pdb-blocks-evictions` (ticket, 30 min), `node-cordoned-long` (ticket, 1 h).

## 1. Which PDB, and why 0?
```
kubectl get pdb -A                                  # ALLOWED DISRUPTIONS = 0 is the blocker
kubectl -n <ns> get pdb <name> -o yaml              # minAvailable / maxUnavailable vs. expected pods
kubectl -n <ns> get deploy -l <pdb selector>        # how many replicas really exist
```
| Pattern | Why 0 | Fix (in Git) |
|---|---|---|
| `minAvailable: 1` and 1 replica | Evicting the only pod would break the budget, always | 2+ replicas, or `maxUnavailable: 1` |
| `maxUnavailable: 0` | Nothing may ever be evicted | Use 1 (or a %) |
| A replica is already unhealthy | The budget is spent on the broken pod | Fix the broken pod first |

## 2. What is it holding up?
```
kubectl get nodes | grep SchedulingDisabled           # cordoned nodes
kubectl drain <node> --ignore-daemonsets --delete-emptydir-data --timeout=120s
#   "Cannot evict pod as it would violate the pod's disruption budget"  = this runbook
kubectl -n kube-system logs deploy/karpenter | grep -iE "pdb|exceed limits"
```
A cordoned node still counts toward the Karpenter NodePool limit. In drill S8 that left tempo-0 Pending for 10
minutes ("all available instance types exceed limits for nodepool").

## 3. Emergency only
Never delete the PDB by hand in a GitOps cluster (Argo CD puts it back, and the next drain hangs again). If a
drain must finish now: scale the workload up first (in Git), or `kubectl uncordon` the node and come back later.
`kubectl delete pod` bypasses the PDB and takes the pod down: only with the service owner's OK.
