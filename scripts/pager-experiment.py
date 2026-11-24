#!/usr/bin/env python3
"""Pager-noise experiment: a "legacy" alert set vs the cleaned, provisioned set, on the same traffic.

  seed   create folder "Legacy", a blackhole contact point and 10 deliberately bad rules (Grafana API)
  watch  poll Grafana every 30 s and log each new firing alert instance to a CSV (run in background)
  count  summarise the CSV: pages per rule, legacy vs clean, and the reduction
  clean  delete the Legacy folder and the blackhole contact point

Grafana is reached through kubectl port-forward (GRAFANA_URL, default http://localhost:3000).
Credentials come from the chart's Secret at run time (GF_USER / GF_PASS env), never from Git.
Legacy rules never email: rule-level notification_settings route them to a blackhole webhook.
"""
import base64, csv, json, os, sys, time, urllib.request, urllib.error
from collections import Counter
from datetime import datetime, timezone

URL = os.environ.get("GRAFANA_URL", "http://localhost:3000")
USER, PASS = os.environ.get("GF_USER", "admin"), os.environ.get("GF_PASS", "")
CSV = os.environ.get("PAGES_CSV", "pages.csv")
FOLDER_UID = "legacy-alerts"

def api(method, path, body=None):
    req = urllib.request.Request(URL + path, method=method, data=json.dumps(body).encode() if body is not None else None)
    req.add_header("Content-Type", "application/json")
    req.add_header("X-Disable-Provenance", "true")  # so the experiment rules stay editable/deletable
    req.add_header("Authorization", "Basic " + base64.b64encode(f"{USER}:{PASS}".encode()).decode())
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {path} -> {e.code}: {e.read().decode()[:300]}")

# (uid, title, PromQL, threshold, for, noDataState, the flaw it demonstrates)
LEGACY = [
    ("lg-pod-cpu", "Pod CPU high", 'max by (instance) (k8s_pod_cpu_usage)', 0.2, "0s", "OK",
     "cause, not symptom; per pod; no for:"),
    ("lg-pod-mem", "Container memory above 300 MB",
     'max by (instance) (container_memory_working_set_bytes)', 300e6, "0s", "OK",
     "cause, not symptom; arbitrary absolute threshold"),
    ("lg-restart", "Pod restarted", 'sum by (namespace, pod) (increase(kube_pod_container_status_restarts_total[5m]))', 0, "0s", "OK",
     "any single restart pages"),
    ("lg-svc-errors", "Service errors above 1%",
     '100 * sum by (service_name) (rate(traces_span_metrics_calls_total{status_code="STATUS_CODE_ERROR", span_kind="SPAN_KIND_SERVER"}[1m])) / sum by (service_name) (rate(traces_span_metrics_calls_total{span_kind="SPAN_KIND_SERVER"}[1m]))', 1, "0s", "OK",
     "threshold too tight, 1m window, no for: (flaps)"),
    ("lg-frontend-errors", "Frontend errors",
     '100 * sum (rate(traces_span_metrics_calls_total{service_name="frontend", status_code="STATUS_CODE_ERROR", span_kind="SPAN_KIND_SERVER"}[1m])) / sum (rate(traces_span_metrics_calls_total{service_name="frontend", span_kind="SPAN_KIND_SERVER"}[1m]))', 1, "0s", "OK",
     "duplicate of the service-errors rule"),
    ("lg-latency", "Service p95 above 300 ms",
     'histogram_quantile(0.95, sum by (service_name, le) (rate(traces_span_metrics_duration_milliseconds_bucket{span_kind="SPAN_KIND_SERVER"}[1m])))', 300, "0s", "OK",
     "every service, arbitrary threshold, no for:"),
    ("lg-not-ready", "Pod not ready", 'sum by (namespace, pod) (kube_pod_status_ready{condition="false"})', 0, "0s", "OK",
     "fires on every rollout and scale-up"),
    ("lg-replicas-changed", "Deployment replicas changed", 'max by (namespace, deployment) (changes(kube_deployment_spec_replicas[10m]))', 0, "0s", "OK",
     "informational event paged as an incident (HPA scaling)"),
    ("lg-node-cpu", "Node CPU above 1 core",
     'max(k8s_node_cpu_usage)', 1, "0s", "OK",
     "cause, not symptom; busy nodes are the goal of bin packing"),
    ("lg-old-slo", "Checkout SLO (old query)",
     '100 * sum (rate(traces_spanmetrics_calls_total{service="checkout", status_code="STATUS_CODE_ERROR"}[5m])) / sum (rate(traces_spanmetrics_calls_total{service="checkout"}[5m]))', 5, "0s", "Alerting",
     "wrong metric name + NoData=Alerting: pages forever (the real story 14 bug)"),
]
FLAW = {uid: flaw for uid, *_, flaw in LEGACY}

def rule(uid, title, expr, thr, for_, nodata, flaw):
    return {
        "uid": uid, "title": title, "folderUID": FOLDER_UID, "ruleGroup": "legacy", "orgID": 1,
        "condition": "C", "for": for_, "noDataState": nodata, "execErrState": "Alerting",
        "labels": {"severity": "page", "legacy": "true"},
        "annotations": {"summary": f"Legacy rule. Flaw: {flaw}"},
        "notification_settings": {"receiver": "blackhole", "group_by": ["..."]},  # '...' = no grouping: one page per instance
        "data": [
            {"refId": "A", "datasourceUid": "mimir", "relativeTimeRange": {"from": 600, "to": 0},
             "model": {"refId": "A", "expr": expr, "instant": True}},
            {"refId": "B", "datasourceUid": "__expr__", "model": {"refId": "B", "type": "reduce", "expression": "A", "reducer": "last"}},
            {"refId": "C", "datasourceUid": "__expr__",
             "model": {"refId": "C", "type": "threshold", "expression": "B", "conditions": [{"evaluator": {"type": "gt", "params": [thr]}}]}},
        ],
    }

def seed():
    folders = {f["uid"] for f in api("GET", "/api/folders")}
    if FOLDER_UID not in folders:
        api("POST", "/api/folders", {"uid": FOLDER_UID, "title": "Legacy"})
    cps = {c["name"] for c in api("GET", "/api/v1/provisioning/contact-points")}
    if "blackhole" not in cps:
        api("POST", "/api/v1/provisioning/contact-points",
            {"name": "blackhole", "type": "webhook", "settings": {"url": "http://127.0.0.1:9/"}})
    for r in LEGACY:
        api("POST", "/api/v1/provisioning/alert-rules", rule(*r))
        print("seeded", r[0], "-", r[6])
    print(f"{len(LEGACY)} legacy rules seeded in folder Legacy (blackhole receiver, no email).")

def firing():
    """Every alert instance currently Alerting, from Grafana's own rule evaluation."""
    out = []
    for g in api("GET", "/api/prometheus/grafana/api/v1/rules").get("data", {}).get("groups", []):
        for r in g.get("rules", []):
            for a in r.get("alerts", []) or []:
                if a.get("state", "").lower().startswith("alerting"):
                    out.append((r.get("labels", {}).get("legacy") == "true" or g.get("file") == "Legacy", r["name"],
                                json.dumps(a.get("labels", {}), sort_keys=True)))
    return out

def watch():
    seen, new_file = set(), not os.path.exists(CSV)
    with open(CSV, "a", newline="") as f:
        w = csv.writer(f)
        if new_file:
            w.writerow(["time_utc", "set", "rule", "instance_labels"])
        if not new_file:  # resuming: alerts already firing were logged before, don't count them twice
            try:
                seen = set(firing())
            except (OSError, SystemExit):
                pass
        print(f"watching every 30 s -> {CSV} (Ctrl-C to stop)")
        while True:
            try:
                now = set(firing())
            except (OSError, SystemExit) as e:  # port-forward blips: keep watching, don't lose state
                print("poll failed, retrying:", e, file=sys.stderr)
                time.sleep(30)
                continue
            for legacy, name, labels in now - seen:  # an instance that started firing = one page
                w.writerow([datetime.now(timezone.utc).isoformat(timespec="seconds"), "legacy" if legacy else "clean", name, labels])
                f.flush()
            seen = now  # an instance that resolves and fires again counts again, like a real pager
            time.sleep(30)

def count():
    rows = list(csv.DictReader(open(CSV)))
    if not rows:
        sys.exit("no pages recorded yet")
    by_set = Counter(r["set"] for r in rows)
    print(f"window: {rows[0]['time_utc']} -> {rows[-1]['time_utc']}\n")
    for s in ("legacy", "clean"):
        print(f"{s}: {by_set.get(s, 0)} pages")
        for name, n in Counter(r["rule"] for r in rows if r["set"] == s).most_common():
            print(f"   {n:4}  {name}")
    lg, cl = by_set.get("legacy", 0), by_set.get("clean", 0)
    if lg:
        print(f"\nreduction: {lg} -> {cl} pages = {100 * (lg - cl) / lg:.0f}% fewer")
    print("\nNext: mark each clean page real or false (did users feel it?), and each legacy rule's flaw from the seed list.")

def clean():
    api("DELETE", f"/api/folders/{FOLDER_UID}?forceDeleteRules=true")
    for c in api("GET", "/api/v1/provisioning/contact-points"):
        if c["name"] == "blackhole":
            api("DELETE", f"/api/v1/provisioning/contact-points/{c['uid']}")
    print("Legacy folder, its rules and the blackhole contact point removed.")

if __name__ == "__main__":
    {"seed": seed, "watch": watch, "count": count, "clean": clean}.get(sys.argv[1] if len(sys.argv) > 1 else "", lambda: sys.exit(__doc__))()
