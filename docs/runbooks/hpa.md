# Runbook: autoscaler not scaling / pinned at max

Alerts: `hpa-not-scaling` (ticket, ScalingActive=False for 5 min), `hpa-at-max` (ticket, at maxReplicas for 15 min).

## 1. What does the HPA say?
```
kubectl -n <ns> get hpa <name>                 # TARGETS "<unknown>" = it can't read its metric
kubectl -n <ns> describe hpa <name>            # Conditions + Events give the exact reason
```

| Message | Cause | Fix (in Git) |
|---|---|---|
| `missing request for cpu in container X` | Utilization = usage / request; no request, no number | Add `resources.requests.cpu` to the Deployment |
| `unable to get metrics ... metrics.k8s.io` | metrics-server down | `kubectl get apiservice v1beta1.metrics.k8s.io`, fix metrics-server |
| `ScalingLimited ... TooManyReplicas` | Already at maxReplicas | Check it is real demand (below), then raise max or make pods cheaper |

## 2. Is something scaling it back down?
```
kubectl -n <ns> get events --field-selector involvedObject.name=<deploy> --sort-by=.lastTimestamp
```
Up by the HPA, then straight back to the chart's number = **Argo CD self-heal owns `spec.replicas`**
(drill S6). Fix: `ignoreDifferences` on `/spec/replicas` for that Deployment plus the
`RespectIgnoreDifferences=true` sync option (see `gitops/apps/shop.yaml`). Do not set `replicas` in values for an
autoscaled Deployment.

## 3. Pods created but Pending?
```
kubectl -n <ns> get pods --field-selector status.phase=Pending
kubectl -n <ns> describe pod <pending-pod>       # "Insufficient memory/cpu" = needs a node
kubectl get nodeclaims; kubectl -n karpenter logs deploy/karpenter | grep -E "provisionable|launched|limit"
kubectl get nodepool default -o jsonpath='{.status.resources.cpu} / {.spec.limits.cpu}'
```
In the lab a new node takes ~30 s to accept pods, plus image pull (36 s for the 550 MB load-generator image).
If the NodePool is at its CPU limit, Karpenter launches nothing and the pods stay Pending (`pod-pending` alert).

## 4. At max for a long time
Real demand or a stuck metric? Compare request rate with CPU per pod. If pods are busy and latency is rising,
raise `maxReplicas` (check the NodePool limit and budget first). If CPU is high with flat traffic, look for a hot
loop / regression (Pyroscope) before adding pods.
