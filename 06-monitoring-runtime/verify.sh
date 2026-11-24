#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }
POLICY="$(dirname "$0")/../setup/audit/policy.yaml"

section "6.1 Falco shell"
check "/tmp/falco-shadow.txt → runtime/shell-spawner-*" grep -qE '^runtime/shell-spawner-' /tmp/falco-shadow.txt

section "6.2 Custom Falco rule"
check "Rule 'Package manager in container' is loaded" bash -c \
  "kubectl -n falco get cm -o yaml | grep -q 'Package manager in container'"

section "6.3 Miner"
check "/tmp/miner.txt → runtime/miner-*,xmrig" grep -qE '^runtime/miner-.*,xmrig$' /tmp/miner.txt
eq "miner scaled to 0" "0" k -n runtime get deploy miner -o jsonpath='{.spec.replicas}'

section "6.4 Audit policy"
check "omitStages RequestReceived" bash -c "python3 -c \"import sys,yaml; sys.exit(0 if 'RequestReceived' in yaml.safe_load(open('$POLICY')).get('omitStages', []) else 1)\""
check "secrets logged at Metadata" bash -c "python3 - '$POLICY' <<'EOF'
import sys, yaml
p = yaml.safe_load(open(sys.argv[1]))
for r in p['rules']:
    res = [x for g in r.get('resources', []) for x in g.get('resources', [])]
    if 'secrets' in res or not r.get('resources'):
        sys.exit(0 if r['level'] in ('Metadata', 'None') and ('secrets' in res) else 1)
sys.exit(1)
EOF"
check "pods in audit-lab at RequestResponse" bash -c "python3 - '$POLICY' <<'EOF'
import sys, yaml
p = yaml.safe_load(open(sys.argv[1]))
ok = any(r['level'] == 'RequestResponse' and 'audit-lab' in r.get('namespaces', []) and
         any('pods' in g.get('resources', []) for g in r.get('resources', [])) for r in p['rules'])
sys.exit(0 if ok else 1)
EOF"
check "API server healthy" bash -c "kubectl get --raw /readyz | grep -q ok"

section "6.5 Audit investigation"
check "/tmp/audit-pod-creator.txt → intruder" grep -q 'system:serviceaccount:audit-lab:intruder' /tmp/audit-pod-creator.txt
check "/tmp/audit-secret-user.txt → intruder" grep -q 'system:serviceaccount:audit-lab:intruder' /tmp/audit-secret-user.txt
check "/tmp/audit-intruder.json is JSON lines" bash -c "test -s /tmp/audit-intruder.json && jq -e . /tmp/audit-intruder.json >/dev/null"
check "RoleBinding intruder-admin removed" bash -c "! kubectl -n audit-lab get rolebinding intruder-admin"
check "Pod escape deleted" bash -c "! kubectl -n audit-lab get pod escape"

section "6.6 Immutability"
check "/tmp/mutable-pods.txt lists debug-tools" grep -q '^debug-tools-' /tmp/mutable-pods.txt
check "/tmp/mutable-pods.txt does not list api" bash -c "! grep -q '^api-' /tmp/mutable-pods.txt"
check "debug-tools deleted" bash -c "! kubectl -n runtime get deploy debug-tools"
eq "web readOnlyRootFilesystem" "true" k -n runtime get deploy web -o jsonpath='{.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem}'
eq "web ready" "1" k -n runtime get deploy web -o jsonpath='{.status.readyReplicas}'

summary
