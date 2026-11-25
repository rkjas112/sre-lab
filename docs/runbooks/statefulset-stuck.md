# Runbook: StatefulSet not ready / rollout stuck

Alerts: `statefulset-not-ready` (ticket, 10 min), `statefulset-rollout-stuck` (ticket, 15 min).
Often arrives together with the page `service-no-endpoints` for the same app.

## 1. Why is the pod not running?
```
kubectl -n <ns> get pod <sts>-0 -o wide              # Pending? which node?
kubectl -n <ns> describe pod <sts>-0 | tail -20      # scheduler / Karpenter events
```
| Event says | Meaning |
|---|---|
| `volume node affinity conflict` / `didn't match PersistentVolume's node affinity` | The EBS disk lives in one AZ; the pod is forced (nodeSelector/affinity) or can only fit in another |
| `incompatible volume requirements` (Karpenter) | Same thing, from Karpenter: it will not launch a node in the wrong zone |
| `pod has unbound immediate PersistentVolumeClaims` | PVC not bound: check StorageClass / provisioner |
| `Multi-Attach error` | The disk is still attached to the old node |

```
kubectl get pv $(kubectl -n <ns> get pvc data-<sts>-0 -o jsonpath='{.spec.volumeName}') \
  -o jsonpath='{.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions}'   # the disk's zone
kubectl -n <ns> get sts <sts> -o jsonpath='{.spec.template.spec.nodeSelector}{.spec.template.spec.affinity}'
```

## 2. Fix in Git
Remove the zone pin (or point it at the disk's zone). Argo CD syncs it.

If Argo CD is stuck on `waiting for healthy state` (it waits for the old sync to go healthy before a PostSync hook):
```
argocd app terminate-op <app> --core      # needs kubeconfig namespace = argocd
```

## 3. Forced rollback (the part people miss)
After the template is fixed, a StatefulSet does **not** replace a pod that never became Ready on the bad revision.
The StatefulSet status looks healthy again (in drill S9 currentRevision and updateRevision were both the good
revision from 13:53), but the pod still carries the bad one and stays Pending. Compare the pod with the StatefulSet:
```
kubectl -n <ns> get sts <sts> -o jsonpath='{.status.updateRevision}'
kubectl -n <ns> get pod <sts>-0 -o jsonpath='{.metadata.labels.controller-revision-hash}'   # differs = stuck
kubectl -n <ns> delete pod <sts>-0        # with the owner's OK: recreated from the fixed template; PVC (data) kept
```
`statefulset-rollout-stuck` fires while the bad rollout is in progress; after the revert only
`statefulset-not-ready` keeps firing.

## 4. Moving data to another zone (if you really need it)
An EBS volume cannot move AZ. Snapshot → new volume in the target zone → new PV/PVC, or restore from backup.
Production: managed multi-AZ database (RDS Multi-AZ) instead of a single-AZ disk.
