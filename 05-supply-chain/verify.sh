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
eq "legacy-api deployed and ready" "1" k -n supply get deploy legacy-api -o jsonpath='{.status.readyReplicas}'
check "legacy-api not privileged, no SYS_ADMIN" bash -c \
  "kubectl -n supply get deploy legacy-api -o json | jq -e '.spec.template.spec.containers[0].securityContext | (.privileged != true) and ((.capabilities.add // []) | index(\"SYS_ADMIN\") | not)'"

section "5.3 Image scanning"
check "web-old deleted" bash -c "! kubectl -n supply get pod web-old"
check "pause still running" k -n supply get pod pause
check "/tmp/critical-pods.txt lists web-old" grep -qx web-old /tmp/critical-pods.txt

section "5.4 SBOM"
check "SPDX SBOM" bash -c "jq -e '.spdxVersion' /tmp/nginx.spdx.json"
check "CycloneDX SBOM" bash -c "jq -e '.bomFormat == \"CycloneDX\"' /tmp/nginx.cdx.json"
check "/tmp/openssl-version.txt not empty" test -s /tmp/openssl-version.txt

section "5.5 Permitted registries"
check "ValidatingAdmissionPolicy allowed-registries" k get validatingadmissionpolicy allowed-registries
check "nginx:1.27 rejected in restricted-reg" bash -c "! kubectl -n restricted-reg run v-bad --image=nginx:1.27 --dry-run=server"
check "registry.k8s.io/pause admitted" kubectl -n restricted-reg run v-ok --image=registry.k8s.io/pause:3.10 --dry-run=server
check "Other namespaces unaffected" kubectl -n default run v-free --image=nginx:1.27 --dry-run=server

section "5.6 Signing"
check "cosign key pair" bash -c "test -s /tmp/cosign.key && test -s /tmp/cosign.pub"
check "localhost:5001/busybox:1.36 verifies" bash -c \
  "cosign verify --key /tmp/cosign.pub --insecure-ignore-tlog --allow-insecure-registry localhost:5001/busybox:1.36 >/dev/null 2>&1"

summary
