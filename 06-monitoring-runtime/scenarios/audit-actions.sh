#!/usr/bin/env bash
# Task 6.4 – generates audit events from "someone else". Run once after the audit policy change.
set -euo pipefail
kubectl create ns audit-lab --dry-run=client -o yaml | kubectl apply -f -
kubectl create sa intruder -n audit-lab --dry-run=client -o yaml | kubectl apply -f -
kubectl create rolebinding intruder-admin -n audit-lab --clusterrole=admin --serviceaccount=audit-lab:intruder \
  --dry-run=client -o yaml | kubectl apply -f -
AS="--as=system:serviceaccount:audit-lab:intruder"
kubectl -n audit-lab create secret generic stolen --from-literal=token=abc $AS
kubectl -n audit-lab get secret stolen -o yaml $AS >/dev/null
kubectl -n audit-lab run escape --image=busybox:1.36 $AS --overrides='{"spec":{"containers":[{"name":"escape","image":"busybox:1.36","command":["sleep","3600"],"securityContext":{"privileged":true}}]}}'
kubectl -n audit-lab delete secret stolen $AS
echo "✅ Events generated – now investigate the audit log."
