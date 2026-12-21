#!/usr/bin/env bash
# Scoring for CKS mock exam 4 (partial credit per sub-check, see part() in setup/exam-lib.sh)
source "$(dirname "$0")/../../setup/exam-lib.sh"
CP=cks-control-plane

# ---------- 1 Default deny with DNS (6) ----------
t1() { part 2 "deny-all: all pods, Ingress + Egress, no rules" jq -e '.spec.podSelector == {} and (.spec.policyTypes | index("Ingress")) and (.spec.policyTypes | index("Egress")) and ((.spec.ingress // []) | length == 0) and ((.spec.egress // []) | length == 0)' <<<"$(k -n m4-pay get netpol deny-all -o json)"
  part 2 "allow-dns: egress to kube-dns in kube-system, UDP + TCP 53" jq -e '.spec.podSelector == {} and ([.spec.egress[]?.ports[]? | select(.port==53) | (.protocol // "TCP")] | index("UDP") and index("TCP"))
      and ([.spec.egress[]?.to[]?] | length>0 and all(.podSelector.matchLabels["k8s-app"]=="kube-dns" and (.namespaceSelector.matchLabels["kubernetes.io/metadata.name"]=="kube-system")))' <<<"$(k -n m4-pay get netpol allow-dns -o json)"
  part 2 "DNS works for the pods" k -n m4-pay exec probe -- nslookup kubernetes.default; }

# ---------- 2 Kubelet read-only port (4) ----------
t2() { part 2 "read-only port disabled" bash -c "! docker exec cks-worker grep -qE '^readOnlyPort: *[1-9]' /var/lib/kubelet/config.yaml && ! docker exec cks-worker curl -s -m 3 localhost:10255/pods >/dev/null"
  part 2 "cks-worker Ready" is True "$(jp get node cks-worker -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"; }

# ---------- 3 Admission plugin (5) ----------
t3() { part 2 "AlwaysPullImages added, NodeRestriction kept" bash -c "docker exec $CP grep -E -- '--enable-admission-plugins=.*AlwaysPullImages' /etc/kubernetes/manifests/kube-apiserver.yaml | grep -q NodeRestriction"
  part 3 "new pods get imagePullPolicy Always" is Always "$(k run m4-v3 --image=busybox:1.36 --image-pull-policy=IfNotPresent --dry-run=server -o jsonpath='{.spec.containers[0].imagePullPolicy}')"; }

# ---------- 4 ServiceAccount tokens (5) ----------
claims() { local P; P=$(cut -d. -f2 /tmp/m4-token.txt | tr '_-' '/+'); P="$P$(printf '%*s' $(( (4 - ${#P} % 4) % 4 )) '' | tr ' ' '=')"; echo "$P" | base64 -d 2>/dev/null; }
t4() { part 2 "secret pipeline-token deleted" bash -c "! kubectl -n m4-ci get secret pipeline-token >/dev/null 2>&1"
  part 3 "/tmp/m4-token.txt: token for pipeline, valid 1 h" jq -e '(.exp - .iat) <= 3700 and (.exp - .iat) >= 3500 and .sub == "system:serviceaccount:m4-ci:pipeline"' <<<"$(claims)"; }

# ---------- 5 Who can delete secrets? (5) ----------
t5() { part 3 "deleters in /tmp/m4-secret-deleters.txt" bash -c "grep -qx builder /tmp/m4-secret-deleters.txt && grep -qx releaser /tmp/m4-secret-deleters.txt && ! grep -qx tester /tmp/m4-secret-deleters.txt"
  part 2 "builder: get/list secrets only" bash -c "B=system:serviceaccount:m4-ci:builder; [[ \$(kubectl auth can-i list secrets -n m4-ci --as=\$B) == yes && \$(kubectl auth can-i get secrets -n m4-ci --as=\$B) == yes && \$(kubectl auth can-i delete secrets -n m4-ci --as=\$B) == no ]]"; }

# ---------- 6 Default ServiceAccounts (5) ----------
t6() { part 3 "m4-pay/default: no automount" is false "$(jp -n m4-pay get sa default -o jsonpath='{.automountServiceAccountToken}')"
  part 2 "m4-ci/default: no automount" is false "$(jp -n m4-ci get sa default -o jsonpath='{.automountServiceAccountToken}')"; }

# ---------- 7 Capabilities (5) ----------
t7() { part 2 "drop ALL, add only NET_ADMIN, no escalation, not privileged" jq -e '.spec.containers[0].securityContext as $c | ($c.capabilities.drop | index("ALL")) and $c.capabilities.add == ["NET_ADMIN"] and $c.allowPrivilegeEscalation == false and ($c.privileged != true)' <<<"$(k -n m4-sys get pod net-tool -o json)"
  part 3 "NET_ADMIN works in the container" bash -c "kubectl -n m4-sys exec net-tool -- ip link add dummy0 type dummy && kubectl -n m4-sys exec net-tool -- ip link del dummy0"; }

# ---------- 8 Runtime socket (5) ----------
t8() { part 2 "name in /tmp/m4-socket.txt" bash -c "[[ \$(tr -d '[:space:]' < /tmp/m4-socket.txt) == image-cleaner ]]"
  part 2 "image-cleaner deleted" bash -c "! kubectl -n m4-sys get pod image-cleaner >/dev/null 2>&1"
  part 1 "other pods untouched" bash -c "! kubectl -n m4-sys get pod image-cleaner >/dev/null 2>&1 && kubectl -n m4-sys get pod log-shipper >/dev/null"; }

# ---------- 9 Pod Security restricted (7) ----------
t9() { part 3 "m4-pay enforces restricted" is restricted "$(jp get ns m4-pay -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')"
  part 4 "pay-api: 1 ready replica" is 1 "$(jp -n m4-pay get deploy pay-api -o jsonpath='{.status.readyReplicas}')"; }

# ---------- 10 Least-privilege secret access (6) ----------
PA=system:serviceaccount:m4-pay:pay-api
stripe_ok() { is yes "$(k auth can-i get secret/stripe -n m4-pay --as=$PA)"; }
t10() { part 1 "Role and RoleBinding stripe-reader" bash -c "kubectl -n m4-pay get role stripe-reader >/dev/null && kubectl -n m4-pay get rolebinding stripe-reader >/dev/null"
  part 2 "pay-api can get secret stripe" stripe_ok
  part 3 "no other secret, no list" bash -c "$(declare -f k is stripe_ok); PA=$PA; stripe_ok && [[ \$(kubectl auth can-i get secret/other -n m4-pay --as=$PA) == no && \$(kubectl auth can-i list secrets -n m4-pay --as=$PA) == no ]]"; }

# ---------- 11 Dedicated tenant node (7) ----------
t11() { part 2 "cks-worker2: taint tenant=m4:NoSchedule + label tenant=m4" jq -e 'any(.spec.taints[]?; .key == "tenant" and .value == "m4" and .effect == "NoSchedule") and .metadata.labels.tenant == "m4"' <<<"$(k get node cks-worker2 -o json)"
  part 2 "tenant-app: toleration + node selection" jq -e '.spec.template.spec | (.tolerations // [] | any(.key=="tenant")) and (.nodeSelector.tenant == "m4" or .affinity.nodeAffinity != null)' <<<"$(k -n m4-tenant get deploy tenant-app -o json)"
  part 3 "2 ready pods, all on cks-worker2" bash -c "[[ \$(kubectl -n m4-tenant get deploy tenant-app -o jsonpath='{.status.readyReplicas}') == 2 && \$(kubectl -n m4-tenant get pod -l app=tenant-app -o jsonpath='{.items[*].spec.nodeName}' | tr ' ' '\n' | sort -u) == cks-worker2 ]]"; }

# ---------- 12 Vulnerable Deployments (7) ----------
t12() { part 4 "old-ui scaled to 0" is 0 "$(jp -n m4-supply get deploy old-ui -o jsonpath='{.spec.replicas}')"
  part 3 "new-ui untouched" bash -c "[[ \$(kubectl -n m4-supply get deploy old-ui -o jsonpath='{.spec.replicas}') == 0 && \$(kubectl -n m4-supply get deploy new-ui -o jsonpath='{.spec.replicas}') == 1 ]]"; }

# ---------- 13 Dockerfile misconfigurations (6) ----------
F=/tmp/m4-Dockerfile
t13() { part 1 "base image python:3.12-slim" grep -qE '^FROM python:3\.12-slim' $F
  part 1 "COPY requirements.txt instead of ADD <url>" bash -c "! grep -qE '^ADD +https?://' $F && grep -qE '^COPY +requirements.txt +/app/requirements.txt' $F"
  part 1 "no chmod 777" bash -c "! grep -q 'chmod 777' $F"
  part 1 "only port 8000 exposed" bash -c "[[ \$(grep -E '^EXPOSE' $F | tr -s ' ' | cut -d' ' -f2- | tr ' ' '\n' | sed 's,/tcp$,,' | sort -u | tr -d '\n') == 8000 ]]"
  part 1 "USER 10001" bash -c "[[ \$(grep -E '^USER ' $F | tail -1 | tr -s ' ') == 'USER 10001' ]]"
  part 1 "CMD in exec form" grep -qE '^CMD +\[' $F; }

# ---------- 14 Image signing (7) ----------
t14() { part 2 "image localhost:5001/m4-app:1.0 pushed" bash -c "curl -sf -m 5 localhost:5001/v2/m4-app/tags/list | grep -q '1.0'"
  part 1 "cosign key pair" bash -c "test -s /tmp/m4-cosign.key && test -s /tmp/m4-cosign.pub"
  part 4 "signature verifies" cosign verify --key /tmp/m4-cosign.pub --insecure-ignore-tlog --allow-insecure-registry localhost:5001/m4-app:1.0; }

# ---------- 15 Falco rule (7) ----------
RULES() { k -n falco get cm -o yaml; }
t15() { part 3 "rule 'M4 write below binary dir'" bash -c "$(declare -f k RULES); RULES | grep -q 'M4 write below binary dir'"
  part 2 "priority ERROR, write + binary dirs" bash -c "$(declare -f k RULES); R=\$(RULES | grep -A14 'M4 write below binary dir'); grep -qE 'priority: *ERROR' <<<\"\$R\" && grep -qE 'open_write|evt.is_open_write|fd.typechar' <<<\"\$R\" && grep -q '/usr/sbin' <<<\"\$R\""
  part 2 "output format" bash -c "$(declare -f k RULES); RULES | grep -A14 'M4 write below binary dir' | grep -qF '%evt.time %k8s.pod.name %proc.name %fd.name'"; }

# ---------- 16 Deleted Deployment (7) ----------
t16() { part 2 "identity in /tmp/m4-deleter.txt" bash -c "[[ \$(tr -d '[:space:]' < /tmp/m4-deleter.txt) == m4-contractor ]]"
  part 2 "access of m4-contractor removed" is no "$(k auth can-i get deploy -n m4-ledger --as=m4-contractor)"
  part 3 "ledger recreated as originally created" jq -e '.spec.replicas == 2 and .metadata.labels.tier == "finance" and .spec.template.metadata.labels.tier == "finance"
      and .spec.template.spec.containers[0].image == "nginx:1.26-alpine" and .spec.template.spec.containers[0].env[0].value == "strict"' <<<"$(k -n m4-ledger get deploy ledger -o json)"; }

# ---------- 17 Drift (6) ----------
t17() { part 2 "updater found and scaled to 0" bash -c "[[ \$(tr -d '[:space:]' < /tmp/m4-drift.txt) == updater && \$(kubectl -n m4-runtime get deploy updater -o jsonpath='{.spec.replicas}') == 0 ]]"
  part 2 "cache: read-only root filesystem" is true "$(jp -n m4-runtime get deploy cache -o jsonpath='{.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem}')"
  part 2 "cache still ready" is 1 "$(jp -n m4-runtime get deploy cache -o jsonpath='{.status.readyReplicas}')"; }

run_exam "6:Default deny + DNS" "4:Kubelet read-only port" "5:AlwaysPullImages" "5:Time-bound token" "5:Secret deleters" \
  "5:Default ServiceAccounts" "5:Capabilities" "5:Runtime socket" "7:Pod Security restricted" "6:Secret resourceNames" \
  "7:Dedicated tenant node" "7:Vulnerable Deployments" "6:Dockerfile" "7:Image signing" "7:Falco rule" "7:Deleted Deployment" "6:Drift"
