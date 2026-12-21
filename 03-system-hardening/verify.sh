#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }
NS=hardening

# seccomp profile of the first container: container level wins over pod level
SECCOMP='(.spec.containers[0].securityContext.seccompProfile // .spec.securityContext.seccompProfile)'
pod_seccomp() { kubectl -n $NS get pod "$1" -o json | jq -c "$SECCOMP | {type, localhostProfile}"; }

section "3.1 RuntimeDefault"
eq "rt-default uses RuntimeDefault" '{"type":"RuntimeDefault","localhostProfile":null}' pod_seccomp rt-default
check "Seccomp mode 2 inside the container" bash -c "kubectl -n $NS exec rt-default -- grep -q 'Seccomp:.*2' /proc/1/status"

section "3.2 Custom seccomp"
eq "no-chmod uses deny-chmod.json (Localhost)" '{"type":"Localhost","localhostProfile":"profiles/deny-chmod.json"}' pod_seccomp no-chmod
check "touch works" kubectl -n $NS exec no-chmod -- touch /tmp/x
check "chmod is blocked" bash -c "kubectl -n $NS exec no-chmod -- touch /tmp/x && ! kubectl -n $NS exec no-chmod -- chmod 777 /tmp"
eq "audit-seccomp uses audit.json (Localhost)" '{"type":"Localhost","localhostProfile":"profiles/audit.json"}' pod_seccomp audit-seccomp

section "3.3 AppArmor (needs an AppArmor host)"
if kubectl -n $NS get pod aa-pod >/dev/null 2>&1; then
  check "aa-pod uses k8s-deny-write" bash -c "kubectl -n $NS get pod aa-pod -o json | jq -e '(.spec.containers[0].securityContext.appArmorProfile // .spec.securityContext.appArmorProfile) | .type==\"Localhost\" and .localhostProfile==\"k8s-deny-write\"'"
  check "writes are denied" bash -c "kubectl -n $NS exec aa-pod -- true && ! kubectl -n $NS exec aa-pod -- touch /tmp/x"
elif active; then
  echo "  ⏭  aa-pod not found – skipped"
fi

section "3.4 Host attack surface"
check "/tmp/port-4444.txt names the pod" bash -c "[[ \$(tr -d '[:space:]' < /tmp/port-4444.txt) == monitoring-legacy/node-exporter-old* ]]"
check "Workload removed" bash -c "[[ -z \$(kubectl -n monitoring-legacy get deploy,ds,pod -o name 2>/dev/null | grep node-exporter-old) ]]"
check "Nothing listens on 4444 anymore" bash -c "! docker exec cks-worker ss -tln | grep -q ':4444 '"

section "3.5 File permissions"
eq "config.yaml root:root 600" "root:root 600" docker exec cks-worker stat -c '%U:%G %a' /var/lib/kubelet/config.yaml
eq "kubelet.conf root:root 600" "root:root 600" docker exec cks-worker stat -c '%U:%G %a' /etc/kubernetes/kubelet.conf
eq "cks-worker Ready" "True" k get node cks-worker -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}'

section "3.6 Least privilege"
LP() { kubectl -n $NS get deploy least-priv -o json | jq '.spec.template.spec'; }
eq "least-priv ready" "1" k -n $NS get deploy least-priv -o jsonpath='{.status.readyReplicas}'
check "runs as non-root" bash -c "kubectl -n $NS get deploy least-priv -o json | jq -e '.spec.template.spec | (.containers[0].securityContext.runAsNonRoot // .securityContext.runAsNonRoot)==true or ((.containers[0].securityContext.runAsUser // .securityContext.runAsUser // 0) > 0)'"
check "read-only root fs + emptyDirs at /tmp and /var/cache/nginx" bash -c "kubectl -n $NS get deploy least-priv -o json | jq -e '.spec.template.spec | [.volumes[]? | select(.emptyDir) | .name] as \$v | .containers[0] | .securityContext.readOnlyRootFilesystem==true and ([.volumeMounts[]? | select(.name as \$n | \$v | index(\$n)) | .mountPath] as \$m | (\$m | index(\"/tmp\")) and (\$m | index(\"/var/cache/nginx\")))'"
check "drop ALL, no privilege escalation" bash -c "kubectl -n $NS get deploy least-priv -o json | jq -e '.spec.template.spec.containers[0].securityContext | .allowPrivilegeEscalation==false and (.capabilities.drop // [] | index(\"ALL\"))'"
check "no token mounted" bash -c "kubectl -n $NS get deploy least-priv -o json | jq -e '.spec.template.spec.automountServiceAccountToken==false'"
check "RuntimeDefault seccomp" bash -c "kubectl -n $NS get deploy least-priv -o json | jq -e '.spec.template | $SECCOMP.type==\"RuntimeDefault\"'"

section "3.7 External network"
check "fetcher-egress: app=fetcher, Egress" bash -c "kubectl -n $NS get netpol fetcher-egress -o json | jq -e '.spec.podSelector.matchLabels.app==\"fetcher\" and (.spec.policyTypes | index(\"Egress\"))'"
check "203.0.113.0/24 on TCP 443" bash -c "kubectl -n $NS get netpol fetcher-egress -o json | jq -e '.spec.egress | any((.to // [] | any(.ipBlock.cidr==\"203.0.113.0/24\")) and (.ports // [] | any(.port==443 and (.protocol // \"TCP\")==\"TCP\")))'"
check "otherwise only DNS (port 53)" bash -c "kubectl -n $NS get netpol fetcher-egress -o json | jq -e '.spec.egress | all(((.to // [] | length>0 and all(.ipBlock.cidr==\"203.0.113.0/24\" and ((.ipBlock.except // []) | length)==0)) and (.ports // [] | length>0 and all(.port==443))) or ((.ports // [] | length>0) and (.ports | all(.port==53))))'"

summary
