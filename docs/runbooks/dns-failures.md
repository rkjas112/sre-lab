# Runbook: pods can't resolve service names (DNS)

Alert: `dns-lookup-failures` (ticket, 5 min): shop logs contain `lookup <name>: i/o timeout`, `no such host`,
`Temporary failure in name resolution` or `EAI_AGAIN`. Usually arrives with SLO burn and latency alerts: a DNS
timeout costs 5 s per try, and with `ndots:5` a short name is tried against every search domain (S12: 20 s, then fail).

## 1. Is it DNS, or the network?
Pick a pod in the failing namespace that has a shell or Python (most of the shop is distroless; `load-generator`
has Python):
```
kubectl -n otel-demo exec deploy/load-generator -- python3 -c "import socket;print(socket.gethostbyname('shipping'))"
kubectl -n otel-demo exec deploy/load-generator -- python3 -c "import urllib.request as u;print(u.urlopen('http://<pod-ip>:8080/',timeout=5).status)"
```
Name fails but the pod IP answers (even 404) = DNS only. Both fail = network policy / CNI / the target.

## 2. Is CoreDNS fine?
```
kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide     # Running, Ready, how many
kubectl -n kube-system logs -l k8s-app=kube-dns --since=10m      # errors, SERVFAIL, upstream timeouts
kubectl -n <other-ns> exec <pod> -- nslookup <svc>.<ns>.svc.cluster.local   # works elsewhere = client side
```

## 3. NetworkPolicy (the S12 cause)
```
kubectl -n <ns> get networkpolicy
kubectl -n <ns> get networkpolicy <dns-policy> -o jsonpath='{.spec.egress}'
git log -3 -- gitops/platform/cluster/network-policies.yaml
```
With default-deny egress, DNS needs an explicit rule to kube-system:
```
- to:
    - namespaceSelector: { matchLabels: { kubernetes.io/metadata.name: kube-system } }
      podSelector: { matchLabels: { k8s-app: kube-dns } }     # same list item = AND
  ports: [{ protocol: UDP, port: 53 }, { protocol: TCP, port: 53 }]
```
A `podSelector` alone only matches pods in the policy's own namespace. Two separate list items mean OR.
CI runs `scripts/check_netpol_dns.py` on every change to `gitops/` (workflow `gitops-lint`).

## 4. Fix
`git revert` the policy change, Argo CD applies it in about a minute. Then check: lookup works in ms, the
lookup errors stop in Loki, and the SLO burn alert resolves.
