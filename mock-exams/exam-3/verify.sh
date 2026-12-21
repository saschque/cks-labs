#!/usr/bin/env bash
# Scoring for CKS mock exam 3 (partial credit per sub-check, see part() in setup/exam-lib.sh)
source "$(dirname "$0")/../../setup/exam-lib.sh"
CP=cks-control-plane
APISERVER=/etc/kubernetes/manifests/kube-apiserver.yaml

# ---------- 1 Namespace-based NetworkPolicy (6) ----------
front_ok() { k -n m3-frontend exec client -- wget -qO- -T 3 api.m3-shop; }
t1() { part 2 "api-from-frontend: app=api, from team=frontend namespaces, TCP 80" jq -e '.spec.podSelector.matchLabels.app=="api"
      and ([.spec.ingress[]?.from[]?] | length>0 and all(.namespaceSelector.matchLabels.team=="frontend"))
      and ([.spec.ingress[]?.ports[]?] | length>0 and all(.port==80 and (.protocol // "TCP")=="TCP"))' <<<"$(k -n m3-shop get netpol api-from-frontend -o json)"
  part 2 "frontend namespace reaches api" front_ok
  part 2 "other namespaces blocked" bash -c "$(declare -f k front_ok); front_ok >/dev/null && ! kubectl -n m3-other exec client -- wget -qO- -T 3 api.m3-shop >/dev/null 2>&1"; }

# ---------- 2 TLS (4) ----------
t2() { part 1 "certificate for shop.m3.lab in /tmp/m3-shop.crt" bash -c "openssl x509 -in /tmp/m3-shop.crt -noout -subject -ext subjectAltName 2>/dev/null | grep -q shop.m3.lab && test -s /tmp/m3-shop.key"
  part 1 "TLS secret shop-tls" is kubernetes.io/tls "$(jp -n m3-shop get secret shop-tls -o jsonpath='{.type}')"
  part 2 "Ingress shop: shop.m3.lab with shop-tls → api:80" jq -e '(.spec.tls | any(.secretName=="shop-tls")) and (.spec.rules | any(.host=="shop.m3.lab" and (.http.paths | any(.backend.service.name=="api" and .backend.service.port.number==80))))' <<<"$(k -n m3-shop get ingress shop -o json)"; }

# ---------- 3 API server CIS settings (5) ----------
flag() { docker exec $CP grep -q -- "--$1\$" $APISERVER; }
t3() { part 1 "--profiling=false" flag profiling=false
  part 2 "audit log maxage 30 / maxbackup 10 / maxsize 100" bash -c "$(declare -f flag); CP=$CP APISERVER=$APISERVER; flag audit-log-maxage=30 && flag audit-log-maxbackup=10 && flag audit-log-maxsize=100"
  part 2 "API server healthy" bash -c "kubectl get --raw /readyz | grep -q ok"; }

# ---------- 4 Node read access (5) ----------
ops() { is "$1" "$(k auth can-i "$2" "$3" --as=x --as-group=m3-ops)"; }
nodes_ok() { ops yes get nodes && ops yes list nodes && ops yes watch nodes; }
t4() { part 1 "ClusterRole + ClusterRoleBinding m3-node-reader" bash -c "[[ \$(kubectl get clusterrolebinding m3-node-reader -o json | jq -r '.roleRef.name + \"/\" + ([.subjects[]? | select(.kind==\"Group\") | .name] | join(\",\"))') == m3-node-reader/m3-ops ]]"
  part 2 "m3-ops can get/list/watch nodes" nodes_ok
  part 2 "nothing else" bash -c "$(declare -f k is ops nodes_ok); nodes_ok && ops no delete nodes && ops no list pods"; }

# ---------- 5 Privilege escalation via RBAC (5) ----------
intern() { is "$1" "$(k auth can-i "$2" "$3" -n m3-shop --as=m3-intern ${4:+--subresource=$4})"; }
reads() { intern yes get pods && intern yes get pods log; }
t5() { part 2 "read access to pods and logs kept" reads
  part 3 "no Role/RoleBinding management" bash -c "$(declare -f k is intern reads); reads && intern no create rolebindings && intern no update roles && intern no create roles && intern no escalate roles && intern no bind roles"; }

# ---------- 6 Dedicated ServiceAccount (5) ----------
t6() { part 1 "ServiceAccount api" k -n m3-shop get sa api
  part 2 "Deployment api uses it" is api "$(jp -n m3-shop get deploy api -o jsonpath='{.spec.template.spec.serviceAccountName}')"
  part 2 "no token mounted in the pods" bash -c "p=\$(kubectl -n m3-shop get pod -l app=api -o json); [[ \$(jq '.items | length' <<<\"\$p\") -gt 0 ]] && jq -e '[.items[] | select(.metadata.deletionTimestamp==null) | .spec.volumes[]? | select(.name|startswith(\"kube-api-access\"))] | length==0' <<<\"\$p\""; }

# ---------- 7 Seccomp audit profile (5) ----------
t7() { part 3 "logged uses Localhost profiles/audit.json" is Localhost/profiles/audit.json "$(k -n m3-sys get pod logged -o json | jq -r '(.spec.containers[0].securityContext.seccompProfile // .spec.securityContext.seccompProfile) | "\(.type)/\(.localhostProfile)"')"
  part 2 "logged running" is Running "$(jp -n m3-sys get pod logged -o jsonpath='{.status.phase}')"; }

# ---------- 8 Host namespaces (5) ----------
t8() { part 2 "names in /tmp/m3-hostns.txt" bash -c "grep -qx ipc-share /tmp/m3-hostns.txt && grep -qx net-probe /tmp/m3-hostns.txt && ! grep -qx plain /tmp/m3-hostns.txt"
  part 2 "ipc-share and net-probe deleted" bash -c "! kubectl -n m3-sys get pod ipc-share >/dev/null 2>&1 && ! kubectl -n m3-sys get pod net-probe >/dev/null 2>&1"
  part 1 "plain kept" bash -c "! kubectl -n m3-sys get pod net-probe >/dev/null 2>&1 && kubectl -n m3-sys get pod plain >/dev/null"; }

# ---------- 9 Pod Security baseline (7) ----------
t9() { part 2 "enforce baseline" is baseline "$(jp get ns m3-batch -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')"
  part 1 "warn restricted" is restricted "$(jp get ns m3-batch -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/warn}')"
  part 2 "hostPath replaced by emptyDir" jq -e '[.spec.template.spec.volumes[]? | select(.hostPath)] | length == 0 and ([.spec.template.spec.volumes[]? | select(.emptyDir)] | length > 0)' <<<"$(k -n m3-batch get deploy job-runner -o json)"
  part 2 "job-runner: 1 ready replica" is 1 "$(jp -n m3-batch get deploy job-runner -o jsonpath='{.status.readyReplicas}')"; }

# ---------- 10 mTLS (6) ----------
t10() { part 3 "m3-mesh with sidecar injection" bash -c "[[ \$(kubectl get ns m3-mesh -o jsonpath='{.metadata.labels.istio-injection}') == enabled || -n \$(kubectl get ns m3-mesh -o jsonpath='{.metadata.labels.istio\.io/rev}') ]]"
  part 3 "PeerAuthentication default: STRICT" is STRICT "$(jp -n m3-mesh get peerauthentication default -o jsonpath='{.spec.mtls.mode}')"; }

# ---------- 11 Sandboxed runtime scheduling (7) ----------
t11() { part 1 "cks-worker2 labelled sandbox=gvisor" is gvisor "$(jp get node cks-worker2 -o jsonpath='{.metadata.labels.sandbox}')"
  part 3 "RuntimeClass m3-gvisor: runsc + scheduling nodeSelector" is runsc/gvisor "$(jp get runtimeclass m3-gvisor -o jsonpath='{.handler}/{.scheduling.nodeSelector.sandbox}')"
  part 3 "pod sandboxed uses it" is m3-gvisor/gvisor "$(jp -n m3-other get pod sandboxed -o jsonpath='{.spec.runtimeClassName}/{.spec.nodeSelector.sandbox}')"; }

# ---------- 12 Scan an image list (6) ----------
t12() { part 3 "safe image listed" grep -qx registry.k8s.io/pause:3.10 /tmp/m3-safe.txt
  part 3 "vulnerable images not listed" bash -c "grep -qx registry.k8s.io/pause:3.10 /tmp/m3-safe.txt && ! grep -qx nginx:1.19 /tmp/m3-safe.txt && ! grep -qx python:3.7 /tmp/m3-safe.txt"; }

# ---------- 13 Images by digest (7) ----------
api_ok() { [[ $(kubectl -n m3-shop get deploy api -o jsonpath='{.spec.template.spec.containers[0].image}') == *@sha256:* && $(kubectl -n m3-shop get deploy api -o jsonpath='{.status.readyReplicas}') == 1 ]]; }
t13() { part 2 "policy m3-digest, binding, m3-shop labelled" bash -c "kubectl get validatingadmissionpolicy m3-digest >/dev/null && [[ -n \$(kubectl get validatingadmissionpolicybinding -o json | jq -r '.items[] | select(.spec.policyName==\"m3-digest\") | .metadata.name') ]] && [[ \$(kubectl get ns m3-shop -o jsonpath='{.metadata.labels.m3-digest}') == required ]]"
  part 2 "api pinned by digest and ready" api_ok
  part 3 "image by tag rejected by m3-digest" bash -c "$(declare -f api_ok); api_ok && kubectl -n m3-shop run v1 --image=nginx:1.27-alpine --dry-run=server 2>&1 | grep -q m3-digest"; }

# ---------- 14 KubeLinter (7) ----------
lint() { python3 - "$1" <<'PY'
import yaml, sys
d = yaml.safe_load(open("/tmp/m3-deploy.yaml")); s = d["spec"]["template"]["spec"]; c = s["containers"][0]
sc = c.get("securityContext", {}); psc = s.get("securityContext", {})
check = sys.argv[1]
ok = {"latest": c["image"].startswith("nginxinc/nginx-unprivileged") and not c["image"].endswith(":latest") and ":" in c["image"].split("/")[-1],
      "priv": not sc.get("privileged", False),
      "nonroot": sc.get("runAsNonRoot", psc.get("runAsNonRoot")) is True,
      "rofs": sc.get("readOnlyRootFilesystem") is True}[check]
sys.exit(0 if ok else 1)
PY
}
t14() { part 2 "latest-tag (repository kept)" lint latest
  part 2 "privileged-container" lint priv
  part 2 "run-as-non-root" lint nonroot
  part 1 "no-read-only-root-fs" lint rofs; }

# ---------- 15 Falco output (7) ----------
t15() { part 3 "Falco logs JSON" bash -c "kubectl -n falco get cm -o yaml | grep -qE 'json_output: *true'"
  part 4 "pod name in /tmp/m3-falco.txt" grep -qE '^auditor-' /tmp/m3-falco.txt; }

# ---------- 16 Who exec'd into the vault? (7) ----------
t16() { part 2 "identity in /tmp/m3-exec-user.txt" grep -q 'system:serviceaccount:m3-runtime:debugger' /tmp/m3-exec-user.txt
  part 2 "file in /tmp/m3-exec-file.txt" grep -q '/vault/root-token' /tmp/m3-exec-file.txt
  part 3 "debugger can no longer exec" is no "$(k auth can-i create pods --subresource=exec -n m3-runtime --as=system:serviceaccount:m3-runtime:debugger)"; }

# ---------- 17 Immutability (6) ----------
t17() { part 3 "mutable Deployments in /tmp/m3-mutable.txt" bash -c "grep -qx toolbox /tmp/m3-mutable.txt && grep -qx auditor /tmp/m3-mutable.txt && ! grep -qx static-site /tmp/m3-mutable.txt"
  part 3 "privileged toolbox deleted, the others kept" bash -c "! kubectl -n m3-runtime get deploy toolbox >/dev/null 2>&1 && kubectl -n m3-runtime get deploy auditor static-site >/dev/null"; }

run_exam "6:Namespace NetworkPolicy" "4:TLS" "5:API server CIS" "5:Node read access" "5:RBAC escalation" \
  "5:Dedicated ServiceAccount" "5:Seccomp audit" "5:Host namespaces" "7:Pod Security baseline" "6:mTLS" \
  "7:RuntimeClass scheduling" "6:Scan image list" "7:Images by digest" "7:KubeLinter" "7:Falco JSON" "7:Exec audit" "6:Immutability"
