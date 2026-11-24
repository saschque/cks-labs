#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }
SA=system:serviceaccount:shop:shop-app

section "2.1 Least privilege"
eq "shop-app can list configmaps" "yes" k auth can-i list configmaps -n shop --as=$SA
eq "shop-app can update secret shop-db" "yes" k auth can-i update secret/shop-db -n shop --as=$SA
eq "shop-app can NOT get other secrets" "no" k auth can-i get secret/other -n shop --as=$SA
eq "shop-app can NOT delete pods" "no" k auth can-i delete pods -n shop --as=$SA
check "No wildcard rules left" bash -c "! kubectl -n shop get role shop-app -o json | jq -e '.rules[] | select(.verbs[]==\"*\" or .resources[]==\"*\")'"

section "2.2 ServiceAccount defaults"
eq "reports uses SA reports" "reports" k -n shop get deploy reports -o jsonpath='{.spec.template.spec.serviceAccountName}'
eq "SA default: automount off" "false" k -n shop get sa default -o jsonpath='{.automountServiceAccountToken}'
check "No token in the reports pod" bash -c "! kubectl -n shop exec deploy/reports -- ls /var/run/secrets/kubernetes.io/serviceaccount"

section "2.3 Dangerous bindings"
check "/tmp/cluster-admin-sas.txt lists tools/helm-runner" grep -qx 'tools/helm-runner' /tmp/cluster-admin-sas.txt
eq "helm-runner: no cluster-wide rights" "no" k auth can-i create deploy -n default --as=system:serviceaccount:tools:helm-runner
eq "helm-runner: admin in tools" "yes" k auth can-i create deploy -n tools --as=system:serviceaccount:tools:helm-runner

section "2.4 Anonymous access"
eq "system:anonymous can NOT list pods" "no" k auth can-i list pods --as=system:anonymous

section "2.5 Long-lived tokens"
check "No SA token secrets outside kube-system" bash -c \
  "[[ \$(kubectl get secrets -A --field-selector type=kubernetes.io/service-account-token -o json | jq '[.items[] | select(.metadata.namespace!=\"kube-system\")] | length') -eq 0 ]]"
check "/tmp/legacy-tokens.txt lists tools/legacy-ci-token" grep -q 'tools/legacy-ci-token' /tmp/legacy-tokens.txt

section "2.6 Kubelet API"
check "kubelet anonymous auth disabled" bash -c "docker exec cks-worker sed -n '/^authentication:/,/^authorization:/p' /var/lib/kubelet/config.yaml | grep -A1 anonymous | grep -q 'enabled: false'"
check "kubelet authorization mode Webhook" docker exec cks-worker grep -q 'mode: Webhook' /var/lib/kubelet/config.yaml
eq "cks-worker Ready" "True" k get node cks-worker -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}'

section "2.7 API server"
check "/tmp/apiserver.txt: authorization_mode=Node,RBAC" grep -qx 'authorization_mode=Node,RBAC' /tmp/apiserver.txt
check "/tmp/apiserver.txt: node_restriction=yes" grep -qx 'node_restriction=yes' /tmp/apiserver.txt

summary
