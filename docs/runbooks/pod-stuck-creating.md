# Runbook: pods scheduled but never start (ContainerCreating)

Alert: `pod-stuck-creating` (ticket, 5 min). The pod has a node, but the kubelet can't build its sandbox.

## 1. Read the pod's events
```
kubectl -n <ns> describe pod <pod> | sed -n '/^Events:/,$p'
```
| Event | Meaning | Go to |
|---|---|---|
| `FailedCreatePodSandBox … aws-cni … failed to assign an IP address to container` | The VPC CNI has no IP to give | 2 |
| `FailedAttachVolume` / `FailedMount` | EBS volume won't attach (other AZ, still attached elsewhere) | scenario 9 |
| `FailedCreatePodSandBox` with another plugin error | CNI broken on that node | `kubectl -n kube-system logs <aws-node-pod> -c aws-node` |

## 2. No pod IP: ask AWS why
```
kubectl get node <node> -o wide                                   # which subnet is the node in (by its IP)
aws ec2 describe-network-interfaces --filters Name=attachment.instance-id,Values=<i-…> \
  --query 'NetworkInterfaces[].{Prefixes:Ipv4Prefixes,IPs:length(PrivateIpAddresses)}'
aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=AssignPrivateIpAddresses
aws ec2 describe-subnets --subnet-ids <subnet> --query 'Subnets[].AvailableIpAddressCount'
```
- `InsufficientCidrBlocks` + `Prefixes: null`: prefix delegation is on and the subnet has no free, aligned /28 left,
  even if `AvailableIpAddressCount` is not 0 (drill S7: 10 free IPs, 0 free /28s).
- `InsufficientFreeAddressesInSubnet`: the subnet is simply full.
- ENI limit reached: the instance type can't hold more ENIs/prefixes (`maxPods` too high for it).

## 3. Fix (in Git)
Move the node group to subnets with room: the EC2NodeClass `subnetSelectorTerms`. Karpenter marks existing nodes
`Drifted` and replaces them by itself (drill S7: 49 s from push to pods Running). Longer term: bigger subnets, a
subnet CIDR reservation for prefixes, or a secondary CIDR (100.64.0.0/16) for pods with CNI custom networking.
