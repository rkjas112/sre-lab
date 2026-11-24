# Node not Ready

**Severity:** page · **Alert uid:** `node-not-ready` · **Owner:** SRE

## What it means
A node has been NotReady for 5 minutes. Its pods will be evicted after the toleration timeout; StatefulSet pods with EBS volumes may be stuck.

## First checks
1. `kubectl describe node`: conditions (memory/disk pressure, kubelet stopped).
2. EC2 console / Karpenter logs: was the instance terminated or interrupted?

## Mitigate
- Cordon and drain; let Karpenter replace it. For a managed node group node, terminate it so the ASG replaces it.

## Escalate / communicate
Check that PodDisruptionBudgets kept the shop serving.
