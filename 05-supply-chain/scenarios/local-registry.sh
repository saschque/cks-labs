#!/usr/bin/env bash
# Task 5.6 – starts a local OCI registry on localhost:5001 that the kind nodes can pull from
# (registry name "kind-registry" on the kind network).
set -euo pipefail
if ! docker inspect kind-registry >/dev/null 2>&1; then
  docker run -d --restart=always -p 127.0.0.1:5001:5000 --network bridge --name kind-registry registry:2
fi
docker network connect kind kind-registry 2>/dev/null || true
for node in $(kind get nodes --name cks); do
  docker exec "$node" mkdir -p /etc/containerd/certs.d/localhost:5001
  printf '[host."http://kind-registry:5000"]\n' | docker exec -i "$node" tee /etc/containerd/certs.d/localhost:5001/hosts.toml >/dev/null
done
echo "✅ Registry: localhost:5001 (push from your machine, pull as localhost:5001/<image> in the cluster)"
