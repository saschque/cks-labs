#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }
NS=hardening

section "3.1 RuntimeDefault"
eq "rt-default uses RuntimeDefault" "RuntimeDefault" k -n $NS get pod rt-default -o jsonpath='{.spec.securityContext.seccompProfile.type}'
check "Seccomp mode 2 inside the container" bash -c "kubectl -n $NS exec rt-default -- grep -q 'Seccomp:.*2' /proc/1/status"

section "3.2 Custom seccomp"
eq "no-chmod uses profiles/deny-chmod.json" "profiles/deny-chmod.json" k -n $NS get pod no-chmod -o jsonpath='{.spec.securityContext.seccompProfile.localhostProfile}'
check "chmod is blocked" bash -c "! kubectl -n $NS exec no-chmod -- chmod 777 /tmp"
check "touch works" kubectl -n $NS exec no-chmod -- touch /tmp/x

section "3.3 AppArmor (needs an AppArmor host)"
if kubectl -n $NS get pod aa-pod >/dev/null 2>&1; then
  eq "aa-pod uses k8s-deny-write" "k8s-deny-write" k -n $NS get pod aa-pod -o jsonpath='{.spec.containers[0].securityContext.appArmorProfile.localhostProfile}'
  check "writes are denied" bash -c "! kubectl -n $NS exec aa-pod -- touch /tmp/x"
elif active; then
  echo "  ⏭  aa-pod not found – skipped"
fi

section "3.4 Host attack surface"
check "/tmp/port-4444.txt names the exporter pod" grep -q 'monitoring-legacy/node-exporter-old' /tmp/port-4444.txt
check "Nothing listens on 4444 anymore" bash -c "! docker exec cks-worker ss -tln | grep -q ':4444 '"

section "3.5 File permissions"
eq "config.yaml 600" "600" docker exec cks-worker stat -c %a /var/lib/kubelet/config.yaml
eq "kubelet.conf 600" "600" docker exec cks-worker stat -c %a /etc/kubernetes/kubelet.conf

section "3.6 Least privilege"
eq "least-priv ready" "1" k -n $NS get deploy least-priv -o jsonpath='{.status.readyReplicas}'
check "readOnlyRootFilesystem, no privesc, drop ALL, no token, RuntimeDefault" bash -c \
  "kubectl -n $NS get deploy least-priv -o json | jq -e '.spec.template.spec as \$s | (\$s.automountServiceAccountToken == false) and (\$s.securityContext.seccompProfile.type == \"RuntimeDefault\") and (\$s.containers[0].securityContext | .readOnlyRootFilesystem and (.allowPrivilegeEscalation == false) and (.capabilities.drop | index(\"ALL\")))'"

section "3.7 External network"
eq "fetcher-egress allows 203.0.113.0/24" "203.0.113.0/24" k -n $NS get netpol fetcher-egress -o jsonpath='{.spec.egress[*].to[*].ipBlock.cidr}'

summary
