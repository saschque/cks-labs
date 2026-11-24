#!/usr/bin/env bash
# Scoring for CKS mock exam 1
source "$(dirname "$0")/../../setup/exam-lib.sh"
CP=cks-control-plane
SA=system:serviceaccount:m1-ci:m1-ci

t1()  { k -n m1-web get netpol default-deny -o json | jq -e '(.spec.podSelector == {}) and (.spec.policyTypes | index("Ingress")) and ((.spec.ingress // []) | length == 0)' &&
        k -n m1-web get netpol db-access -o json | jq -e '.spec.podSelector.matchLabels.app == "db" and
          (.spec.ingress | length == 1) and .spec.ingress[0].from[0].podSelector.matchLabels.app == "backend" and .spec.ingress[0].ports[0].port == 80' &&
        k -n m1-web exec backend -- wget -qO- -T 3 db >/dev/null &&
        ! k -n m1-web exec frontend -- wget -qO- -T 3 db >/dev/null; }
t2()  { is kubernetes.io/tls "$(jp -n m1-web get secret m1-tls -o jsonpath='{.type}')" &&
        is m1-tls "$(jp -n m1-web get ingress m1-ing -o jsonpath='{.spec.tls[0].secretName}')" &&
        is m1.cks.lab "$(jp -n m1-web get ingress m1-ing -o jsonpath='{.spec.rules[0].host}')"; }
t3()  { docker exec $CP grep -q -- '--profiling=false' /etc/kubernetes/manifests/kube-controller-manager.yaml &&
        docker exec $CP grep -q -- '--profiling=false' /etc/kubernetes/manifests/kube-scheduler.yaml &&
        is Running "$(jp -n kube-system get pod kube-controller-manager-$CP -o jsonpath='{.status.phase}')" &&
        is Running "$(jp -n kube-system get pod kube-scheduler-$CP -o jsonpath='{.status.phase}')"; }
t4()  { is yes "$(k auth can-i list pods -n m1-ci --as=$SA)" &&
        is yes "$(k auth can-i patch deployments.apps -n m1-ci --as=$SA)" &&
        is no "$(k auth can-i delete deployments.apps -n m1-ci --as=$SA)" &&
        is no "$(k auth can-i get secrets -n m1-ci --as=$SA)" &&
        is no "$(k auth can-i delete pods -n m1-ci --as=$SA)"; }
t5()  { is false "$(jp -n m1-ci get sa m1-ci -o jsonpath='{.automountServiceAccountToken}')" &&
        is m1-ci "$(jp -n m1-ci get pod runner -o jsonpath='{.spec.serviceAccountName}')" &&
        ! k -n m1-ci exec runner -- ls /var/run/secrets/kubernetes.io/serviceaccount/token; }
t6()  { ! k get clusterrolebinding m1-anon-view && grep -q m1-anon-view /tmp/m1-anon.txt; }
t7()  { is RuntimeDefault "$(k -n m1-web get pod hardened -o json | jq -r '.spec.securityContext.seccompProfile.type // .spec.containers[0].securityContext.seccompProfile.type')" &&
        is false "$(jp -n m1-web get pod hardened -o jsonpath='{.spec.containers[0].securityContext.allowPrivilegeEscalation}')" &&
        is Running "$(jp -n m1-web get pod hardened -o jsonpath='{.status.phase}')"; }
t8()  { grep -qi 'm1-legacy/daemonset/telemetry' /tmp/m1-port.txt && ! k -n m1-legacy get ds telemetry && k -n m1-legacy get ds node-agent; }
t9()  { is restricted "$(jp get ns m1-secure -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')" &&
        is 1 "$(jp -n m1-secure get deploy app -o jsonpath='{.status.readyReplicas}')"; }
t10() { is m1-t0ken-xyz "$(k -n m1-app exec consumer -- cat /etc/api/token)" &&
        ! k -n m1-app get pod consumer -o json | jq -e '[.spec.containers[].env[]?.valueFrom.secretKeyRef] | length > 0'; }
t11() { is runsc "$(jp get runtimeclass m1-sandbox -o jsonpath='{.handler}')" &&
        is m1-sandbox "$(jp -n m1-app get deploy isolated -o jsonpath='{.spec.template.spec.runtimeClassName}')"; }
t12() { ! k -n m1-images get pod legacy-web && k -n m1-images get pod modern-web && k -n m1-images get pod pause; }
t13() { k get validatingadmissionpolicy m1-no-latest &&
        is enforced "$(jp get ns m1-app -o jsonpath='{.metadata.labels.m1-policy}')" &&
        ! k -n m1-app run v1 --image=nginx:latest --dry-run=server &&
        ! k -n m1-app run v2 --image=nginx --dry-run=server &&
        k -n m1-app run v3 --image=nginx:1.27 --dry-run=server &&
        k -n default run v4 --image=nginx:latest --dry-run=server; }
t14() { grep -qE '^FROM node:22-alpine' /tmp/m1-Dockerfile && ! grep -q NPM_TOKEN /tmp/m1-Dockerfile &&
        grep -qE '^USER node' /tmp/m1-Dockerfile && ! grep -qE '^USER root' /tmp/m1-Dockerfile && grep -q 'npm install' /tmp/m1-Dockerfile; }
t15() { grep -qx reporter /tmp/m1-falco.txt && is 0 "$(jp -n m1-runtime get deploy reporter -o jsonpath='{.spec.replicas}')" &&
        is 1 "$(jp -n m1-runtime get deploy collector -o jsonpath='{.spec.replicas}')"; }
t16() { docker exec $CP grep -q -- '--audit-policy-file=/etc/kubernetes/audit/m1-policy.yaml' /etc/kubernetes/manifests/kube-apiserver.yaml &&
        docker exec $CP cat /etc/kubernetes/audit/m1-policy.yaml | python3 -c '
import sys, yaml
p = yaml.safe_load(sys.stdin); r = p["rules"]
res = lambda x: [n for g in x.get("resources", []) for n in g.get("resources", [])]
assert "RequestReceived" in p.get("omitStages", [])
assert any(x["level"] == "Metadata" and {"secrets", "configmaps"} <= set(res(x)) for x in r) or \
       all(any(x["level"] == "Metadata" and s in res(x) for x in r) for s in ("secrets", "configmaps"))
assert any(x["level"] == "Request" and "deployments" in res(x) and "m1-app" in x.get("namespaces", []) for x in r)
assert r[-1]["level"] == "None" ' && k get --raw /readyz | grep -q ok; }
t17() { is true "$(jp -n m1-runtime get deploy frontend -o jsonpath='{.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem}')" &&
        is false "$(jp -n m1-runtime get deploy frontend -o jsonpath='{.spec.template.spec.containers[0].securityContext.allowPrivilegeEscalation}')" &&
        is 1 "$(jp -n m1-runtime get deploy frontend -o jsonpath='{.status.readyReplicas}')"; }

run_exam "7:NetworkPolicies" "4:Ingress TLS" "4:CIS profiling" "6:RBAC least privilege" "4:SA token automount" \
  "5:Anonymous access" "5:Seccomp" "5:Host footprint" "7:Pod Security restricted" "6:Secret as file" \
  "7:RuntimeClass" "7:Image scanning" "7:No :latest policy" "6:Dockerfile" "7:Falco" "7:Audit policy" "6:Immutability"
