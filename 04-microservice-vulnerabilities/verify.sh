#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }
psa() { kubectl get ns "$1" -o jsonpath="{.metadata.labels.pod-security\.kubernetes\.io/$2}"; }
E="kubectl -n kube-system exec etcd-cks-control-plane --"
CERTS="--cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key"

section "4.1 Pod Security Standards"
eq "prod enforce=baseline" "baseline" psa prod enforce
eq "prod warn=restricted" "restricted" psa prod warn
eq "prod audit=restricted" "restricted" psa prod audit
eq "sandbox enforce=restricted" "restricted" psa sandbox enforce
eq "sandbox/api ready" "1" k -n sandbox get deploy api -o jsonpath='{.status.readyReplicas}'

section "4.2 Encryption at rest"
check "API server uses an encryption provider config" docker exec cks-control-plane grep -q -- '--encryption-provider-config' /etc/kubernetes/manifests/kube-apiserver.yaml
check "default/plain is encrypted in etcd" bash -c "$E etcdctl $CERTS get /registry/secrets/default/plain | grep -q 'k8s:enc:aescbc:v1:'"
check "No plain-text 'visible' in etcd" bash -c "! $E etcdctl $CERTS get /registry/secrets/default/plain | grep -q visible"

section "4.3 Secrets"
check "db-client reads the password from a file" bash -c "kubectl -n prod exec db-client -- cat /run/secrets/db/password | grep -q 'S3cure!'"
check "db-client has no secret env vars" bash -c "! kubectl -n prod get pod db-client -o json | jq -e '.spec.containers[].env[]?.valueFrom.secretKeyRef'"

section "4.4 RuntimeClass"
eq "RuntimeClass gvisor → runsc" "runsc" k get runtimeclass gvisor -o jsonpath='{.handler}'

section "4.5 Multi-tenancy"
eq "tenant-red enforce=restricted" "restricted" psa tenant-red enforce
eq "red-team can edit in tenant-red" "yes" k auth can-i create deploy -n tenant-red --as=x --as-group=red-team
eq "red-team can NOT edit elsewhere" "no" k auth can-i create deploy -n default --as=x --as-group=red-team
check "Quota + LimitRange + NetworkPolicy" bash -c "kubectl -n tenant-red get quota,limitrange,netpol --no-headers | wc -l | grep -qv '^[0-2]$'"

section "4.6 Insecure workload"
eq "payments enforce=restricted" "restricted" psa payments enforce
eq "gateway ready" "1" k -n payments get deploy gateway -o jsonpath='{.status.readyReplicas}'
check "No privileged/hostPID/hostPath/env secret" bash -c \
  "kubectl -n payments get deploy gateway -o json | jq -e '.spec.template.spec as \$s | (\$s.hostPID != true) and ([\$s.volumes[]? | select(.hostPath)] | length == 0) and ([\$s.containers[].env[]?.valueFrom.secretKeyRef] | length == 0)'"
check "/tmp/gateway-issues.txt has ≥ 5 lines" bash -c "[[ \$(grep -c . /tmp/gateway-issues.txt) -ge 5 ]]"

section "4.7 Istio mTLS"
eq "PeerAuthentication STRICT" "STRICT" k -n mesh get peerauthentication default -o jsonpath='{.spec.mtls.mode}'

summary
