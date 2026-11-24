#!/usr/bin/env bash
# Forces the kubelet to recreate the kube-apiserver static pod (e.g. after changing the audit
# policy, which the API server only reads on startup).
set -euo pipefail
CP="${1:-cks-control-plane}"
docker exec "$CP" sh -c 'mv /etc/kubernetes/manifests/kube-apiserver.yaml /etc/kubernetes/ && sleep 20 && mv /etc/kubernetes/kube-apiserver.yaml /etc/kubernetes/manifests/'
echo "waiting for the API server ..."
until kubectl get --raw /readyz >/dev/null 2>&1; do sleep 3; done
echo "✅ API server is back."
