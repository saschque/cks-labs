# Domain 4 – Solutions

> Only look after your own attempt!

## 4.1 – Pod Security Standards
```bash
kubectl create ns prod
kubectl label ns prod pod-security.kubernetes.io/enforce=baseline pod-security.kubernetes.io/enforce-version=latest \
  pod-security.kubernetes.io/warn=restricted pod-security.kubernetes.io/warn-version=latest \
  pod-security.kubernetes.io/audit=restricted pod-security.kubernetes.io/audit-version=latest
kubectl create ns sandbox
kubectl label ns sandbox pod-security.kubernetes.io/enforce=restricted
kubectl label --dry-run=server --overwrite ns kube-system pod-security.kubernetes.io/enforce=restricted
# Warning: existing pods in namespace "kube-system" violate the new PodSecurity enforce level ...
```
```yaml
apiVersion: apps/v1
kind: Deployment
metadata: {name: api, namespace: sandbox}
spec:
  selector: {matchLabels: {app: api}}
  template:
    metadata: {labels: {app: api}}
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 101
        seccompProfile: {type: RuntimeDefault}
      containers:
        - name: web
          image: nginxinc/nginx-unprivileged:1.27-alpine
          securityContext:
            allowPrivilegeEscalation: false
            capabilities: {drop: ["ALL"]}
```
`enforce` rejects pods, `warn` shows a warning to the user, `audit` adds an annotation to the audit
log. PSA checks **pods** – a Deployment is accepted, but its ReplicaSet can't create pods
(look at `kubectl describe rs`).

## 4.2 – Encryption at rest
```bash
kubectl create secret generic plain --from-literal=password=visible
E="kubectl -n kube-system exec etcd-cks-control-plane --"
CERTS="--cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key"
$E etcdctl $CERTS get /registry/secrets/default/plain | strings | grep visible     # plain text!

KEY=$(head -c 32 /dev/urandom | base64)
docker exec cks-control-plane mkdir -p /etc/kubernetes/enc
docker exec -i cks-control-plane tee /etc/kubernetes/enc/enc.yaml <<EOF
apiVersion: apiserver.config.k8s.io/v1
kind: EncryptionConfiguration
resources:
  - resources: ["secrets"]
    providers:
      - aescbc:
          keys:
            - name: key1
              secret: $KEY
      - identity: {}
EOF
docker exec -it cks-control-plane vi /etc/kubernetes/manifests/kube-apiserver.yaml
```
```yaml
# kube-apiserver.yaml (excerpt – add to the existing lists)
spec:
  containers:
    - command:
        - kube-apiserver
        - --encryption-provider-config=/etc/kubernetes/enc/enc.yaml
      volumeMounts:
        - {name: enc, mountPath: /etc/kubernetes/enc, readOnly: true}
  volumes:
    - {name: enc, hostPath: {path: /etc/kubernetes/enc, type: DirectoryOrCreate}}
```
```bash
until kubectl get --raw /readyz >/dev/null 2>&1; do sleep 3; done
kubectl get secrets -A -o json | kubectl replace -f -        # rewrite = re-encrypt everything
$E etcdctl $CERTS get /registry/secrets/default/plain | head -c 60; echo    # k8s:enc:aescbc:v1:key1:...
```
The **first** provider encrypts new writes; all providers are tried for reads. `identity` first
would mean "no encryption". For key rotation: add the new key first, restart, rewrite, remove the old key.
Prefer `kms` v2 with an external KMS in production – with `aescbc` the key is on the node.

## 4.3 – Handle secrets carefully
```bash
kubectl -n prod create secret generic app-db --from-literal='password=S3cure!'
```
```yaml
apiVersion: v1
kind: Pod
metadata: {name: db-client, namespace: prod}
spec:
  containers:
    - name: c
      image: busybox:1.36
      command: ["sleep", "3600"]
      volumeMounts: [{name: db, mountPath: /run/secrets/db, readOnly: true}]
  volumes:
    - name: db
      secret:
        secretName: app-db
        defaultMode: 0400
        items: [{key: password, path: password}]
```
Env vars end up in crash dumps, `/proc/<pid>/environ`, child processes, and are often logged by
frameworks; files can be permission-restricted and are updated when the Secret changes.
```bash
kubectl auth can-i get secrets -n prod --as=system:serviceaccount:prod:default
kubectl get rolebindings,clusterrolebindings -A -o wide | grep -E 'prod|cluster-admin|admin|edit'
```
Remember: anybody who can **create pods** in a namespace can mount and read every Secret in it.

## 4.4 – Sandboxed containers
```yaml
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata: {name: gvisor}
handler: runsc
---
apiVersion: v1
kind: Pod
metadata: {name: sandboxed, namespace: sandbox}
spec:
  runtimeClassName: gvisor
  containers: [{name: web, image: "nginx:1.27"}]
```
In kind: `Failed to create pod sandbox: ... no runtime for "runsc" is configured` – the containerd
on the node has no `runsc` handler. (The pod would also violate `restricted` – put it in another
namespace or make it compliant.)

**🖥 VM lab:** install `runsc` and `containerd-shim-runsc-v1`, add to `/etc/containerd/config.toml`:
```toml
[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runsc]
  runtime_type = "io.containerd.runsc.v1"
```
restart containerd; inside the pod `dmesg` shows gVisor's messages ("Starting gVisor...").
gVisor intercepts syscalls in a user-space kernel; Kata Containers uses lightweight VMs instead.

## 4.5 – Multi-tenancy
```bash
kubectl create ns tenant-red
kubectl label ns tenant-red pod-security.kubernetes.io/enforce=restricted
kubectl -n tenant-red create quota tenant --hard=requests.cpu=2,requests.memory=2Gi,pods=20
kubectl -n tenant-red create rolebinding red-team-edit --clusterrole=edit --group=red-team
```
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: same-namespace-only, namespace: tenant-red}
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress: [{from: [{podSelector: {}}]}]
---
apiVersion: v1
kind: LimitRange
metadata: {name: defaults, namespace: tenant-red}
spec:
  limits:
    - type: Container
      defaultRequest: {cpu: 100m, memory: 64Mi}
      default: {cpu: 500m, memory: 256Mi}
```
Soft multi-tenancy = namespaces + RBAC + quotas + NetworkPolicies + PSA. Hard multi-tenancy adds
sandboxed runtimes, dedicated nodes (taints) or separate clusters/virtual clusters.

## 4.6 – Harden an insecure workload
Problems: `privileged: true`, `runAsUser: 0` (root), `hostPID: true`, `hostPath: /` mounted, secret
as env var, no seccomp profile, capabilities not dropped, privilege escalation allowed, image runs as
root, ServiceAccount token mounted.
```bash
kubectl label ns payments pod-security.kubernetes.io/enforce=restricted
```
```yaml
apiVersion: apps/v1
kind: Deployment
metadata: {name: gateway, namespace: payments}
spec:
  replicas: 1
  selector: {matchLabels: {app: gateway}}
  template:
    metadata: {labels: {app: gateway}}
    spec:
      automountServiceAccountToken: false
      securityContext:
        runAsNonRoot: true
        runAsUser: 101
        seccompProfile: {type: RuntimeDefault}
      containers:
        - name: gateway
          image: nginxinc/nginx-unprivileged:1.27-alpine
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities: {drop: ["ALL"]}
          volumeMounts:
            - {name: secrets, mountPath: /run/secrets/gateway, readOnly: true}
            - {name: tmp, mountPath: /tmp}
            - {name: cache, mountPath: /var/cache/nginx}
      volumes:
        - name: secrets
          secret: {secretName: payment-gateway, defaultMode: 0400, items: [{key: api-key, path: api-key}]}
        - {name: tmp, emptyDir: {}}
        - {name: cache, emptyDir: {}}
```
`kubectl replace --force -f gateway.yaml` (or delete + apply) – the old pod stays otherwise.

## 4.7 – Pod-to-pod encryption with Istio
```bash
kubectl create ns mesh && kubectl label ns mesh istio-injection=enabled
kubectl -n mesh create deploy httpbin --image=kennethreitz/httpbin && kubectl -n mesh expose deploy httpbin --port=80
kubectl -n mesh create deploy sleep --image=curlimages/curl -- sleep infinity
kubectl create ns plain && kubectl -n plain create deploy sleep --image=curlimages/curl -- sleep infinity
```
```yaml
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata: {name: default, namespace: mesh}
spec:
  mtls: {mode: STRICT}
```
```bash
kubectl -n mesh exec deploy/sleep -c curl -- curl -s -o /dev/null -w '%{http_code}\n' http://httpbin.mesh/get    # 200
kubectl -n plain exec deploy/sleep -- curl -s -m 5 http://httpbin.mesh/get || echo blocked                     # reset/blocked
```
**Cilium:** `helm upgrade cilium cilium/cilium --set encryption.enabled=true --set encryption.type=wireguard`
encrypts all pod-to-pod traffic between nodes transparently (no sidecars, no mTLS identities).
