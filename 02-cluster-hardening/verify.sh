#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }
SA=system:serviceaccount:shop:shop-app

section "2.1 Least privilege"
CAN() { [[ $(kubectl auth can-i "$@") == yes ]]; }
POS="$(declare -f CAN); CAN list configmaps -n shop --as=$SA && CAN update secret/shop-db -n shop --as=$SA"
eq "shop-app can get + list configmaps" "yes yes" bash -c "echo \$(kubectl auth can-i get configmaps -n shop --as=$SA) \$(kubectl auth can-i list configmaps -n shop --as=$SA)"
eq "shop-app can get + update secret shop-db" "yes yes" bash -c "echo \$(kubectl auth can-i get secret/shop-db -n shop --as=$SA) \$(kubectl auth can-i update secret/shop-db -n shop --as=$SA)"
check "shop-app can NOT get other secrets" bash -c "$POS && ! CAN get secret/other -n shop --as=$SA"
check "shop-app can NOT write configmaps or delete pods" bash -c "$POS && ! CAN update configmaps -n shop --as=$SA && ! CAN delete pods -n shop --as=$SA"
check "No wildcard rules left" bash -c "kubectl -n shop get role shop-app >/dev/null && ! kubectl -n shop get role shop-app -o json | jq -e '.rules[] | select(.verbs[]==\"*\" or .resources[]==\"*\" or .apiGroups[]==\"*\")'"

section "2.2 ServiceAccount defaults"
eq "SA reports: automount off" "false" k -n shop get sa reports -o jsonpath='{.automountServiceAccountToken}'
eq "reports uses SA reports" "reports" k -n shop get deploy reports -o jsonpath='{.spec.template.spec.serviceAccountName}'
eq "SA default: automount off" "false" k -n shop get sa default -o jsonpath='{.automountServiceAccountToken}'
check "No token in the reports pod" bash -c "kubectl -n shop exec deploy/reports -- true && ! kubectl -n shop exec deploy/reports -- ls /var/run/secrets/kubernetes.io/serviceaccount/token"

section "2.3 Dangerous bindings"
HR=system:serviceaccount:tools:helm-runner
check "/tmp/cluster-admin-sas.txt lists tools/helm-runner" grep -qx 'tools/helm-runner' /tmp/cluster-admin-sas.txt
check "/tmp/cluster-admin-sas.txt: only namespace/name entries" bash -c "[[ -s /tmp/cluster-admin-sas.txt ]] && ! grep -vE '^[a-z0-9-]+/[a-z0-9.-]+\s*\$' /tmp/cluster-admin-sas.txt | grep -q ."
eq "helm-runner: admin in tools" "yes" k auth can-i create deploy -n tools --as=$HR
check "helm-runner: no cluster-wide rights" bash -c "[[ \$(kubectl auth can-i create deploy -n tools --as=$HR) == yes && \$(kubectl auth can-i create deploy -n default --as=$HR) == no ]] && ! kubectl get clusterrolebindings -o json | jq -e '.items[] | select(.roleRef.name==\"cluster-admin\" and (.subjects // [] | any(.name==\"helm-runner\" and .namespace==\"tools\")))'"

section "2.4 Anonymous access"
eq "system:anonymous can NOT list pods" "no" k auth can-i list pods --as=system:anonymous
check "anonymous request is forbidden" bash -c "srv=\$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}'); [[ \$(curl -sk -o /dev/null -w '%{http_code}' \$srv/api/v1/namespaces/default/pods) =~ ^40[13]\$ ]]"

section "2.5 Long-lived tokens"
check "/tmp/legacy-tokens.txt lists tools/legacy-ci-token" grep -q 'tools/legacy-ci-token' /tmp/legacy-tokens.txt
check "No SA token secrets outside kube-system" bash -c \
  "[[ \$(kubectl get secrets -A --field-selector type=kubernetes.io/service-account-token -o json | jq '[.items[] | select(.metadata.namespace!=\"kube-system\")] | length') -eq 0 ]]"

section "2.6 Kubelet API"
check "kubelet anonymous auth disabled" bash -c "docker exec cks-worker sed -n '/^authentication:/,/^authorization:/p' /var/lib/kubelet/config.yaml | grep -A1 anonymous | grep -q 'enabled: false'"
check "kubelet authorization mode Webhook" docker exec cks-worker grep -q 'mode: Webhook' /var/lib/kubelet/config.yaml
eq "cks-worker Ready" "True" k get node cks-worker -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}'
check "anonymous request to :10250/pods is Unauthorized" bash -c "ip=\$(kubectl get node cks-worker -o jsonpath='{.status.addresses[?(@.type==\"InternalIP\")].address}'); [[ \$(docker exec cks-control-plane curl -sk -o /dev/null -w '%{http_code}' https://\$ip:10250/pods) == 401 ]]"

section "2.7 API server"
val() { grep -E "^$1=" /tmp/apiserver.txt | head -1 | cut -d= -f2- | tr -d ' '; }
check "authorization_mode" bash -c "$(declare -f val); [[ \$(val authorization_mode) == Node,RBAC ]]"
check "node_restriction" bash -c "$(declare -f val); [[ \$(val node_restriction) == yes ]]"
check "insecure_port" bash -c "$(declare -f val); [[ \$(val insecure_port) == no ]]"
check "profiling" bash -c "$(declare -f val); want=\$(docker exec cks-control-plane grep -oE -- '--profiling=[a-z]+' /etc/kubernetes/manifests/kube-apiserver.yaml | cut -d= -f2); [[ \$(val profiling) == \${want:-default} ]]"

summary
