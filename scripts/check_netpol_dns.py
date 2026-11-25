#!/usr/bin/env python3
"""CI guard (drill S12): every namespace with a default-deny egress NetworkPolicy must still allow DNS to CoreDNS.

The S12 bug: a DNS rule written as `to: [{podSelector: {k8s-app: kube-dns}}]` without a namespaceSelector only
matches pods in the policy's OWN namespace, so DNS to kube-system was denied and every lookup timed out.
Usage: python3 scripts/check_netpol_dns.py gitops/   (exit 1 on a namespace without a valid DNS rule)
Opt out on the default-deny policy with the annotation sre-lab/dns-not-needed: "true" (stated reason in a comment).
"""
import pathlib, sys, yaml

def policies(root):
    for p in pathlib.Path(root).rglob("*.y*ml"):
        try:
            docs = list(yaml.safe_load_all(p.read_text()))
        except yaml.YAMLError:
            continue
        for d in docs:
            if isinstance(d, dict) and d.get("kind") == "NetworkPolicy":
                yield p, d

def is_default_deny_egress(spec):
    return spec.get("podSelector") in ({}, None) and "Egress" in spec.get("policyTypes", []) and not spec.get("egress")

def allows_dns(spec):
    if spec.get("podSelector") not in ({}, None):          # must cover every pod in the namespace
        return False
    for rule in spec.get("egress") or []:
        ports = rule.get("ports") or []
        if ports and not any(pt.get("port") in (53, "53", "dns") and pt.get("protocol", "TCP") == "UDP" for pt in ports):
            continue
        for peer in rule.get("to") or []:
            ns = (peer.get("namespaceSelector") or {}).get("matchLabels", {})
            if ns.get("kubernetes.io/metadata.name") == "kube-system":
                return True
            if "namespaceSelector" in peer and peer["namespaceSelector"] == {}:
                return True                                  # any namespace (broad, but DNS works)
            if "ipBlock" in peer:
                return True
    return False

deny, dns = {}, set()
for path, d in policies(sys.argv[1] if len(sys.argv) > 1 else "gitops"):
    ns, spec = d.get("metadata", {}).get("namespace", "default"), d.get("spec", {})
    if is_default_deny_egress(spec) and d["metadata"].get("annotations", {}).get("sre-lab/dns-not-needed") != "true":
        deny[ns] = path
    if allows_dns(spec):
        dns.add(ns)

bad = sorted(set(deny) - dns)
for ns in bad:
    print(f"FAIL {ns}: default-deny egress ({deny[ns]}) but no rule allows UDP 53 to CoreDNS in kube-system "
          f"(a podSelector without namespaceSelector only matches pods in {ns})")
print(f"checked {len(deny)} default-deny namespaces: {len(deny) - len(bad)} OK, {len(bad)} failing")
sys.exit(1 if bad else 0)
