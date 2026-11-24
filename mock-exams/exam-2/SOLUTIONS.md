# CKS Mock Exam 2 – Solutions

## Task 1 – Egress NetworkPolicy
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: m2-no-metadata, namespace: m2-crawl}
spec:
  podSelector: {matchLabels: {app: crawler}}
  policyTypes: [Egress]
  egress:
    - to:
        - ipBlock:
            cidr: 0.0.0.0/0
            except: ["169.254.169.254/32"]
```

## Task 2 – Verify binaries
```bash
cd /tmp/m2-bin && sha512sum -c /tmp/m2-SHA512SUMS
# kube-proxy: FAILED
rm kube-proxy && echo kube-proxy > /tmp/m2-tampered.txt
```
Manually: `sha512sum kube-proxy` and compare with the line in the list (or with the value on the
release page).

## Task 3 – Exposed service
```bash
kubectl -n m2-admin patch svc dashboard --type=json \
  -p '[{"op":"replace","path":"/spec/type","value":"ClusterIP"},{"op":"remove","path":"/spec/ports/0/nodePort"}]'
```
(or `kubectl edit`: set `type: ClusterIP` and delete `nodePort`).

## Task 4 – Kubelet
```bash
docker exec -it cks-worker2 bash
vi /var/lib/kubelet/config.yaml
```
```yaml
authentication:
  anonymous:
    enabled: false
  webhook:
    enabled: true
authorization:
  mode: Webhook
```
```bash
systemctl restart kubelet && systemctl status kubelet --no-pager
```
On kubeadm nodes, also check `/etc/systemd/system/kubelet.service.d/10-kubeadm.conf` and
`/var/lib/kubelet/kubeadm-flags.env` – flags there override the config file.

## Task 5 – Excessive permissions
```bash
kubectl delete clusterrolebinding m2-deployer-admin
kubectl -n m2-tools create rolebinding deployer-edit --clusterrole=edit --serviceaccount=m2-tools:deployer
```
Find such bindings: `kubectl get clusterrolebindings -o json | jq -r '.items[] | select(.roleRef.name=="cluster-admin") | "\(.metadata.name) \(.subjects)"'`

## Task 6 – User certificate
```bash
cat <<EOF | kubectl apply -f -
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata: {name: m2-dev}
spec:
  request: $(base64 -w0 < /tmp/m2-dev.csr)
  signerName: kubernetes.io/kube-apiserver-client
  expirationSeconds: 86400
  usages: ["client auth"]
EOF
kubectl certificate approve m2-dev
kubectl get csr m2-dev -o jsonpath='{.status.certificate}' | base64 -d > /tmp/m2-dev.crt
kubectl -n m2-tools create role m2-dev --verb=get,list --resource=pods
kubectl -n m2-tools create rolebinding m2-dev --role=m2-dev --user=m2-dev
```

## Task 7 – Privileged workload
```yaml
# kubectl -n m2-sys edit deploy agent  (remove hostPID, volumes, volumeMounts)
    spec:
      containers:
        - name: agent
          image: busybox:1.36
          command: ["sleep", "infinity"]
          securityContext:
            privileged: false
            allowPrivilegeEscalation: false
            capabilities: {drop: ["ALL"]}
```

## Task 8 – Seccomp localhost profile
```yaml
apiVersion: v1
kind: Pod
metadata: {name: no-chmod, namespace: m2-sys}
spec:
  securityContext:
    seccompProfile:
      type: Localhost
      localhostProfile: profiles/deny-chmod.json
  containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]
```
```bash
kubectl -n m2-sys exec no-chmod -- chmod 777 /tmp     # chmod: /tmp: Operation not permitted
```
The path is relative to the kubelet seccomp root (`/var/lib/kubelet/seccomp`). A missing profile
leaves the pod in `CreateContainerError`.

## Task 9 – Encryption at rest
```bash
KEY=$(head -c 32 /dev/urandom | base64)
docker exec cks-control-plane mkdir -p /etc/kubernetes/enc
docker exec -i cks-control-plane tee /etc/kubernetes/enc/m2.yaml <<EOF
apiVersion: apiserver.config.k8s.io/v1
kind: EncryptionConfiguration
resources:
  - resources: ["secrets"]
    providers:
      - aesgcm:
          keys:
            - name: key1
              secret: $KEY
      - identity: {}
EOF
docker exec cks-control-plane cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak
docker exec -it cks-control-plane vi /etc/kubernetes/manifests/kube-apiserver.yaml
#   - --encryption-provider-config=/etc/kubernetes/enc/m2.yaml
#   volumeMounts: - {name: enc, mountPath: /etc/kubernetes/enc, readOnly: true}
#   volumes:      - {name: enc, hostPath: {path: /etc/kubernetes/enc, type: DirectoryOrCreate}}
until kubectl get --raw /readyz >/dev/null 2>&1; do sleep 3; done
kubectl -n m2-app get secret db-pass -o json | kubectl replace -f -
kubectl -n kube-system exec etcd-cks-control-plane -- etcdctl --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt --key=/etc/kubernetes/pki/etcd/server.key \
  get /registry/secrets/m2-app/db-pass | head -c 40; echo     # k8s:enc:aesgcm:v1:key1:
```
`aesgcm` keys must be 16, 24 or 32 bytes and rotated often (nonce reuse risk) – `kms` v2 is the
recommended production choice.

## Task 10 – Multi-tenancy
```bash
kubectl create ns m2-tenant
kubectl label ns m2-tenant pod-security.kubernetes.io/enforce=baseline
kubectl -n m2-tenant create quota tenant-quota --hard=pods=10
```
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: same-ns, namespace: m2-tenant}
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress: [{from: [{podSelector: {}}]}]
```

## Task 11 – Harden a pod
```yaml
apiVersion: v1
kind: Pod
metadata: {name: worker, namespace: m2-app}
spec:
  automountServiceAccountToken: false
  securityContext:
    runAsUser: 1000
    runAsGroup: 3000
    runAsNonRoot: true
  containers:
    - name: c
      image: busybox:1.36
      command: ["sleep", "infinity"]
      securityContext:
        allowPrivilegeEscalation: false
        capabilities: {drop: ["ALL"]}
```
`kubectl replace --force -f worker.yaml`

## Task 12 – kubesec
```bash
docker run -i kubesec/kubesec:v2 scan /dev/stdin < /tmp/m2-pod.yaml | jq '.[0].score' > /tmp/m2-kubesec.txt
```
Remove `hostNetwork`, `privileged` and the added capabilities, then add hardening:
```yaml
apiVersion: v1
kind: Pod
metadata: {name: scanner, namespace: m2-supply}
spec:
  containers:
    - name: scanner
      image: nginx:1.27-alpine
      securityContext:
        allowPrivilegeEscalation: false
        capabilities: {drop: ["ALL"], add: ["CHOWN", "SETUID", "SETGID", "NET_BIND_SERVICE"]}
      resources:
        requests: {cpu: 50m, memory: 32Mi}
        limits: {cpu: 200m, memory: 128Mi}
```
```bash
docker run -i kubesec/kubesec:v2 scan /dev/stdin < /tmp/m2-pod.yaml | jq '.[0].scoring.critical'   # null / []
kubectl apply -f /tmp/m2-pod.yaml
```
(The plain `nginx` image needs a few capabilities to start as root – with
`nginxinc/nginx-unprivileged` you could drop all of them.)

## Task 13 – Allowed registries
```yaml
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicy
metadata: {name: m2-registries}
spec:
  failurePolicy: Fail
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods"]
  validations:
    - expression: >-
        (object.spec.containers + (has(object.spec.initContainers) ? object.spec.initContainers : []))
        .all(c, c.image.startsWith('registry.k8s.io/') || c.image.startsWith('quay.io/'))
      message: "Only registry.k8s.io/ and quay.io/ images are allowed."
---
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata: {name: m2-registries}
spec:
  policyName: m2-registries
  validationActions: [Deny]
  matchResources:
    namespaceSelector: {matchLabels: {m2-registry: strict}}
```
```bash
kubectl label ns m2-prod m2-registry=strict
```

## Task 14 – SBOM
```bash
trivy image --format spdx-json -o /tmp/m2-alpine.spdx.json alpine:3.20
jq -r '.packages[] | select(.name=="busybox") | .versionInfo' /tmp/m2-alpine.spdx.json > /tmp/m2-busybox-version.txt
```

## Task 15 – Falco rule
```yaml
# /tmp/m2-falco.yaml
customRules:
  m2-rules.yaml: |-
    - rule: M2 netcat in container
      desc: netcat started inside a container
      condition: spawned_process and container and proc.name in (nc, ncat)
      output: "%evt.time %k8s.ns.name %k8s.pod.name %proc.cmdline"
      priority: CRITICAL
```
```bash
helm upgrade falco falcosecurity/falco -n falco --reuse-values -f /tmp/m2-falco.yaml
kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=2m | grep 'netcat'
```

## Task 16 – Audit investigation
```bash
LOG="docker exec cks-control-plane cat /var/log/kubernetes/audit/audit.log"
$LOG | jq -r 'select(.objectRef.resource=="secrets" and .objectRef.name=="m2-keys" and .verb=="get") | .impersonatedUser.username // .user.username' | sort -u
$LOG | jq -r 'select(.objectRef.resource=="configmaps" and .objectRef.namespace=="m2-tools" and .verb=="create") | "\(.impersonatedUser.username // .user.username) \(.objectRef.name)"' | sort -u
echo system:serviceaccount:m2-tools:ghost > /tmp/m2-intruder.txt
echo exfil > /tmp/m2-configmap.txt
kubectl -n m2-tools delete cm exfil
kubectl -n m2-tools delete rolebinding ghost
```
The setup used impersonation (`--as`): `.user` is the authenticated caller, `.impersonatedUser` the
identity the request ran as. The identity asked for here is the one that acted – the ServiceAccount.
Without impersonation, `.impersonatedUser` is missing and `.user` is the actor.

## Task 17 – Miner
```bash
kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=15m | grep -iE 'miner|3333'
for n in cks-worker cks-worker2; do docker exec $n ps -eo pid,comm,args | grep -E 'kdevtmpfsi' ; done
POD=$(kubectl -n m2-runtime get pod -l app=metrics -o jsonpath='{.items[0].metadata.name}')
echo "$POD,kdevtmpfsi" > /tmp/m2-miner.txt
kubectl -n m2-runtime scale deploy metrics --replicas=0
```
