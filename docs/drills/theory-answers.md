# Theory answers: the gaps from the question lists

Short, interview-ready answers for the ❌ gaps in [question-map.md](question-map.md), tied to this lab where possible. Rehearse them out loud; don't memorise word for word.

---

## E1. Kubernetes architecture (S2 #6)

```text
            CONTROL PLANE (on EKS: run by AWS, multi-AZ, you never SSH to it)
 ┌────────────────────────────────────────────────────────────────────┐
 │  kube-apiserver ◀──▶ etcd (the only database: all cluster state)   │
 │       ▲   ▲   ▲                                                    │
 │       │   │   └── scheduler            picks a node for new pods   │
 │       │   └────── controller-manager   Deployment→ReplicaSet→Pod… │
 │       └────────── cloud-controller     AWS integration             │
 └───────┼────────────────────────────────────────────────────────────┘
         │ everything talks ONLY to the API server
 ┌───────┼──────────── WORKER NODE (our EC2: system nodes + Karpenter) ┐
 │  kubelet ── runs pods via containerd, reports status                │
 │  kube-proxy ── Service IPs → pod IPs (iptables)                     │
 │  VPC CNI (aws-node) ── gives pods real VPC IPs                      │
 └─────────────────────────────────────────────────────────────────────┘
```

- **API server:** the front door. Authenticates, authorises, validates, writes to etcd. Nothing else touches etcd.
- **etcd:** key-value store of desired and actual state. Lose it, lose the cluster (EKS backs it up for you).
- **Scheduler:** watches for pods with no node; filters nodes (resources, taints, affinity, nodeSelector), scores the rest, binds the pod.
- **Controllers:** loops that make actual = desired. The Deployment controller created the ReplicaSets we saw in drill 02.
- **kubelet:** on each node; pulls images, starts containers, runs probes. It produced the `BackOff` and `couldn't find key` events.
- **On EKS:** AWS runs the control plane; we see it through the API and the audit/authenticator logs we send to CloudWatch. Add-ons (CoreDNS, kube-proxy, VPC CNI) are ours to version.

**Lab tie-in:** drill 02's two ReplicaSets = the Deployment controller doing a rolling update; Karpenter = an extra controller that watches unschedulable pods.

## E2. What `kubectl apply` does internally (S2 #8)

```text
kubectl apply -f deploy.yaml
 1. kubectl reads kubeconfig → gets a token (on EKS: `aws eks get-token`, IAM identity)
 2. HTTPS to API server
 3. Authentication   who are you?        (IAM → EKS access entry)
 4. Authorization    may you do this?    (RBAC / access policy)
 5. Admission        mutate + validate   (defaults, webhooks: ESO, LB Controller, Pod Security)
 6. Persist to etcd  object stored with a new resourceVersion
 7. Controllers react  Deployment ctrl → ReplicaSet → Pods
 8. Scheduler binds pods to nodes; kubelet starts them
```

- **Declarative:** you send desired state; Kubernetes works out the diff. Apply is idempotent.
- **Client-side vs server-side apply:** client-side stores the last-applied config in an annotation and diffs locally; server-side apply (what our Argo CD apps use) tracks which manager owns which field on the server, so two tools don't silently overwrite each other.
- **`apply` returns as soon as the object is stored**, not when pods are running. That's why you follow with `kubectl rollout status`.

## E3. What `docker run` does; CMD vs ENTRYPOINT (S1 #6 #7, S2 #2)

```text
docker run → CLI → dockerd API → containerd → runc
  1. image present? if not, pull layers from the registry
  2. stack read-only layers + one writable layer (overlayfs)
  3. create namespaces: pid, net, mnt, uts, ipc, user   → isolation (what it can SEE)
  4. apply cgroups: CPU, memory limits                  → limits (what it can USE)
  5. set up networking (bridge / veth), mounts, env
  6. exec the process (ENTRYPOINT + CMD) as PID 1
```

- A container is **a process** with namespaces and cgroups, sharing the host kernel. Not a VM.
- Kubernetes skips dockerd: kubelet → containerd → runc. Same idea.
- `memory` limit → cgroup → kernel OOM kill → exit 137 (OOMKilled).

| | ENTRYPOINT | CMD |
|---|---|---|
| Role | The executable | Default arguments (or default command) |
| Override | `--entrypoint` / K8s `command:` | args after the image / K8s `args:` |
| Combined | `ENTRYPOINT ["app"]` + `CMD ["--port","8080"]` → `app --port 8080` | |

- Use **exec form** (`["app"]`), not shell form (`app`): with shell form, `sh` is PID 1 and doesn't forward SIGTERM, so graceful shutdown breaks (pods take 30 s to die, then exit 137).
- Wrong path → exit 127 (not found); wrong CPU architecture → `exec format error`.

## E4. Linux: high CPU / memory / disk (S1 #4)

| Resource | First look | Dig deeper | Watch out for |
|---|---|---|---|
| CPU | `uptime`, `top` (us/sy/wa/st) | `ps -eo pid,pcpu,comm --sort=-pcpu \| head` | High load + low CPU = I/O wait (`wa`); `st` = noisy neighbour |
| Memory | `free -h` (look at **available**) | `ps --sort=-rss`, `dmesg -T \| grep -i oom` | "used" includes page cache; OOM killer picks the biggest |
| Disk space | `df -h` | `du -xh / --max-depth=2 \| sort -h` | **`df -i`** inodes full while space is free; deleted-but-open files: `lsof +L1` |
| Disk I/O | `iostat -xz 1` | `iotop` | `%util` near 100, `await` high |

On EKS nodes: no SSH. Use `aws ssm start-session` (our nodes have the SSM policy) or `kubectl debug node/<name> -it --image=busybox`.

## E5. Networking quick set (S1 #2 #3, S2 #14 #15)

- **TCP vs UDP:** TCP = connection, ordered, retransmits (HTTPS, SSH, Postgres). UDP = no connection, no guarantees, low overhead (DNS, VoIP, QUIC/HTTP3 adds reliability on top).
- **DNS step by step:** app cache → `/etc/resolv.conf` resolver (in pods: CoreDNS, with search domains and `ndots:5`) → recursive resolver (VPC: Route 53 Resolver at .2) → root → TLD → authoritative → answer cached for TTL. In pods, short names like `astronomy-db` resolve via the search list to `astronomy-db.otel-demo.svc.cluster.local`.
- **L4 vs L7:** L4 (NLB) sees IP + port, forwards TCP/UDP, very fast, preserves client IP. L7 (ALB) understands HTTP: routes by host/path/header, terminates TLS, works with WAF. **Our ALB is L7**: its rule forwards only when CloudFront's secret header matches.

## E6. Service-to-service auth (S2 #18): how important?

**Medium-high for an architect round, low for hands-on rounds.** Expect it as a design question ("how do services trust each other?"), rarely as a debugging task. Know three layers:

```text
1. NETWORK   who can even connect?      NetworkPolicy (default-deny + allow-list), security groups for pods
2. IDENTITY  who is calling?            mTLS with workload identity (service mesh: Istio / Linkerd; SPIFFE IDs)
3. AUTHZ     may this caller do this?   mesh AuthorizationPolicy, or JWTs (OAuth2 client credentials) checked by the service
```

- **Pod → AWS** (we have it): Pod Identity / IRSA, short-lived credentials, no keys.
- **Pod → pod** (gap): NetworkPolicy is cheap and we'll do it hands-on (drill B7; VPC CNI supports it once enabled). mTLS via a mesh is a design answer: "Linkerd for simple automatic mTLS, Istio when you also need L7 policy and traffic shifting; cost is sidecars or ambient mode, plus operational complexity."
- **Interview line:** *"Zero trust inside the cluster: default-deny NetworkPolicies, mTLS for identity and encryption in transit, and authorisation on top, either mesh policy or JWT. Secrets never in Git; workload identity for cloud access."*

## E7. Terraform state, dependencies, multi-env (S2 #11 #13, S1 #23)

- **State:** maps resources in code to real IDs. Ours is in S3, versioned, encrypted, locked with `use_lockfile` (S3 conditional writes, no DynamoDB). Never edit by hand; use `state mv`, `moved` blocks, `import`, `state rm`.
- **Dependency graph:** Terraform builds a DAG from references (`module.eks.cluster_name` → implicit dependency) and creates in parallel where it can. `depends_on` only for hidden dependencies (our `helm_release.karpenter` → `module.eks`). `terraform graph` shows it.
- **Multi-env layout:** reusable modules + one root per environment (or per env per component), separate state per env, separate AWS accounts for prod. Ours already splits persistent (`infra/base`) from disposable (`infra`). Workspaces are fine for identical short-lived copies, not for prod vs dev isolation.

## S1 #16. A 25-minute pipeline (pipeline speed)

1. Measure first: which stage is slow (timestamps per step).
2. Cache: dependencies, Docker layers (`cache-from/to: type=gha` in buildx), Terraform providers.
3. Do less: path filters (ours only builds when `src/<svc>/**` changes), build only changed services.
4. Parallelise: matrix per service (ours), split tests.
5. Order the Dockerfile so rarely-changing layers (deps) come before code.
6. Bigger or self-hosted runners only after the above.

## S1 #21. Change Terraform without recreating resources

- Renamed a resource or moved it into a module → **`moved { from = … to = … }`** block (reviewable in a PR), or `terraform state mv`.
- Resource exists but not in state → `import` block / `terraform import` (we did this for the Karpenter Helm release, story 8).
- Remove from Terraform without destroying → `removed` block / `terraform state rm`.
- Always check `plan` shows **no destroy/create** before applying.
