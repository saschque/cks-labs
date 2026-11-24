#!/usr/bin/env bash
# Scoring for CKS mock exam 3
source "$(dirname "$0")/../../setup/exam-lib.sh"
CP=cks-control-plane
APISERVER=/etc/kubernetes/manifests/kube-apiserver.yaml

t1()  { k -n m3-shop get netpol api-from-frontend -o json | jq -e '.spec.podSelector.matchLabels.app == "api" and
          .spec.ingress[0].from[0].namespaceSelector.matchLabels.team == "frontend" and .spec.ingress[0].ports[0].port == 80' &&
        k -n m3-frontend exec client -- wget -qO- -T 3 api.m3-shop >/dev/null &&
        ! k -n m3-other exec client -- wget -qO- -T 3 api.m3-shop >/dev/null; }
t2()  { openssl x509 -in /tmp/m3-shop.crt -noout -subject -ext subjectAltName 2>/dev/null | grep -q shop.m3.lab &&
        is kubernetes.io/tls "$(jp -n m3-shop get secret shop-tls -o jsonpath='{.type}')" &&
        is shop-tls "$(jp -n m3-shop get ingress shop -o jsonpath='{.spec.tls[0].secretName}')" &&
        is api "$(jp -n m3-shop get ingress shop -o jsonpath='{.spec.rules[0].http.paths[0].backend.service.name}')"; }
t3()  { for f in profiling=false audit-log-maxage=30 audit-log-maxbackup=10 audit-log-maxsize=100; do
          docker exec $CP grep -q -- "--$f\$" $APISERVER || return 1; done; k get --raw /readyz | grep -q ok; }
t4()  { is yes "$(k auth can-i watch nodes --as=x --as-group=m3-ops)" && is no "$(k auth can-i delete nodes --as=x --as-group=m3-ops)" &&
        is no "$(k auth can-i list pods -A --as=x --as-group=m3-ops)" && is m3-node-reader "$(jp get clusterrolebinding m3-node-reader -o jsonpath='{.roleRef.name}')"; }
t5()  { is no "$(k auth can-i create rolebindings -n m3-shop --as=m3-intern)" && is no "$(k auth can-i update roles -n m3-shop --as=m3-intern)" &&
        is yes "$(k auth can-i get pods -n m3-shop --as=m3-intern)" && is yes "$(k auth can-i get pods --subresource=log -n m3-shop --as=m3-intern)"; }
t6()  { k -n m3-shop get sa api && is api "$(jp -n m3-shop get deploy api -o jsonpath='{.spec.template.spec.serviceAccountName}')" &&
        POD=$(jp -n m3-shop get pod -l app=api -o jsonpath='{.items[0].metadata.name}') &&
        ! k -n m3-shop get pod "$POD" -o json | jq -e '.spec.volumes[]? | select(.name|startswith("kube-api-access"))'; }
t7()  { is profiles/audit.json "$(k -n m3-sys get pod logged -o json | jq -r '.spec.securityContext.seccompProfile.localhostProfile // .spec.containers[0].securityContext.seccompProfile.localhostProfile')" &&
        is Running "$(jp -n m3-sys get pod logged -o jsonpath='{.status.phase}')"; }
t8()  { grep -qx ipc-share /tmp/m3-hostns.txt && grep -qx net-probe /tmp/m3-hostns.txt && ! grep -qx plain /tmp/m3-hostns.txt &&
        ! k -n m3-sys get pod ipc-share && ! k -n m3-sys get pod net-probe && k -n m3-sys get pod plain; }
t9()  { is baseline "$(jp get ns m3-batch -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')" &&
        is restricted "$(jp get ns m3-batch -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/warn}')" &&
        k -n m3-batch get deploy job-runner -o json | jq -e '[.spec.template.spec.volumes[] | select(.hostPath)] | length == 0' &&
        is 1 "$(jp -n m3-batch get deploy job-runner -o jsonpath='{.status.readyReplicas}')"; }
t10() { is enabled "$(jp get ns m3-mesh -o jsonpath='{.metadata.labels.istio-injection}')" &&
        is STRICT "$(jp -n m3-mesh get peerauthentication default -o jsonpath='{.spec.mtls.mode}')"; }
t11() { is gvisor "$(jp get node cks-worker2 -o jsonpath='{.metadata.labels.sandbox}')" &&
        is gvisor "$(jp get runtimeclass m3-gvisor -o jsonpath='{.scheduling.nodeSelector.sandbox}')" &&
        is runsc "$(jp get runtimeclass m3-gvisor -o jsonpath='{.handler}')" &&
        is m3-gvisor "$(jp -n m3-other get pod sandboxed -o jsonpath='{.spec.runtimeClassName}')" &&
        is gvisor "$(jp -n m3-other get pod sandboxed -o jsonpath='{.spec.nodeSelector.sandbox}')"; }
t12() { grep -qx registry.k8s.io/pause:3.10 /tmp/m3-safe.txt && ! grep -qx nginx:1.19 /tmp/m3-safe.txt && ! grep -qx python:3.7 /tmp/m3-safe.txt; }
t13() { k get validatingadmissionpolicy m3-digest && is required "$(jp get ns m3-shop -o jsonpath='{.metadata.labels.m3-digest}')" &&
        ! k -n m3-shop run v1 --image=nginx:1.27-alpine --dry-run=server &&
        jp -n m3-shop get deploy api -o jsonpath='{.spec.template.spec.containers[0].image}' | grep -q '@sha256:' &&
        is 1 "$(jp -n m3-shop get deploy api -o jsonpath='{.status.readyReplicas}')"; }
t14() { python3 - <<'PY'
import yaml, sys
d = yaml.safe_load(open("/tmp/m3-deploy.yaml")); s = d["spec"]["template"]["spec"]; c = s["containers"][0]
sc = c.get("securityContext", {}); psc = s.get("securityContext", {})
assert c["image"].startswith("nginxinc/nginx-unprivileged") and not c["image"].endswith(":latest") and ":" in c["image"].split("/")[-1]
assert not sc.get("privileged", False)
assert sc.get("runAsNonRoot", psc.get("runAsNonRoot")) is True
assert sc.get("readOnlyRootFilesystem") is True
PY
}
t15() { k -n falco get cm -o yaml | grep -q 'json_output: true' && grep -qE '^auditor-' /tmp/m3-falco.txt; }
t16() { grep -q 'system:serviceaccount:m3-runtime:debugger' /tmp/m3-exec-user.txt && grep -q '/vault/root-token' /tmp/m3-exec-file.txt &&
        is no "$(k auth can-i create pods --subresource=exec -n m3-runtime --as=system:serviceaccount:m3-runtime:debugger)"; }
t17() { grep -qx toolbox /tmp/m3-mutable.txt && grep -qx auditor /tmp/m3-mutable.txt && ! grep -qx static-site /tmp/m3-mutable.txt &&
        ! k -n m3-runtime get deploy toolbox; }

run_exam "6:Namespace NetworkPolicy" "4:TLS" "5:API server CIS" "5:Node read access" "5:RBAC escalation" \
  "5:Dedicated ServiceAccount" "5:Seccomp audit" "5:Host namespaces" "7:Pod Security baseline" "6:mTLS" \
  "7:RuntimeClass scheduling" "6:Scan image list" "7:Images by digest" "7:KubeLinter" "7:Falco JSON" "7:Exec audit" "6:Immutability"
