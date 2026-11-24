#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }

section "1.1 Default deny"
for np in default-deny allow-dns; do check "NetworkPolicy $np" k -n team-a get netpol $np; done
check "client reaches web" bash -c "kubectl -n team-a exec client -- wget -qO- -T 5 \$(kubectl -n team-a get pod web -o jsonpath='{.status.podIP}')"
check "client can NOT reach the API server" bash -c "! kubectl -n team-a exec client -- nc -z -w 3 kubernetes.default.svc 443"

section "1.2 Metadata endpoint"
eq "deny-metadata excludes 169.254.169.254/32" "169.254.169.254/32" \
  k -n team-a get netpol deny-metadata -o jsonpath='{.spec.egress[0].to[0].ipBlock.except[0]}'

section "1.3 kube-bench"
check "/tmp/kube-bench-fails.txt exists" test -s /tmp/kube-bench-fails.txt
for c in kube-apiserver kube-controller-manager kube-scheduler; do
  check "$c runs with --profiling=false" docker exec cks-control-plane grep -q -- '--profiling=false' /etc/kubernetes/manifests/$c.yaml
done

section "1.4 Ingress TLS"
eq "Ingress uses secure-web-tls" "secure-web-tls" k -n web get ingress secure-web -o jsonpath='{.spec.tls[0].secretName}'
check "HTTPS presents CN=secure.cks.lab" bash -c \
  "echo | openssl s_client -connect 127.0.0.1:30443 -servername secure.cks.lab 2>/dev/null | openssl x509 -noout -subject | grep -q secure.cks.lab"

section "1.5 Binaries"
check "/tmp/tampered.txt = kubelet" grep -qx kubelet /tmp/tampered.txt
check "tampered binary deleted" bash -c "! test -e /tmp/cks-binaries/kubelet"

section "1.6 Sensitive endpoints"
eq "admin-ui is ClusterIP" "ClusterIP" k -n admin-tools get svc admin-ui -o jsonpath='{.spec.type}'
check "operator reaches admin-ui" kubectl -n ops exec operator -- wget -qO- -T 5 admin-ui.admin-tools
check "other pods are blocked" bash -c "! kubectl run v16 --rm -i --image=busybox:1.36 --restart=Never -- wget -qO- -T 5 admin-ui.admin-tools"

summary
