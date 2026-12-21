#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }

NP() { kubectl -n "$1" get netpol "$2" -o json; }
WEB='kubectl -n team-a exec client -- wget -qO- -T 5 $(kubectl -n team-a get pod web -o jsonpath="{.status.podIP}")'

section "1.1 Default deny"
check "default-deny: all pods, Ingress + Egress, no rules" bash -c "$(declare -f NP); NP team-a default-deny | jq -e '(.spec.podSelector | length)==0 and ((.spec.policyTypes | sort)==[\"Egress\",\"Ingress\"]) and (.spec.ingress // [] | length)==0 and (.spec.egress // [] | length)==0'"
check "allow-dns: only port 53" bash -c "$(declare -f NP); NP team-a allow-dns | jq -e '[.spec.egress[]?] | length>0 and all((.ports // []) | length>0 and all(.port==53))'"
check "client-to-web: egress of client + ingress of web on TCP 80" bash -c "kubectl -n team-a get netpol -o json | jq -e '[.items[].spec] | (any(.podSelector.matchLabels.app==\"client\" and (.egress // [] | any((.to // [] | any(.podSelector.matchLabels.app==\"web\")) and (.ports // [] | any(.port==80)))))) and (any(.podSelector.matchLabels.app==\"web\" and (.ingress // [] | any((.from // [] | any(.podSelector.matchLabels.app==\"client\")) and (.ports // [] | any(.port==80))))))'"
check "client reaches web" bash -c "$WEB"
check "client can NOT reach the API server" bash -c "$WEB >/dev/null && ! kubectl -n team-a exec client -- nc -z -w 3 kubernetes.default.svc 443"

section "1.2 Metadata endpoint"
check "deny-metadata: app=crawler egress to all except 169.254.169.254/32" bash -c "$(declare -f NP); NP team-a deny-metadata | jq -e '.spec.podSelector.matchLabels.app==\"crawler\" and (.spec.policyTypes | index(\"Egress\")) and (.spec.egress // [] | any(.to // [] | any(.ipBlock.cidr==\"0.0.0.0/0\" and (.ipBlock.except // [] | index(\"169.254.169.254/32\")))))'"
check "pod crawler running" bash -c "[[ \$(kubectl -n team-a get pod crawler -o jsonpath='{.status.phase}/{.metadata.labels.app}') == Running/crawler ]]"

section "1.3 kube-bench"
check "/tmp/kube-bench-fails.txt lists check IDs" bash -c "[[ -s /tmp/kube-bench-fails.txt ]] && grep -qE '^\[?[0-9]+\.[0-9]+\.[0-9]+' /tmp/kube-bench-fails.txt"
for c in kube-apiserver kube-controller-manager kube-scheduler; do
  check "$c runs with --profiling=false" docker exec cks-control-plane grep -q -- '--profiling=false' /etc/kubernetes/manifests/$c.yaml
done

section "1.4 Ingress TLS"
check "Ingress secure-web: traefik, TLS secure.cks.lab with secure-web-tls" bash -c "kubectl -n web get ingress secure-web -o json | jq -e '.spec.ingressClassName==\"traefik\" and (.spec.tls | any(.secretName==\"secure-web-tls\" and (.hosts // [] | index(\"secure.cks.lab\"))))'"
check "HTTPS presents the secure.cks.lab certificate" bash -c \
  "echo | openssl s_client -connect 127.0.0.1:30443 -servername secure.cks.lab 2>/dev/null | openssl x509 -noout -subject -ext subjectAltName | grep -q secure.cks.lab"
check "HTTPS serves nginx" bash -c "curl -sk -m 5 --resolve secure.cks.lab:30443:127.0.0.1 https://secure.cks.lab:30443/ | grep -qi nginx"
check "no content over plain HTTP" bash -c "curl -sk -m 5 --resolve secure.cks.lab:30443:127.0.0.1 https://secure.cks.lab:30443/ | grep -qi nginx && ! curl -s -m 5 -H 'Host: secure.cks.lab' localhost:30080/ | grep -qi 'welcome to nginx'"

section "1.5 Binaries"
check "/tmp/tampered.txt = kubelet" bash -c "[[ \$(tr -d '[:space:]' < /tmp/tampered.txt) == kubelet ]]"
check "tampered binary deleted, the others kept" bash -c "! test -e /tmp/cks-binaries/kubelet && test -e /tmp/cks-binaries/kubectl"

section "1.6 Sensitive endpoints"
eq "admin-ui is ClusterIP" "ClusterIP" k -n admin-tools get svc admin-ui -o jsonpath='{.spec.type}'
check "policy: role=operator AND namespace team=ops (one from-entry)" bash -c "kubectl -n admin-tools get netpol -o json | jq -e '[.items[].spec.ingress[]?.from[]?] | length>0 and all(.namespaceSelector.matchLabels.team==\"ops\" and .podSelector.matchLabels.role==\"operator\")'"
check "operator reaches admin-ui" kubectl -n ops exec operator -- wget -qO- -T 5 admin-ui.admin-tools
check "other pods are blocked" bash -c "kubectl -n ops exec operator -- wget -qO- -T 5 admin-ui.admin-tools >/dev/null && ! kubectl run v16 --rm -i --image=busybox:1.36 --restart=Never -- wget -qO- -T 5 admin-ui.admin-tools"

summary
