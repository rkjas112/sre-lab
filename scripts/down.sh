#!/usr/bin/env bash
# Tear the cluster down without orphaning anything that bills.
# Order matters: things created by controllers (Karpenter nodes, EBS volumes from PVCs) are NOT in Terraform state,
# so they must be removed while their controllers are still running, before `terraform destroy`.
set -euo pipefail

CTX=sre-lab
k() { kubectl --context "$CTX" "$@"; }

if k get nodes >/dev/null 2>&1; then
  echo "1/5 Stop Argo CD so it doesn't recreate what we delete"
  k -n argocd scale statefulset argocd-application-controller --replicas=0 2>/dev/null || true

  echo "2/5 Delete app namespaces (pods, PVCs -> EBS volumes, TargetGroupBindings)"
  for ns in otel-demo observability telemetry-agents external-secrets; do
    k delete namespace "$ns" --ignore-not-found --wait=true --timeout=10m || true
  done

  echo "3/5 Delete Karpenter NodePools and wait for their EC2 instances to terminate"
  k delete nodepools --all --ignore-not-found --wait=true --timeout=10m || true
  for i in $(seq 1 60); do
    n=$(k get nodeclaims --no-headers 2>/dev/null | wc -l | tr -d ' ')
    [ "$n" = "0" ] && break
    echo "   waiting for $n nodeclaim(s)..."; sleep 10
  done
  k delete ec2nodeclasses --all --ignore-not-found --wait=true --timeout=5m || true
else
  echo "Cluster not reachable; skipping in-cluster cleanup"
fi

echo "4/5 Check for leftover Karpenter instances"
left=$(aws ec2 describe-instances --profile lab --region ap-southeast-2 \
  --filters "Name=tag:karpenter.sh/nodepool,Values=*" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].InstanceId' --output text)
if [ -n "$left" ]; then echo "   ERROR: Karpenter instances still exist: $left"; exit 1; fi

echo "5/5 terraform destroy"
if ! make -C "$(dirname "$0")/.." destroy-tf; then
  # CloudFront deletes its VPC-origin security group only some minutes after the VPC origin is gone; until then
  # it blocks the VPC delete. Wait for it (or remove it once nothing uses it) and destroy again.
  vpc=$(aws ec2 describe-vpcs --profile lab --region ap-southeast-2 --filters Name=tag:Name,Values=sre-lab \
    --query 'Vpcs[0].VpcId' --output text)
  sg=$(aws ec2 describe-security-groups --profile lab --region ap-southeast-2 \
    --filters Name=vpc-id,Values="$vpc" Name=group-name,Values=CloudFront-VPCOrigins-Service-SG \
    --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null || true)
  if [ -n "$sg" ] && [ "$sg" != "None" ]; then
    echo "   removing leftover CloudFront VPC-origin security group $sg"
    aws ec2 delete-security-group --profile lab --region ap-southeast-2 --group-id "$sg" || true
  fi
  make -C "$(dirname "$0")/.." destroy-tf
fi

echo "Leftover check: unattached EBS volumes tagged for this cluster"
aws ec2 describe-volumes --profile lab --region ap-southeast-2 \
  --filters Name=status,Values=available Name=tag:KubernetesCluster,Values=sre-lab \
  --query 'Volumes[].[VolumeId,Size]' --output text
