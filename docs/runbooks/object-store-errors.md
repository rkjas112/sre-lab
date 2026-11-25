# Runbook: telemetry backend can't use its S3 bucket

Alert: `object-store-errors` (page, 10 min). Covers Loki, Tempo, Mimir, Pyroscope.

**Why it pages:** ingestion keeps working, so nothing else looks wrong, but new data can't be saved. It waits in
memory and in the WAL (Loki: `/var/loki/wal` on its 10 GiB disk). A restart replays the WAL, but the longer this lasts
the more memory it takes; a full WAL disk or an OOM loop means lost data. Old data also silently disappears from queries: in drill S10 a Loki query
for logs from 3 h earlier returned *success with zero lines*, not an error.

## 1. What error?
```
kubectl -n observability logs <loki-0|tempo-0|mimir-0|pyroscope-0> --since=10m | grep -iE "403|AccessDenied|NoSuchBucket|SlowDown"
```
| Error | Usual cause |
|---|---|
| `AccessDenied` / 403 | IAM role lost its policy, policy edited, bucket policy denies, KMS key policy |
| `NoSuchBucket` | bucket name wrong in values, or the bucket was deleted |
| no credentials / `InvalidIdentityToken` | Pod Identity association missing or wrong service account name |
| `SlowDown` / 503 | S3 throttling: too many small requests |

Loki's metric labels every non-2xx answer as `status_code="500"`; the log line has the real 403.

## 2. Which identity, and what does it have?
The log line names the role (`assumed-role/<role>/eks-...`).
```
aws eks list-pod-identity-associations --cluster-name sre-lab --namespace observability
aws iam list-attached-role-policies --role-name <role>
aws iam list-role-policies --role-name <role>
aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=DetachRolePolicy  # who, when
```

## 3. Fix through Terraform, not the console
```
make plan    # drift shows as "will be created / updated" on the IAM resources
make apply   # applies exactly the saved plan
```
Then check: no new AccessDenied lines, `loki_ingester_chunks_flush_failures_total` flat, flush queue back to 0,
and an old-logs query returns lines again.
