# Runbook: EKS minor-version upgrade (and the vCPU quota alert)

Alert: `ec2-vcpu-quota-high` (ticket, 15 min): On-Demand vCPUs above 80% of the account quota (16 in this lab).
Proven in drill S11 (1.35 -> 1.36, 2026-11-25).

## Before (a day ahead)
```
aws eks list-insights --cluster-name sre-lab            # deprecated APIs, add-on compatibility, kubelet skew: all PASSING
aws eks describe-cluster-versions                       # target in STANDARD support (extended costs 6x)
kubectl get pdb -A                                      # ALLOWED DISRUPTIONS 0 = a drain will hang (runbook pdb-blocks-drain)
kubectl get deploy -A | awk '$3 ~ /^1\//'               # single-replica deployments: they will blip on drain
aws service-quotas get-service-quota --service-code ec2 --quota-code L-1216C47A   # vCPU quota
kubectl get nodepool default -o jsonpath='{.status.resources.cpu} / {.spec.limits.cpu}'
```
Surge needed: managed node group DEFAULT strategy adds up to 2 x AZs nodes (here 3 x 2 vCPU) before draining;
Karpenter drift adds one replacement node at a time. Usage + surge must fit under BOTH the quota and the NodePool limit.
Controllers (Karpenter, LB Controller, Argo CD) must support the target version: check their compatibility matrix.

## Order
1. Control plane (`kubernetes_version` in Terraform). ~6 min, API stays up. One minor version at a time.
2. Nodes: managed node group (Terraform, same apply) and Karpenter (drift: the AMI alias resolves per cluster version,
   so nodes are replaced automatically, one at a time under the NodePool budget).
3. Add-ons (vpc-cni, kube-proxy, coredns, ebs-csi, pod identity, metrics-server) to the versions for the new release.
Kubelet may lag the control plane (supported skew); never the other way round.

## If the node group fails with NodeCreationFailure
```
aws eks describe-update --name sre-lab --nodegroup-name <ng> --update-id <id>       # errors[]
aws autoscaling describe-scaling-activities --auto-scaling-group-name <asg>          # VcpuLimitExceeded?
```
EKS rolls the node group back (new nodes deleted, version unchanged). Terraform times out after 1 h.
Fix: raise the quota, or set `update_config = { update_strategy = "MINIMAL", max_unavailable = 1 }` (drain first, then
launch: no surge, one node less capacity during the roll). Then re-plan and apply.

## After
```
kubectl version; kubectl get nodes          # all on the new version
kubectl -n argocd get app                   # all Synced/Healthy
aws eks list-insights --cluster-name sre-lab   # ready for the next version?
```
Check the edge (CloudFront 5xx) for the upgrade window: in S11 the only frontend pod was evicted by drift -> 2 x 503.
