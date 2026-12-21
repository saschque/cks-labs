#!/usr/bin/env bash
# Scoring for CKS mock exam 2 (partial credit per sub-check, see part() in setup/exam-lib.sh)
source "$(dirname "$0")/../../setup/exam-lib.sh"
CP=cks-control-plane
E="kubectl -n kube-system exec etcd-$CP --"
CERTS="--cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key"

# ---------- 1 Egress NetworkPolicy (6) ----------
t1() { part 3 "m2-no-metadata: app=crawler, Egress, all except 169.254.169.254" jq -e '.spec.podSelector.matchLabels.app=="crawler" and (.spec.policyTypes | index("Egress"))
      and any(.spec.egress[]?.to[]?; (.ipBlock.cidr=="0.0.0.0/0") and (.ipBlock.except // [] | index("169.254.169.254/32")))' <<<"$(k -n m2-crawl get netpol m2-no-metadata -o json)"
  part 2 "crawler: DNS and other egress still work" k -n m2-crawl exec crawler -- nslookup kubernetes.default
  part 1 "other pods not selected" bash -c "kubectl -n m2-crawl get netpol -o json | jq -e '[.items[] | select(.spec.policyTypes // [] | index(\"Egress\")) | .spec.podSelector.matchLabels.app] | all(. == \"crawler\")'"; }

# ---------- 2 Verify binaries (4) ----------
t2() { part 2 "tampered binary deleted, the others kept" bash -c "[[ ! -e /tmp/m2-bin/kube-proxy && -e /tmp/m2-bin/kubectl && -e /tmp/m2-bin/kubelet && -e /tmp/m2-bin/kubeadm ]]"
  part 2 "name in /tmp/m2-tampered.txt" grep -qx kube-proxy /tmp/m2-tampered.txt; }

# ---------- 3 Exposed service (5) ----------
t3() { part 3 "dashboard is ClusterIP" is ClusterIP "$(jp -n m2-admin get svc dashboard -o jsonpath='{.spec.type}')"
  part 1 "port 80 kept" is 80 "$(jp -n m2-admin get svc dashboard -o jsonpath='{.spec.ports[0].port}')"
  part 1 "node port 30777 closed" bash -c "[[ \$(kubectl -n m2-admin get svc dashboard -o jsonpath='{.spec.type}') == ClusterIP ]] && ! docker exec $CP curl -s -m 3 localhost:30777 >/dev/null"; }

# ---------- 4 Kubelet (6) ----------
KCFG() { docker exec cks-worker2 cat /var/lib/kubelet/config.yaml; }
t4() { part 2 "anonymous authentication disabled" bash -c "$(declare -f KCFG); KCFG | python3 -c 'import sys,yaml; c=yaml.safe_load(sys.stdin); sys.exit(0 if c[\"authentication\"][\"anonymous\"][\"enabled\"] is False else 1)'"
  part 2 "authorization mode Webhook" bash -c "$(declare -f KCFG); KCFG | python3 -c 'import sys,yaml; c=yaml.safe_load(sys.stdin); sys.exit(0 if c[\"authorization\"][\"mode\"]==\"Webhook\" else 1)'"
  part 2 "cks-worker2 Ready" is True "$(jp get node cks-worker2 -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"; }

# ---------- 5 Excessive permissions (5) ----------
DEP=system:serviceaccount:m2-tools:deployer
t5() { part 2 "no longer cluster-admin" bash -c "! kubectl get clusterrolebinding -o json | jq -e '.items[] | select(.subjects[]? | .kind==\"ServiceAccount\" and .name==\"deployer\" and .namespace==\"m2-tools\") | select(.roleRef.name==\"cluster-admin\")' >/dev/null"
  part 2 "RoleBinding deployer-edit → ClusterRole edit" is ClusterRole/edit "$(jp -n m2-tools get rolebinding deployer-edit -o jsonpath='{.roleRef.kind}/{.roleRef.name}')"
  part 1 "edit in m2-tools only" bash -c "[[ \$(kubectl auth can-i create deploy -n m2-tools --as=$DEP) == yes && \$(kubectl auth can-i create deploy -n default --as=$DEP) == no ]]"; }

# ---------- 6 User certificate (4) ----------
dev_list() { is yes "$(k auth can-i list pods -n m2-tools --as=m2-dev)"; }
t6() { part 1 "CSR m2-dev: client signer, 1 day, approved" jq -e '.spec.signerName=="kubernetes.io/kube-apiserver-client" and .spec.expirationSeconds==86400 and ([.status.conditions[]? | select(.type=="Approved")] | length>0)' <<<"$(k get csr m2-dev -o json)"
  part 1 "certificate in /tmp/m2-dev.crt" bash -c "openssl x509 -in /tmp/m2-dev.crt -noout -subject 2>/dev/null | grep -q m2-dev"
  part 1 "m2-dev can get/list pods in m2-tools" bash -c "$(declare -f k is dev_list); dev_list && [[ \$(kubectl auth can-i get pods -n m2-tools --as=m2-dev) == yes ]]"
  part 1 "nothing more" bash -c "$(declare -f k is dev_list); dev_list && [[ \$(kubectl auth can-i delete pods -n m2-tools --as=m2-dev) == no ]]"; }

# ---------- 7 Privileged workload (5) ----------
S7() { k -n m2-sys get deploy agent -o json | jq '.spec.template.spec'; }
t7() { part 1 "no hostPID" jq -e '.hostPID != true' <<<"$(S7)"
  part 1 "no hostPath volume" jq -e '[.volumes[]? | select(.hostPath)] | length == 0' <<<"$(S7)"
  part 1 "not privileged, all capabilities dropped" jq -e '.containers | all(.securityContext.privileged != true and (.securityContext.capabilities.drop // [] | index("ALL")))' <<<"$(S7)"
  part 2 "agent still running" is 1 "$(jp -n m2-sys get deploy agent -o jsonpath='{.status.readyReplicas}')"; }

# ---------- 8 Seccomp localhost profile (5) ----------
t8() { part 2 "no-chmod uses profiles/deny-chmod.json" is Localhost/profiles/deny-chmod.json "$(k -n m2-sys get pod no-chmod -o json | jq -r '(.spec.containers[0].securityContext.seccompProfile // .spec.securityContext.seccompProfile) | "\(.type)/\(.localhostProfile)"')"
  part 3 "chmod fails, the container runs" bash -c "[[ \$(kubectl -n m2-sys get pod no-chmod -o jsonpath='{.status.phase}') == Running ]] && ! kubectl -n m2-sys exec no-chmod -- chmod 777 /tmp 2>/dev/null"; }

# ---------- 9 Encryption at rest (8) ----------
t9() { part 2 "EncryptionConfiguration with aesgcm for secrets" bash -c "docker exec $CP cat /etc/kubernetes/enc/m2.yaml | python3 -c 'import sys,yaml; c=yaml.safe_load(sys.stdin); r=[x for x in c[\"resources\"] if \"secrets\" in x[\"resources\"]][0]; sys.exit(0 if \"aesgcm\" in r[\"providers\"][0] else 1)'"
  part 2 "API server uses it" docker exec $CP grep -q -- '--encryption-provider-config=/etc/kubernetes/enc/m2.yaml' /etc/kubernetes/manifests/kube-apiserver.yaml
  part 4 "db-pass stored encrypted in etcd" bash -c "$E etcdctl $CERTS get /registry/secrets/m2-app/db-pass 2>/dev/null | grep -q 'k8s:enc:aesgcm:v1:'"; }

# ---------- 10 Multi-tenancy (6) ----------
t10() { part 2 "PSA baseline enforced" is baseline "$(jp get ns m2-tenant -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')"
  part 2 "quota tenant-quota: 10 pods" is 10 "$(jp -n m2-tenant get quota tenant-quota -o jsonpath='{.spec.hard.pods}')"
  part 2 "same-ns: ingress only from the same namespace" jq -e '.spec.podSelector == {} and (.spec.policyTypes // ["Ingress"] | index("Ingress")) and ([.spec.ingress[]?.from[]?] | length>0 and all(.podSelector == {} and .namespaceSelector == null))' <<<"$(k -n m2-tenant get netpol same-ns -o json)"; }

# ---------- 11 Harden a pod (6) ----------
W() { k -n m2-app get pod worker -o json; }
t11() { part 2 "runs as 1000/3000, runAsNonRoot" jq -e '.spec as $s | $s.containers[0].securityContext as $c | (($c.runAsUser // $s.securityContext.runAsUser) == 1000) and (($c.runAsGroup // $s.securityContext.runAsGroup) == 3000) and (($c.runAsNonRoot // $s.securityContext.runAsNonRoot) == true)' <<<"$(W)"
  part 1 "no ServiceAccount token" jq -e '.spec.automountServiceAccountToken == false' <<<"$(W)"
  part 1 "all capabilities dropped" jq -e '.spec.containers | all(.securityContext.capabilities.drop // [] | index("ALL"))' <<<"$(W)"
  part 2 "worker running" is Running "$(jp -n m2-app get pod worker -o jsonpath='{.status.phase}')"; }

# ---------- 12 kubesec (6) ----------
t12() { part 2 "score in /tmp/m2-kubesec.txt" grep -qE '^-?[0-9]+$' /tmp/m2-kubesec.txt
  part 4 "scanner fixed and created (no hostNetwork, privileged, SYS_ADMIN)" bash -c "kubectl -n m2-supply get pod scanner -o json | jq -e '(.spec.hostNetwork != true) and (.spec.containers[0].securityContext.privileged != true) and ((.spec.containers[0].securityContext.capabilities.add // []) | index(\"SYS_ADMIN\") | not)'"; }

# ---------- 13 Allowed registries (8) ----------
dry13() { kubectl -n m2-prod run "$1" --image="$2" --dry-run=server -o name ${3:+--overrides="$3"} 2>&1; }
allowed13() { dry13 v2 registry.k8s.io/pause:3.10 | grep -q '^pod/'; }
t13() { part 2 "policy m2-registries, binding, m2-prod labelled" bash -c "kubectl get validatingadmissionpolicy m2-registries >/dev/null && [[ -n \$(kubectl get validatingadmissionpolicybinding -o json | jq -r '.items[] | select(.spec.policyName==\"m2-registries\") | .metadata.name') ]] && [[ \$(kubectl get ns m2-prod -o jsonpath='{.metadata.labels.m2-registry}') == strict ]]"
  part 2 "registry.k8s.io and quay.io allowed" bash -c "$(declare -f dry13 allowed13); allowed13 && dry13 v4 quay.io/prometheus/busybox:latest | grep -q '^pod/'"
  part 2 "other registries rejected by m2-registries" bash -c "$(declare -f dry13 allowed13); allowed13 && dry13 v1 nginx:1.27 | grep -q m2-registries"
  part 2 "init containers checked too" bash -c "$(declare -f dry13 allowed13); allowed13 && dry13 v3 registry.k8s.io/pause:3.10 '{\"spec\":{\"initContainers\":[{\"name\":\"i\",\"image\":\"busybox:1.36\"}]}}' | grep -q m2-registries"; }

# ---------- 14 SBOM (6) ----------
t14() { part 3 "SPDX JSON SBOM for alpine:3.20" bash -c "jq -e '.spdxVersion and ([.packages[]?.name] | index(\"busybox\"))' /tmp/m2-alpine.spdx.json"
  part 3 "busybox version from the SBOM" bash -c "v=\$(jq -r '[.packages[] | select(.name==\"busybox\")][0].versionInfo' /tmp/m2-alpine.spdx.json); [[ -n \$v && \$(tr -d '[:space:]' < /tmp/m2-busybox-version.txt) == \"\$v\" ]]"; }

# ---------- 15 Falco rule (7) ----------
RULES() { k -n falco get cm -o yaml; }
t15() { part 3 "rule 'M2 netcat in container'" bash -c "$(declare -f k RULES); RULES | grep -q 'M2 netcat in container'"
  part 2 "condition: nc/ncat started in a container, priority CRITICAL" bash -c "$(declare -f k RULES); RULES | grep -A12 'M2 netcat in container' | grep -qE 'priority: *CRITICAL' && RULES | grep -A12 'M2 netcat in container' | grep -q 'ncat' && RULES | grep -A12 'M2 netcat in container' | grep -qE 'container'"
  part 2 "output format" bash -c "$(declare -f k RULES); RULES | grep -A12 'M2 netcat in container' | grep -qF '%evt.time %k8s.ns.name %k8s.pod.name %proc.cmdline'"; }

# ---------- 16 Audit investigation (7) ----------
t16() { part 2 "identity in /tmp/m2-intruder.txt" grep -q 'system:serviceaccount:m2-tools:ghost' /tmp/m2-intruder.txt
  part 2 "ConfigMap name in /tmp/m2-configmap.txt" bash -c "[[ \$(tr -d '[:space:]' < /tmp/m2-configmap.txt) == exfil ]]"
  part 2 "ConfigMap exfil deleted" bash -c "! kubectl -n m2-tools get cm exfil >/dev/null 2>&1"
  part 1 "RoleBinding of ghost removed" bash -c "! kubectl -n m2-tools get rolebinding ghost >/dev/null 2>&1"; }

# ---------- 17 Miner (6) ----------
t17() { part 3 "<pod>,<process> in /tmp/m2-miner.txt" grep -qE '^metrics-[a-z0-9-]+,kdevtmpfsi$' /tmp/m2-miner.txt
  part 2 "metrics scaled to 0" is 0 "$(jp -n m2-runtime get deploy metrics -o jsonpath='{.spec.replicas}')"
  part 1 "exporter untouched" bash -c "[[ \$(kubectl -n m2-runtime get deploy metrics -o jsonpath='{.spec.replicas}') == 0 && \$(kubectl -n m2-runtime get deploy exporter -o jsonpath='{.spec.replicas}') == 1 ]]"; }

run_exam "6:Egress NetworkPolicy" "4:Verify binaries" "5:Exposed service" "6:Kubelet" "5:Excessive permissions" \
  "4:User certificate" "5:Privileged workload" "5:Seccomp localhost" "8:Encryption at rest" "6:Multi-tenancy" \
  "6:Harden a pod" "6:kubesec" "8:Allowed registries" "6:SBOM" "7:Falco rule" "7:Audit investigation" "6:Miner"
