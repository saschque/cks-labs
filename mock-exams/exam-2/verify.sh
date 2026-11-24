#!/usr/bin/env bash
# Scoring for CKS mock exam 2
source "$(dirname "$0")/../../setup/exam-lib.sh"
CP=cks-control-plane
E="kubectl -n kube-system exec etcd-$CP --"
CERTS="--cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key"

t1()  { k -n m2-crawl get netpol m2-no-metadata -o json | jq -e '.spec.podSelector.matchLabels.app == "crawler" and (.spec.policyTypes | index("Egress"))
          and any(.spec.egress[].to[]?; .ipBlock.except // [] | index("169.254.169.254/32"))' &&
        k -n m2-crawl exec crawler -- nslookup kubernetes.default >/dev/null; }
t2()  { [[ ! -e /tmp/m2-bin/kube-proxy && -e /tmp/m2-bin/kubectl && -e /tmp/m2-bin/kubelet && -e /tmp/m2-bin/kubeadm ]] && grep -qx kube-proxy /tmp/m2-tampered.txt; }
t3()  { is ClusterIP "$(jp -n m2-admin get svc dashboard -o jsonpath='{.spec.type}')" && is 80 "$(jp -n m2-admin get svc dashboard -o jsonpath='{.spec.ports[0].port}')"; }
t4()  { docker exec cks-worker2 sh -c "grep -A2 '^authentication:' /var/lib/kubelet/config.yaml | grep -q 'enabled: false'" &&
        docker exec cks-worker2 grep -q 'mode: Webhook' /var/lib/kubelet/config.yaml &&
        is True "$(jp get node cks-worker2 -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')"; }
t5()  { ! k get clusterrolebinding m2-deployer-admin &&
        is no "$(k auth can-i create deploy -n default --as=system:serviceaccount:m2-tools:deployer)" &&
        is yes "$(k auth can-i create deploy -n m2-tools --as=system:serviceaccount:m2-tools:deployer)"; }
t6()  { openssl x509 -in /tmp/m2-dev.crt -noout -subject 2>/dev/null | grep -q m2-dev &&
        is yes "$(k auth can-i list pods -n m2-tools --as=m2-dev)" && is no "$(k auth can-i delete pods -n m2-tools --as=m2-dev)"; }
t7()  { k -n m2-sys get deploy agent -o json | jq -e '.spec.template.spec as $s | ($s.hostPID != true) and ([$s.volumes[]? | select(.hostPath)] | length == 0)
          and ($s.containers[0].securityContext.privileged != true) and ($s.containers[0].securityContext.capabilities.drop | index("ALL"))' &&
        is 1 "$(jp -n m2-sys get deploy agent -o jsonpath='{.status.readyReplicas}')"; }
t8()  { is profiles/deny-chmod.json "$(k -n m2-sys get pod no-chmod -o json | jq -r '.spec.securityContext.seccompProfile.localhostProfile // .spec.containers[0].securityContext.seccompProfile.localhostProfile')" &&
        ! k -n m2-sys exec no-chmod -- chmod 777 /tmp; }
t9()  { $E etcdctl $CERTS get /registry/secrets/m2-app/db-pass 2>/dev/null | grep -q 'k8s:enc:aesgcm:v1:'; }
t10() { is baseline "$(jp get ns m2-tenant -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')" &&
        is 10 "$(jp -n m2-tenant get quota tenant-quota -o jsonpath='{.spec.hard.pods}')" &&
        k -n m2-tenant get netpol same-ns -o json | jq -e '.spec.podSelector == {} and .spec.ingress[0].from[0].podSelector == {} and (.spec.ingress[0].from[0].namespaceSelector == null)'; }
t11() { k -n m2-app get pod worker -o json | jq -e '.spec as $s | ($s.securityContext.runAsUser // $s.containers[0].securityContext.runAsUser) == 1000
          and ($s.securityContext.runAsGroup // $s.containers[0].securityContext.runAsGroup) == 3000
          and ($s.securityContext.runAsNonRoot // $s.containers[0].securityContext.runAsNonRoot) == true
          and $s.automountServiceAccountToken == false and ($s.containers[0].securityContext.capabilities.drop | index("ALL"))' &&
        is Running "$(jp -n m2-app get pod worker -o jsonpath='{.status.phase}')"; }
t12() { grep -qE '^-?[0-9]+$' /tmp/m2-kubesec.txt &&
        k -n m2-supply get pod scanner -o json | jq -e '(.spec.hostNetwork != true) and (.spec.containers[0].securityContext.privileged != true)
          and ((.spec.containers[0].securityContext.capabilities.add // []) | index("SYS_ADMIN") | not)'; }
t13() { k get validatingadmissionpolicy m2-registries && is strict "$(jp get ns m2-prod -o jsonpath='{.metadata.labels.m2-registry}')" &&
        ! k -n m2-prod run v1 --image=nginx:1.27 --dry-run=server &&
        k -n m2-prod run v2 --image=registry.k8s.io/pause:3.10 --dry-run=server &&
        ! k -n m2-prod run v3 --image=registry.k8s.io/pause:3.10 --dry-run=server --overrides='{"spec":{"initContainers":[{"name":"i","image":"busybox:1.36"}]}}'; }
t14() { jq -e '.spdxVersion' /tmp/m2-alpine.spdx.json && grep -qE '^[0-9]+\.[0-9]+' /tmp/m2-busybox-version.txt; }
t15() { k -n falco get cm -o yaml | grep -q 'M2 netcat in container'; }
t16() { grep -q 'system:serviceaccount:m2-tools:ghost' /tmp/m2-intruder.txt && grep -qx exfil /tmp/m2-configmap.txt &&
        ! k -n m2-tools get cm exfil && ! k -n m2-tools get rolebinding ghost; }
t17() { grep -qE '^metrics-.*,kdevtmpfsi$' /tmp/m2-miner.txt && is 0 "$(jp -n m2-runtime get deploy metrics -o jsonpath='{.spec.replicas}')" &&
        is 1 "$(jp -n m2-runtime get deploy exporter -o jsonpath='{.spec.replicas}')"; }

run_exam "6:Egress NetworkPolicy" "4:Verify binaries" "5:Exposed service" "6:Kubelet" "5:Excessive permissions" \
  "4:User certificate" "5:Privileged workload" "5:Seccomp localhost" "8:Encryption at rest" "6:Multi-tenancy" \
  "6:Harden a pod" "6:kubesec" "8:Allowed registries" "6:SBOM" "7:Falco rule" "7:Audit investigation" "6:Miner"
