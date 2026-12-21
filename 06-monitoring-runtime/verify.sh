#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }
POLICY="$(dirname "$0")/../setup/audit/policy.yaml"

section "6.1 Falco shell"
check "/tmp/falco-shadow.txt → runtime/shell-spawner-*" grep -qE '^runtime/shell-spawner-' /tmp/falco-shadow.txt

section "6.2 Custom Falco rule"
RULES="kubectl -n falco get cm -o json | jq -r '.items[].data // {} | to_entries[] | .value'"
check "rule loaded: WARNING, exec of apk/apt/apt-get/yum/dnf/pip in a container" bash -c "$RULES | awk '/rule: *Package manager in container/,/priority/' | grep -qi 'priority: *WARNING' && $RULES | grep -A20 'Package manager in container' | grep -q spawned_process && for b in apk apt apt-get yum dnf pip; do $RULES | grep -qw \$b || exit 1; done"
check "output format" bash -c "$RULES | grep -A20 'Package manager in container' | grep -q '%evt.time,%container.name,%container.image.repository,%user.name,%proc.cmdline'"
check "alert fired for apk info" bash -c "kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=24h --tail=-1 2>/dev/null | grep -q 'apk info'"

section "6.3 Miner"
check "/tmp/miner.txt → runtime/miner-*,xmrig" grep -qE '^runtime/miner-.*,xmrig$' /tmp/miner.txt
eq "miner scaled to 0" "0" k -n runtime get deploy miner -o jsonpath='{.spec.replicas}'

section "6.4 Audit policy"
check "omitStages RequestReceived" bash -c "python3 -c \"import sys,yaml; sys.exit(0 if 'RequestReceived' in yaml.safe_load(open('$POLICY')).get('omitStages', []) else 1)\""
AC="python3 $(cd "$(dirname "$0")" && pwd)/audit-check.py $POLICY"
check "secrets in all namespaces at Metadata" bash -c "$AC get default secrets Metadata && $AC create audit-lab secrets Metadata && $AC list kube-system secrets Metadata"
check "pod changes in audit-lab at RequestResponse" bash -c "for v in create update patch delete; do $AC \$v audit-lab pods RequestResponse || exit 1; done"
check "get/list/watch on events + endpoints not logged" bash -c "for v in get list watch; do $AC \$v default events None && $AC \$v default endpoints None || exit 1; done"
check "everything else at Metadata" bash -c "$AC create default pods Metadata && $AC get audit-lab pods Metadata && $AC update default configmaps Metadata && $AC create default events Metadata"
check "API server healthy" bash -c "kubectl get --raw /readyz | grep -q ok"

section "6.5 Audit investigation"
check "/tmp/audit-pod-creator.txt → intruder" grep -q 'system:serviceaccount:audit-lab:intruder' /tmp/audit-pod-creator.txt
check "/tmp/audit-secret-user.txt → intruder" grep -q 'system:serviceaccount:audit-lab:intruder' /tmp/audit-secret-user.txt
check "/tmp/audit-intruder.json: only events of that user, one per line" bash -c "test -s /tmp/audit-intruder.json && [[ \$(jq -c . /tmp/audit-intruder.json | wc -l) == \$(grep -c . /tmp/audit-intruder.json) ]] && jq -se 'length>1 and all(.user.username==\"system:serviceaccount:audit-lab:intruder\")' /tmp/audit-intruder.json"
check "RoleBinding intruder-admin removed" bash -c "! kubectl -n audit-lab get rolebinding intruder-admin"
check "Pod escape deleted" bash -c "! kubectl -n audit-lab get pod escape"

section "6.6 Immutability"
check "/tmp/mutable-pods.txt lists debug-tools" grep -q '^debug-tools-' /tmp/mutable-pods.txt
check "/tmp/mutable-pods.txt does not list api" bash -c "! grep -q '^api-' /tmp/mutable-pods.txt"
check "debug-tools deleted" bash -c "! kubectl -n runtime get deploy debug-tools"
check "web: emptyDirs for nginx's writable paths" bash -c "kubectl -n runtime get deploy web -o json | jq -e '.spec.template.spec | [.volumes[]? | select(.emptyDir) | .name] as \$v | [.containers[0].volumeMounts[]? | select(.name as \$n | \$v | index(\$n)) | .mountPath] | length>=2'"
eq "web readOnlyRootFilesystem" "true" k -n runtime get deploy web -o jsonpath='{.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem}'
eq "web ready" "1" k -n runtime get deploy web -o jsonpath='{.status.readyReplicas}'

summary
