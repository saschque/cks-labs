#!/usr/bin/env bash
# Scoring for CKS mock exam 4
source "$(dirname "$0")/../../setup/exam-lib.sh"
CP=cks-control-plane

t1()  { k -n m4-pay get netpol deny-all -o json | jq -e '.spec.podSelector == {} and (.spec.policyTypes | index("Ingress")) and (.spec.policyTypes | index("Egress"))
          and ((.spec.ingress // []) | length == 0) and ((.spec.egress // []) | length == 0)' &&
        k -n m4-pay get netpol allow-dns -o json | jq -e '.spec.podSelector == {} and any(.spec.egress[].ports[]; .port == 53)' &&
        k -n m4-pay exec probe -- nslookup kubernetes.default >/dev/null &&
        ! k -n m4-pay exec probe -- wget -qO- -T 3 https://kubernetes.default.svc/version >/dev/null; }
t2()  { ! docker exec cks-worker grep -qE '^readOnlyPort: *[1-9]' /var/lib/kubelet/config.yaml &&
        ! docker exec cks-worker curl -s -m 3 localhost:10255/pods >/dev/null &&
        is True "$(jp get node cks-worker -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"; }
t3()  { docker exec $CP grep -E -- '--enable-admission-plugins=.*AlwaysPullImages' /etc/kubernetes/manifests/kube-apiserver.yaml | grep -q NodeRestriction &&
        is Always "$(k run m4-v3 --image=busybox:1.36 --image-pull-policy=IfNotPresent --dry-run=server -o jsonpath='{.spec.containers[0].imagePullPolicy}')"; }
t4()  { ! k -n m4-ci get secret pipeline-token &&
        P=$(cut -d. -f2 /tmp/m4-token.txt | tr '_-' '/+') && P="$P$(printf '%*s' $(( (4 - ${#P} % 4) % 4 )) '' | tr ' ' '=')" &&
        echo "$P" | base64 -d 2>/dev/null | jq -e '(.exp - .iat) <= 3700 and (.exp - .iat) >= 3500 and (.sub == "system:serviceaccount:m4-ci:pipeline")'; }
t5()  { grep -qx builder /tmp/m4-secret-deleters.txt && grep -qx releaser /tmp/m4-secret-deleters.txt && ! grep -qx tester /tmp/m4-secret-deleters.txt &&
        is no "$(k auth can-i delete secrets -n m4-ci --as=system:serviceaccount:m4-ci:builder)" &&
        is yes "$(k auth can-i list secrets -n m4-ci --as=system:serviceaccount:m4-ci:builder)"; }
t6()  { is false "$(jp -n m4-pay get sa default -o jsonpath='{.automountServiceAccountToken}')" &&
        is false "$(jp -n m4-ci get sa default -o jsonpath='{.automountServiceAccountToken}')"; }
t7()  { k -n m4-sys get pod net-tool -o json | jq -e '.spec.containers[0].securityContext as $c | ($c.capabilities.drop | index("ALL"))
          and $c.capabilities.add == ["NET_ADMIN"] and $c.allowPrivilegeEscalation == false and ($c.privileged != true)' &&
        k -n m4-sys exec net-tool -- ip link add dummy0 type dummy && k -n m4-sys exec net-tool -- ip link del dummy0; }
t8()  { grep -qx image-cleaner /tmp/m4-socket.txt && ! k -n m4-sys get pod image-cleaner && k -n m4-sys get pod log-shipper; }
t9()  { is restricted "$(jp get ns m4-pay -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')" &&
        is 1 "$(jp -n m4-pay get deploy pay-api -o jsonpath='{.status.readyReplicas}')"; }
t10() { SA=system:serviceaccount:m4-pay:pay-api
        is yes "$(k auth can-i get secret/stripe -n m4-pay --as=$SA)" && is no "$(k auth can-i get secret/other -n m4-pay --as=$SA)" &&
        is no "$(k auth can-i list secrets -n m4-pay --as=$SA)"; }
t11() { jp get node cks-worker2 -o json | jq -e 'any(.spec.taints[]?; .key == "tenant" and .value == "m4" and .effect == "NoSchedule") and .metadata.labels.tenant == "m4"' &&
        is 2 "$(jp -n m4-tenant get deploy tenant-app -o jsonpath='{.status.readyReplicas}')" &&
        is cks-worker2 "$(jp -n m4-tenant get pod -l app=tenant-app -o jsonpath='{.items[*].spec.nodeName}' | tr ' ' '\n' | sort -u)" &&
        k -n m4-tenant get deploy tenant-app -o json | jq -e '.spec.template.spec | (.nodeSelector.tenant == "m4" or .affinity.nodeAffinity != null)'; }
t12() { is 0 "$(jp -n m4-supply get deploy old-ui -o jsonpath='{.spec.replicas}')" && is 1 "$(jp -n m4-supply get deploy new-ui -o jsonpath='{.spec.replicas}')"; }
t13() { F=/tmp/m4-Dockerfile
        grep -qE '^FROM python:3\.12-slim' $F && ! grep -qE '^ADD +https?://' $F && grep -qE '^COPY +requirements.txt' $F &&
        ! grep -q 'chmod 777' $F && ! grep -qE '^EXPOSE.*\b22\b' $F && grep -qE '^USER +10001' $F && grep -qE '^CMD +\[' $F; }
t14() { test -s /tmp/m4-cosign.pub &&
        cosign verify --key /tmp/m4-cosign.pub --insecure-ignore-tlog --allow-insecure-registry localhost:5001/m4-app:1.0; }
t15() { k -n falco get cm -o yaml | grep -q 'M4 write below binary dir'; }
t16() { grep -qx m4-contractor /tmp/m4-deleter.txt && is no "$(k auth can-i get deploy -n m4-ledger --as=m4-contractor)" &&
        k -n m4-ledger get deploy ledger -o json | jq -e '.spec.replicas == 2 and .metadata.labels.tier == "finance" and
          .spec.template.spec.containers[0].image == "nginx:1.26-alpine" and .spec.template.spec.containers[0].env[0].value == "strict"
          and .spec.template.metadata.labels.tier == "finance"'; }
t17() { grep -qx updater /tmp/m4-drift.txt && is 0 "$(jp -n m4-runtime get deploy updater -o jsonpath='{.spec.replicas}')" &&
        is true "$(jp -n m4-runtime get deploy cache -o jsonpath='{.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem}')" &&
        is 1 "$(jp -n m4-runtime get deploy cache -o jsonpath='{.status.readyReplicas}')"; }

run_exam "6:Default deny + DNS" "4:Kubelet read-only port" "5:AlwaysPullImages" "5:Time-bound token" "5:Secret deleters" \
  "5:Default ServiceAccounts" "5:Capabilities" "5:Runtime socket" "7:Pod Security restricted" "6:Secret resourceNames" \
  "7:Dedicated tenant node" "7:Vulnerable Deployments" "6:Dockerfile" "7:Image signing" "7:Falco rule" "7:Deleted Deployment" "6:Drift"
