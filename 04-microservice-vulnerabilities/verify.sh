#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }
psa() { kubectl get ns "$1" -o jsonpath="{.metadata.labels.pod-security\.kubernetes\.io/$2}"; }
E="kubectl -n kube-system exec etcd-cks-control-plane --"
CERTS="--cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key"

section "4.1 Pod Security Standards"
eq "prod enforce=baseline" "baseline" psa prod enforce
eq "prod warn + audit = restricted" "restricted/restricted" bash -c "echo \$(kubectl get ns prod -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/warn}/{.metadata.labels.pod-security\.kubernetes\.io/audit}')"
check "prod: all modes at version latest" bash -c "kubectl get ns prod -o json | jq -e '.metadata.labels as \$l | [\"enforce\",\"warn\",\"audit\"] | all(\$l[\"pod-security.kubernetes.io/\" + . + \"-version\"]==\"latest\")'"
eq "sandbox enforce=restricted" "restricted" psa sandbox enforce
eq "sandbox/api ready" "1" k -n sandbox get deploy api -o jsonpath='{.status.readyReplicas}'

section "4.2 Encryption at rest"
check "enc.yaml: secrets with aescbc first, identity fallback" docker exec cks-control-plane sh -c "f=/etc/kubernetes/enc/enc.yaml; grep -q secrets \$f && a=\$(grep -n 'aescbc:' \$f | head -1 | cut -d: -f1) && i=\$(grep -n 'identity:' \$f | head -1 | cut -d: -f1) && [ \$a -lt \$i ]"
check "API server uses /etc/kubernetes/enc/enc.yaml" docker exec cks-control-plane grep -q -- '--encryption-provider-config=/etc/kubernetes/enc/enc.yaml' /etc/kubernetes/manifests/kube-apiserver.yaml
check "Secret default/plain readable via the API" bash -c "[[ \$(kubectl get secret plain -o jsonpath='{.data.password}' | base64 -d) == visible ]]"
check "default/plain is encrypted in etcd" bash -c "$E etcdctl $CERTS get /registry/secrets/default/plain | grep -q 'k8s:enc:aescbc:v1:'"
check "all secrets re-encrypted" bash -c "for s in \$($E etcdctl $CERTS get /registry/secrets --prefix --keys-only | grep .); do $E etcdctl $CERTS get \$s --print-value-only | head -c 20 | grep -q 'k8s:enc:aescbc' || exit 1; done"

section "4.3 Secrets"
check "Secret app-db in prod" bash -c "[[ \$(kubectl -n prod get secret app-db -o jsonpath='{.data.password}' | base64 -d) == 'S3cure!' ]]"
check "db-client reads the password from /run/secrets/db/password" bash -c "kubectl -n prod exec db-client -- cat /run/secrets/db/password | grep -q 'S3cure!'"
check "file mode 0400" bash -c "kubectl -n prod get pod db-client -o json | jq -e '.spec.volumes | any(.secret.secretName==\"app-db\" and ((.secret.defaultMode==256) or (.secret.items // [] | any(.mode==256))))'"
check "db-client has no secret env vars" bash -c "kubectl -n prod get pod db-client >/dev/null && ! kubectl -n prod get pod db-client -o json | jq -e '.spec.containers[] | (.env[]?.valueFrom.secretKeyRef), (.envFrom[]?.secretRef) | select(. != null)'"

section "4.4 RuntimeClass"
eq "RuntimeClass gvisor → runsc" "runsc" k get runtimeclass gvisor -o jsonpath='{.handler}'
eq "pod sandboxed uses gvisor" "gvisor" k -n sandbox get pod sandboxed -o jsonpath='{.spec.runtimeClassName}'

section "4.5 Multi-tenancy"
check "NetworkPolicy: default deny ingress, only from tenant-red" bash -c "kubectl -n tenant-red get netpol -o json | jq -e '[.items[].spec | select((.podSelector | length)==0 and (.policyTypes // [\"Ingress\"] | index(\"Ingress\")))] | length>0 and all(.ingress // [] | all(.from // [] | length>0 and all(.namespaceSelector==null or .namespaceSelector.matchLabels[\"kubernetes.io/metadata.name\"]==\"tenant-red\")))'"
eq "Quota: requests.cpu 2, requests.memory 2Gi, 20 pods" "2/2Gi/20" bash -c "kubectl -n tenant-red get quota -o json | jq -r '.items[0].spec.hard | \"\(.[\"requests.cpu\"])/\(.[\"requests.memory\"])/\(.pods)\"'"
check "LimitRange with container defaults" bash -c "kubectl -n tenant-red get limitrange -o json | jq -e '[.items[].spec.limits[] | select(.type==\"Container\" and (.default or .defaultRequest))] | length>0'"
eq "tenant-red enforce=restricted" "restricted" psa tenant-red enforce
eq "red-team can edit in tenant-red" "yes" k auth can-i create deploy -n tenant-red --as=x --as-group=red-team
check "red-team can NOT edit elsewhere" bash -c "[[ \$(kubectl auth can-i create deploy -n tenant-red --as=x --as-group=red-team) == yes && \$(kubectl auth can-i create deploy -n default --as=x --as-group=red-team) == no ]]"

section "4.6 Insecure workload"
eq "payments enforce=restricted" "restricted" psa payments enforce
eq "gateway ready" "1" k -n payments get deploy gateway -o jsonpath='{.status.readyReplicas}'
check "No privileged/hostPID/hostPath/env secret" bash -c \
  "kubectl -n payments get deploy gateway -o json | jq -e '.spec.template.spec as \$s | (\$s.hostPID != true) and (\$s.hostNetwork != true) and ([\$s.containers[].securityContext.privileged] | all(. != true)) and ([\$s.volumes[]? | select(.hostPath)] | length == 0) and ([\$s.containers[].env[]?.valueFrom.secretKeyRef] | length == 0)'"
check "API key mounted as a file" bash -c "kubectl -n payments get deploy gateway -o json | jq -e '.spec.template.spec | [.volumes[]? | select(.secret.secretName==\"payment-gateway\") | .name] as \$v | .containers[0].volumeMounts // [] | any(.name as \$n | \$v | index(\$n))'"
check "/tmp/gateway-issues.txt has ≥ 5 lines" bash -c "[[ \$(grep -c . /tmp/gateway-issues.txt) -ge 5 ]]"

section "4.7 Istio mTLS"
check "mesh: sidecar injection on" bash -c "[[ \$(kubectl get ns mesh -o jsonpath='{.metadata.labels.istio-injection}') == enabled || -n \$(kubectl get ns mesh -o jsonpath='{.metadata.labels.istio\.io/rev}') ]]"
check "STRICT mTLS for mesh" bash -c "kubectl get peerauthentication -A -o json | jq -e '.items | any((.metadata.namespace==\"mesh\" or .metadata.namespace==\"istio-system\") and (.spec.selector==null) and .spec.mtls.mode==\"STRICT\")'"
MESH_CURL='c=$(kubectl -n mesh get deploy sleep -o jsonpath="{.spec.template.spec.containers[0].name}"); [[ $(kubectl -n mesh exec deploy/sleep -c $c -- curl -s -o /dev/null -w "%{http_code}" -m 5 http://httpbin.mesh/get) == 200 ]]'
check "mesh/sleep reaches httpbin" bash -c "$MESH_CURL"
check "client without sidecar is rejected" bash -c "$MESH_CURL && ! kubectl run v47 -n default --rm -i --restart=Never --image=curlimages/curl -- curl -sf -m 5 http://httpbin.mesh/get >/dev/null 2>&1"

summary
