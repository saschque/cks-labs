#!/usr/bin/env bash
# Creates a local kind cluster for the CKS exercises:
# 1 control plane + 2 workers, API audit logging, seccomp profiles on every node, metrics-server.
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-cks}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if kind get clusters | grep -qx "$CLUSTER_NAME"; then
  echo "Cluster '$CLUSTER_NAME' already exists."
else
  cd "$SCRIPT_DIR/.."      # extraMounts paths in kind-config.yaml are relative to the repo root
  kind create cluster --name "$CLUSTER_NAME" --config "$SCRIPT_DIR/kind-config.yaml"
fi
kubectl config use-context "kind-$CLUSTER_NAME"

kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
kubectl -n kube-system patch deployment metrics-server --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'

echo "✅ Cluster ready: kind-$CLUSTER_NAME"
echo "   Audit log:        docker exec $CLUSTER_NAME-control-plane tail /var/log/kubernetes/audit/audit.log"
echo "   Seccomp profiles: /var/lib/kubelet/seccomp/profiles/ on every node (= setup/seccomp/)"
kubectl get nodes
