# Public site errors (CloudFront / ALB 5xx)

**What it means:** real users get errors at the edge. In-cluster dashboards can look perfectly healthy, because
internal traffic (the load generator, service-to-service calls) never passes through CloudFront or the ALB.

**Who answered the error?** `curl -sI https://<cloudfront-domain>/` and read the `server` header:
- `server: awselb/2.0` → the ALB made the error itself. A 503 means no registered or healthy targets.
- `server: envoy` → the request reached frontend-proxy; the error is inside the app (check traces).
- `x-cache: Error from cloudfront` with no origin header → CloudFront couldn't reach the origin (502/504).

**First checks for an ALB 503**
1. Targets: `aws elbv2 describe-target-health --target-group-arn <sre-lab-frontend ARN>`; empty or `draining` = deregistered.
2. Binding: `kubectl -n otel-demo get targetgroupbindings`; missing = it was deleted (Git? Argo CD prune?).
3. Pods and endpoints: `kubectl -n otel-demo get endpointslices -l kubernetes.io/service-name=frontend-proxy`.
4. Load Balancer Controller logs: `kubectl -n kube-system logs deploy/aws-load-balancer-controller | grep -i registered`.
5. `git log -- gitops/shop/manifests/`.

**Fix:** restore through Git (revert). Targets register within seconds of the binding coming back.

**Seen in:** drill S4 (2026-11-25), the TargetGroupBinding removed from Git and pruned by Argo CD.
