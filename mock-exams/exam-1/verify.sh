#!/usr/bin/env bash
# Scoring for CKS mock exam 1 (partial credit per sub-check, see part() in setup/exam-lib.sh)
source "$(dirname "$0")/../../setup/exam-lib.sh"
CP=cks-control-plane
SA=system:serviceaccount:m1-ci:m1-ci

# ---------- 1 NetworkPolicies (7) ----------
backend_ok() { k -n m1-web exec backend -- wget -qO- -T 3 db; }
t1() { part 2 "default-deny: all pods, Ingress, no rules" jq -e '(.spec.podSelector == {}) and (.spec.policyTypes | index("Ingress")) and ((.spec.ingress // []) | length == 0)' <<<"$(k -n m1-web get netpol default-deny -o json)"
  part 2 "db-access: app=db, only from app=backend on TCP 80" jq -e '.spec.podSelector.matchLabels.app=="db" and ([.spec.ingress[]?.from[]?] | length>0 and all(.podSelector.matchLabels.app=="backend" and .namespaceSelector==null))
      and ([.spec.ingress[]?.ports[]?] | length>0 and all(.port==80 and (.protocol // "TCP")=="TCP"))' <<<"$(k -n m1-web get netpol db-access -o json)"
  part 2 "backend reaches db" backend_ok
  part 1 "frontend cannot reach db" bash -c "$(declare -f k backend_ok); backend_ok >/dev/null && ! kubectl -n m1-web exec frontend -- wget -qO- -T 3 db >/dev/null 2>&1"; }

# ---------- 2 Ingress with TLS (4) ----------
t2() { part 1 "TLS secret m1-tls" is kubernetes.io/tls "$(jp -n m1-web get secret m1-tls -o jsonpath='{.type}')"
  part 1 "Ingress m1-ing: m1.cks.lab with m1-tls → web:80" jq -e '(.spec.tls | any(.secretName=="m1-tls")) and (.spec.rules | any(.host=="m1.cks.lab" and (.http.paths | any(.backend.service.name=="web" and .backend.service.port.number==80))))' <<<"$(k -n m1-web get ingress m1-ing -o json)"
  part 2 "https://m1.cks.lab/ serves the certificate and the app" bash -c "curl -sk -m 5 --resolve m1.cks.lab:30443:127.0.0.1 https://m1.cks.lab:30443/ | grep -qi nginx && echo | openssl s_client -connect 127.0.0.1:30443 -servername m1.cks.lab 2>/dev/null | openssl x509 -noout -fingerprint | grep -qF \"\$(openssl x509 -in /tmp/m1-tls.crt -noout -fingerprint)\""; }

# ---------- 3 CIS benchmark (4) ----------
t3() { part 2 "controller manager: --profiling=false and running" bash -c "docker exec $CP grep -q -- '--profiling=false' /etc/kubernetes/manifests/kube-controller-manager.yaml && [[ \$(kubectl -n kube-system get pod kube-controller-manager-$CP -o jsonpath='{.status.phase}') == Running ]]"
  part 2 "scheduler: --profiling=false and running" bash -c "docker exec $CP grep -q -- '--profiling=false' /etc/kubernetes/manifests/kube-scheduler.yaml && [[ \$(kubectl -n kube-system get pod kube-scheduler-$CP -o jsonpath='{.status.phase}') == Running ]]"; }

# ---------- 4 RBAC (6) ----------
can() { is "$1" "$(k auth can-i "$2" "$3" -n m1-ci --as=$SA)"; }
needed() { can yes get pods && can yes list pods && can yes watch pods && can yes create deployments.apps && can yes update deployments.apps && can yes patch deployments.apps; }
t4() { part 3 "pods get/list/watch, deployments create/update/patch" needed
  part 3 "nothing else (no delete, no secrets)" bash -c "$(declare -f k is can needed); SA=$SA; needed && can no delete deployments.apps && can no delete pods && can no get secrets && can no create pods"; }

# ---------- 5 ServiceAccount tokens (4) ----------
t5() { part 1 "SA m1-ci: automountServiceAccountToken false" is false "$(jp -n m1-ci get sa m1-ci -o jsonpath='{.automountServiceAccountToken}')"
  part 3 "runner (SA m1-ci) has no token mounted" bash -c "[[ \$(kubectl -n m1-ci get pod runner -o jsonpath='{.spec.serviceAccountName}/{.status.phase}') == m1-ci/Running ]] && ! kubectl -n m1-ci exec runner -- ls /var/run/secrets/kubernetes.io/serviceaccount/token >/dev/null 2>&1"; }

# ---------- 6 Anonymous access (5) ----------
t6() { part 3 "binding m1-anon-view removed" bash -c "! kubectl get clusterrolebinding m1-anon-view >/dev/null 2>&1 && [[ \$(kubectl auth can-i list pods -A --as=system:anonymous --as-group=system:unauthenticated) == no ]]"
  part 2 "name in /tmp/m1-anon.txt" grep -qw m1-anon-view /tmp/m1-anon.txt; }

# ---------- 7 Seccomp (5) ----------
t7() { part 2 "RuntimeDefault seccomp profile" is RuntimeDefault "$(k -n m1-web get pod hardened -o json | jq -r '.spec.containers[0].securityContext.seccompProfile.type // .spec.securityContext.seccompProfile.type')"
  part 2 "allowPrivilegeEscalation false" is false "$(jp -n m1-web get pod hardened -o jsonpath='{.spec.containers[0].securityContext.allowPrivilegeEscalation}')"
  part 1 "hardened running (nginx:1.27-alpine)" is nginx:1.27-alpine/Running "$(jp -n m1-web get pod hardened -o jsonpath='{.spec.containers[0].image}/{.status.phase}')"; }

# ---------- 8 Host footprint (5) ----------
t8() { part 2 "workload in /tmp/m1-port.txt" grep -qi 'm1-legacy/daemonset/telemetry' /tmp/m1-port.txt
  part 2 "telemetry removed" bash -c "! kubectl -n m1-legacy get ds telemetry >/dev/null 2>&1"
  part 1 "nothing else touched (node-agent kept)" bash -c "! kubectl -n m1-legacy get ds telemetry >/dev/null 2>&1 && kubectl -n m1-legacy get ds node-agent >/dev/null"; }

# ---------- 9 Pod Security Standards (7) ----------
t9() { part 3 "m1-secure enforces restricted" is restricted "$(jp get ns m1-secure -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')"
  part 4 "app: 1 ready replica" is 1 "$(jp -n m1-secure get deploy app -o jsonpath='{.status.readyReplicas}')"; }

# ---------- 10 Secrets (6) ----------
t10() { part 3 "token available at /etc/api/token" is m1-t0ken-xyz "$(k -n m1-app exec consumer -- cat /etc/api/token)"
  part 1 "mounted read-only" jq -e '.spec.containers | any(.volumeMounts // [] | any((.mountPath=="/etc/api" or .mountPath=="/etc/api/token") and .readOnly==true))' <<<"$(k -n m1-app get pod consumer -o json)"
  part 2 "no secret environment variables" bash -c "kubectl -n m1-app get pod consumer -o json | jq -e '[.spec.containers[] | (.env[]?.valueFrom.secretKeyRef), (.envFrom[]?.secretRef)] | length == 0' && kubectl -n m1-app exec consumer -- cat /etc/api/token >/dev/null"; }

# ---------- 11 RuntimeClass (7) ----------
t11() { part 3 "RuntimeClass m1-sandbox with handler runsc" is runsc "$(jp get runtimeclass m1-sandbox -o jsonpath='{.handler}')"
  part 4 "Deployment isolated uses it" is m1-sandbox/nginx:1.27-alpine "$(jp -n m1-app get deploy isolated -o jsonpath='{.spec.template.spec.runtimeClassName}/{.spec.template.spec.containers[0].image}')"; }

# ---------- 12 Image scanning (7) ----------
t12() { part 4 "vulnerable pod deleted" bash -c "! kubectl -n m1-images get pod legacy-web >/dev/null 2>&1"
  part 3 "the others still running" bash -c "! kubectl -n m1-images get pod legacy-web >/dev/null 2>&1 && kubectl -n m1-images get pod modern-web >/dev/null && kubectl -n m1-images get pod pause >/dev/null"; }

# ---------- 13 Admission policy (7) ----------
dry() { kubectl -n "$1" run "$2" --image="$3" --dry-run=server -o name 2>&1; }
pinned_ok() { dry m1-app v3 nginx:1.27 | grep -q '^pod/'; }
t13() { part 1 "policy, binding and namespace label" bash -c "kubectl get validatingadmissionpolicy m1-no-latest >/dev/null && [[ -n \$(kubectl get validatingadmissionpolicybinding -o json | jq -r '.items[] | select(.spec.policyName==\"m1-no-latest\") | .metadata.name') ]] && [[ \$(kubectl get ns m1-app -o jsonpath='{.metadata.labels.m1-policy}') == enforced ]]"
  part 2 "pinned image allowed" pinned_ok
  # rejections only count when the policy itself rejects
  part 2 ":latest rejected by m1-no-latest" bash -c "$(declare -f dry pinned_ok); pinned_ok && dry m1-app v1 nginx:latest | grep -q m1-no-latest"
  part 1 "image without tag rejected" bash -c "$(declare -f dry pinned_ok); pinned_ok && dry m1-app v2 nginx | grep -q m1-no-latest"
  part 1 "other namespaces unaffected" bash -c "$(declare -f dry pinned_ok); pinned_ok && dry default v4 nginx:latest | grep -q '^pod/'"; }

# ---------- 14 Dockerfile (6) ----------
t14() { part 2 "base image node:22-alpine" grep -qE '^FROM node:22-alpine' /tmp/m1-Dockerfile
  part 2 "secret removed" bash -c "! grep -q NPM_TOKEN /tmp/m1-Dockerfile"
  part 1 "runs as user node" bash -c "[[ \$(grep -E '^USER ' /tmp/m1-Dockerfile | tail -1) == 'USER node' ]]"
  part 1 "rest kept" grep -q 'npm install' /tmp/m1-Dockerfile; }

# ---------- 15 Falco (7) ----------
t15() { part 3 "deployment name in /tmp/m1-falco.txt" bash -c "[[ \$(tr -d '[:space:]' < /tmp/m1-falco.txt) == reporter ]]"
  part 3 "reporter scaled to 0" is 0 "$(jp -n m1-runtime get deploy reporter -o jsonpath='{.spec.replicas}')"
  part 1 "collector untouched" bash -c "[[ \$(kubectl -n m1-runtime get deploy reporter -o jsonpath='{.spec.replicas}') == 0 && \$(kubectl -n m1-runtime get deploy collector -o jsonpath='{.spec.replicas}') == 1 ]]"; }

# ---------- 16 Audit logging (7) ----------
t16() { part 3 "policy file matches the rules" bash -c "docker exec $CP cat /etc/kubernetes/audit/m1-policy.yaml | python3 -c '
import sys, yaml
p = yaml.safe_load(sys.stdin); r = p[\"rules\"]
res = lambda x: [n for g in x.get(\"resources\", []) for n in g.get(\"resources\", [])]
assert \"RequestReceived\" in p.get(\"omitStages\", [])
assert any(x[\"level\"] == \"Metadata\" and {\"secrets\", \"configmaps\"} <= set(res(x)) for x in r) or \\
       all(any(x[\"level\"] == \"Metadata\" and s in res(x) for x in r) for s in (\"secrets\", \"configmaps\"))
assert any(x[\"level\"] == \"Request\" and \"deployments\" in res(x) and \"m1-app\" in x.get(\"namespaces\", []) for x in r)
assert r[-1][\"level\"] == \"None\" '"
  part 2 "API server uses it" docker exec $CP grep -q -- '--audit-policy-file=/etc/kubernetes/audit/m1-policy.yaml' /etc/kubernetes/manifests/kube-apiserver.yaml
  part 2 "API server healthy" bash -c "kubectl get --raw /readyz | grep -q ok"; }

# ---------- 17 Immutability (6) ----------
SC17() { jp -n m1-runtime get deploy frontend -o jsonpath='{.spec.template.spec.containers[0].securityContext}'; }
t17() { part 2 "readOnlyRootFilesystem" jq -e '.readOnlyRootFilesystem==true' <<<"$(SC17)"
  part 1 "allowPrivilegeEscalation false" jq -e '.allowPrivilegeEscalation==false' <<<"$(SC17)"
  part 3 "1 ready replica" is 1 "$(jp -n m1-runtime get deploy frontend -o jsonpath='{.status.readyReplicas}')"; }

run_exam "7:NetworkPolicies" "4:Ingress TLS" "4:CIS profiling" "6:RBAC least privilege" "4:SA token automount" \
  "5:Anonymous access" "5:Seccomp" "5:Host footprint" "7:Pod Security restricted" "6:Secret as file" \
  "7:RuntimeClass" "7:Image scanning" "7:No :latest policy" "6:Dockerfile" "7:Falco" "7:Audit policy" "6:Immutability"
