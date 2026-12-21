#!/usr/bin/env bash
source "$(dirname "$0")/../setup/lib.sh"
k() { kubectl "$@"; }

section "5.1 Base image"
check "/tmp/dockerfile-issues.txt has ≥ 6 lines" bash -c "[[ \$(grep -c . /tmp/dockerfile-issues.txt) -ge 6 ]]"
check "Dockerfile.good is multi-stage" bash -c "[[ \$(grep -ci '^FROM' /tmp/Dockerfile.good) -ge 2 ]]"
check "Dockerfile.good runs as non-root" bash -c "grep -i '^USER' /tmp/Dockerfile.good | grep -vqi root"
check "Dockerfile.good has no secrets/latest/port 22" bash -c "! grep -qiE 'PASSWORD|:latest|EXPOSE.*22' /tmp/Dockerfile.good"

section "5.2 kubesec"
check "/tmp/kubesec-before.txt is a number" bash -c "grep -qE '^-?[0-9]+$' /tmp/kubesec-before.txt"
if command -v kubesec >/dev/null; then
  check "fixed manifest: score ≥ 5, no critical findings" bash -c "kubesec scan /tmp/workload-fixed.yaml | jq -e 'all(.[]; .score >= 5 and ((.scoring.critical // []) | length)==0)'"
fi
eq "legacy-api deployed and ready" "1" k -n supply get deploy legacy-api -o jsonpath='{.status.readyReplicas}'
check "legacy-api not privileged, no SYS_ADMIN" bash -c \
  "kubectl -n supply get deploy legacy-api -o json | jq -e '.spec.template.spec.containers[0].securityContext | (.privileged != true) and ((.capabilities.add // []) | index(\"SYS_ADMIN\") | not)'"

section "5.3 Image scanning"
check "/tmp/critical-pods.txt: exactly web-old" bash -c "[[ \$(grep -v '^\s*\$' /tmp/critical-pods.txt | tr -d ' ') == web-old ]]"
check "web-old deleted, pause still running" bash -c "! kubectl -n supply get pod web-old >/dev/null 2>&1 && [[ \$(kubectl -n supply get pod pause -o jsonpath='{.status.phase}') == Running ]]"

section "5.4 SBOM"
check "SPDX SBOM" bash -c "jq -e '.spdxVersion' /tmp/nginx.spdx.json"
check "CycloneDX SBOM" bash -c "jq -e '.bomFormat == \"CycloneDX\"' /tmp/nginx.cdx.json"
check "/tmp/openssl-version.txt matches the SBOM" bash -c "v=\$(tr -d '[:space:]' < /tmp/openssl-version.txt); [[ -n \$v ]] && jq -e --arg v \"\$v\" '[.components[]? | select(.name | test(\"^(libssl3|openssl|libcrypto3)\$\")) | .version] | index(\$v)' /tmp/nginx.cdx.json"

section "5.5 Permitted registries"
REJ='kubectl -n restricted-reg run v-bad --image=nginx:1.27 --dry-run=server 2>&1 | grep -q allowed-registries'
OK='kubectl -n restricted-reg run v-ok --image=registry.k8s.io/pause:3.10 --dry-run=server >/dev/null'
check "ValidatingAdmissionPolicy allowed-registries" k get validatingadmissionpolicy allowed-registries
check "binding: namespaces with registry-policy=strict, Deny" bash -c "kubectl get validatingadmissionpolicybindings -o json | jq -e '.items | any(.spec.policyName==\"allowed-registries\" and .spec.matchResources.namespaceSelector.matchLabels[\"registry-policy\"]==\"strict\" and (.spec.validationActions | index(\"Deny\")))'"
eq "restricted-reg labelled" "strict" k get ns restricted-reg -o jsonpath='{.metadata.labels.registry-policy}'
check "registry.k8s.io/pause admitted" bash -c "$OK"
check "nginx:1.27 rejected by allowed-registries" bash -c "$OK && $REJ"
check "init containers checked" bash -c "$OK && kubectl -n restricted-reg apply --dry-run=server -f - 2>&1 <<'EOF' | grep -q allowed-registries
apiVersion: v1
kind: Pod
metadata: {name: v-init}
spec:
  initContainers: [{name: i, image: nginx:1.27}]
  containers: [{name: c, image: registry.k8s.io/pause:3.10}]
EOF"
check "ephemeral containers checked" bash -c "kubectl get validatingadmissionpolicy allowed-registries -o json | jq -e '[.spec.validations[].expression] | join(\" \") | test(\"ephemeralContainers\")'"
check "Other namespaces unaffected" kubectl -n default run v-free --image=nginx:1.27 --dry-run=server

section "5.6 Signing"
VERIFY='cosign verify --key /tmp/cosign.pub --insecure-ignore-tlog --allow-insecure-registry'
check "cosign key pair" bash -c "test -s /tmp/cosign.key && test -s /tmp/cosign.pub"
check "localhost:5001/busybox:1.36 verifies" bash -c "$VERIFY localhost:5001/busybox:1.36 >/dev/null 2>&1"
check "unsigned image fails verification" bash -c "$VERIFY localhost:5001/busybox:1.36 >/dev/null 2>&1 && ! $VERIFY localhost:5001/busybox:unsigned >/dev/null 2>&1"

summary
