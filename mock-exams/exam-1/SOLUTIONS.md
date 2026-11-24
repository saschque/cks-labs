# CKS Mock Exam 1 – Solutions

## Task 1 – NetworkPolicies
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: default-deny, namespace: m1-web}
spec:
  podSelector: {}
  policyTypes: [Ingress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: db-access, namespace: m1-web}
spec:
  podSelector: {matchLabels: {app: db}}
  policyTypes: [Ingress]
  ingress:
    - from: [{podSelector: {matchLabels: {app: backend}}}]
      ports: [{protocol: TCP, port: 80}]
```
```bash
kubectl -n m1-web exec backend -- wget -qO- -T 3 db | head -1     # works
kubectl -n m1-web exec frontend -- wget -qO- -T 3 db              # times out
```

## Task 2 – Ingress with TLS
```bash
kubectl -n m1-web create secret tls m1-tls --cert=/tmp/m1-tls.crt --key=/tmp/m1-tls.key
kubectl -n m1-web create ingress m1-ing --rule="m1.cks.lab/=web:80,tls=m1-tls"
curl -sk --resolve m1.cks.lab:30443:127.0.0.1 https://m1.cks.lab:30443/ | head -3
```

## Task 3 – CIS benchmark
```bash
mkdir -p /root/backup   # on the node: docker exec -it cks-control-plane bash
cp /etc/kubernetes/manifests/kube-{controller-manager,scheduler}.yaml /root/backup/
sed -i 's/- kube-controller-manager$/- kube-controller-manager\n    - --profiling=false/' /etc/kubernetes/manifests/kube-controller-manager.yaml
sed -i 's/- kube-scheduler$/- kube-scheduler\n    - --profiling=false/' /etc/kubernetes/manifests/kube-scheduler.yaml
```
(or add the line by hand under `command:`). Wait for `kubectl -n kube-system get pods` to show both
`Running` again. Re-run kube-bench to confirm (`kube-bench run --targets master --check 1.3.2,1.4.1`).

## Task 4 – RBAC
```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: ci-role, namespace: m1-ci}
rules:
  - apiGroups: [""]
    resources: ["pods"]
    verbs: ["get", "list", "watch"]
  - apiGroups: ["apps"]
    resources: ["deployments"]
    verbs: ["create", "update", "patch"]
```
```bash
kubectl auth can-i --list -n m1-ci --as=system:serviceaccount:m1-ci:m1-ci
```

## Task 5 – ServiceAccount tokens
```bash
kubectl -n m1-ci patch sa m1-ci -p '{"automountServiceAccountToken": false}'
kubectl -n m1-ci get pod runner -o yaml > /tmp/runner.yaml
# edit /tmp/runner.yaml: remove the kube-api-access-* volume + volumeMount, status, uid, resourceVersion
kubectl -n m1-ci replace --force -f /tmp/runner.yaml
```
The exported YAML still contains the injected `kube-api-access-*` volume – if you keep it, the token
is mounted again. Simplest: write a fresh minimal pod spec with the same name, image, command and SA.

## Task 6 – Anonymous access
```bash
kubectl get clusterrolebindings -o json | jq -r '.items[] | select(any(.subjects[]?; .name=="system:anonymous" or .name=="system:unauthenticated")) | .metadata.name'
kubectl get rolebindings -A -o json | jq -r '.items[] | select(any(.subjects[]?; .name=="system:anonymous" or .name=="system:unauthenticated")) | "\(.metadata.namespace)/\(.metadata.name)"'
echo m1-anon-view > /tmp/m1-anon.txt && kubectl delete clusterrolebinding m1-anon-view
```
The kubeadm default `system:public-info-viewer` binding is expected – leave it.

## Task 7 – Seccomp
```yaml
apiVersion: v1
kind: Pod
metadata: {name: hardened, namespace: m1-web}
spec:
  securityContext:
    seccompProfile: {type: RuntimeDefault}
  containers:
    - name: web
      image: nginx:1.27-alpine
      securityContext: {allowPrivilegeEscalation: false}
```

## Task 8 – Host footprint
```bash
docker exec cks-worker sh -c 'ss -ltnp | grep 5555'          # → users:(("nc",pid=...))
docker exec cks-worker sh -c 'cat /proc/<pid>/cgroup'        # → pod UID / container ID
kubectl get pods -A -o json | jq -r '.items[] | select(.spec.hostNetwork) | "\(.metadata.namespace)/\(.metadata.name)"'
kubectl -n m1-legacy get pod <pod> -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}'
echo m1-legacy/daemonset/telemetry > /tmp/m1-port.txt
kubectl -n m1-legacy delete ds telemetry
```

## Task 9 – Pod Security Standards
```bash
kubectl label ns m1-secure pod-security.kubernetes.io/enforce=restricted
```
```yaml
# kubectl -n m1-secure edit deploy app
    spec:
      securityContext:
        runAsNonRoot: true
        seccompProfile: {type: RuntimeDefault}
      containers:
        - name: web
          image: nginxinc/nginx-unprivileged:1.27-alpine
          securityContext:
            allowPrivilegeEscalation: false
            capabilities: {drop: ["ALL"]}
```
The old pod keeps running after labeling (PSA only checks new pods) – the rollout creates
compliant ones. `kubectl -n m1-secure get rs` / `describe rs` shows rejected pods.

## Task 10 – Secrets
```yaml
apiVersion: v1
kind: Pod
metadata: {name: consumer, namespace: m1-app}
spec:
  containers:
    - name: c
      image: busybox:1.36
      command: ["sleep", "infinity"]
      volumeMounts: [{name: api, mountPath: /etc/api, readOnly: true}]
  volumes:
    - name: api
      secret: {secretName: api-creds}
```
`kubectl replace --force -f consumer.yaml` – env and volumes of a running pod can't be changed.

## Task 11 – RuntimeClass
```yaml
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata: {name: m1-sandbox}
handler: runsc
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: isolated, namespace: m1-app}
spec:
  replicas: 1
  selector: {matchLabels: {app: isolated}}
  template:
    metadata: {labels: {app: isolated}}
    spec:
      runtimeClassName: m1-sandbox
      containers: [{name: web, image: "nginx:1.27-alpine"}]
```

## Task 12 – Image scanning
```bash
for i in $(kubectl -n m1-images get pods -o jsonpath='{.items[*].spec.containers[*].image}'); do
  echo "$i $(trivy image -q --severity CRITICAL --format json $i | jq '[.Results[]?.Vulnerabilities[]?] | length')"
done
kubectl -n m1-images delete pod legacy-web legacy-cache     # whatever your scan shows with > 0
```

## Task 13 – Admission policy
```yaml
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicy
metadata: {name: m1-no-latest}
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
        object.spec.containers.all(c, !c.image.endsWith(':latest') &&
          (c.image.contains('@') || c.image.split('/')[c.image.split('/').size() - 1].contains(':')))
      message: "Images must use a pinned tag (not :latest) or a digest."
---
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata: {name: m1-no-latest}
spec:
  policyName: m1-no-latest
  validationActions: [Deny]
  matchResources:
    namespaceSelector: {matchLabels: {m1-policy: enforced}}
```
```bash
kubectl label ns m1-app m1-policy=enforced
```
Checking only the last path segment for `:` avoids being fooled by a registry port (`localhost:5001/nginx`).

## Task 14 – Dockerfile
```dockerfile
FROM node:22-alpine
WORKDIR /app
COPY . .
RUN npm install
EXPOSE 3000
USER node
CMD ["node", "server.js"]
```

## Task 15 – Falco
```bash
kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=10m | grep -i 'sensitive file'
# ... k8s_ns=m1-runtime k8s_pod_name=reporter-xxxxx
echo reporter > /tmp/m1-falco.txt && kubectl -n m1-runtime scale deploy reporter --replicas=0
```

## Task 16 – Audit logging
```bash
docker exec -i cks-control-plane tee /etc/kubernetes/audit/m1-policy.yaml <<'EOF'
apiVersion: audit.k8s.io/v1
kind: Policy
omitStages: ["RequestReceived"]
rules:
  - level: Metadata
    resources:
      - group: ""
        resources: ["secrets", "configmaps"]
  - level: Request
    namespaces: ["m1-app"]
    verbs: ["create", "update", "patch", "delete"]
    resources:
      - group: "apps"
        resources: ["deployments"]
  - level: None
EOF
docker exec cks-control-plane cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak
docker exec cks-control-plane sed -i 's#--audit-policy-file=.*#--audit-policy-file=/etc/kubernetes/audit/m1-policy.yaml#' /etc/kubernetes/manifests/kube-apiserver.yaml
until kubectl get --raw /readyz >/dev/null 2>&1; do sleep 3; done
```
`/etc/kubernetes/audit` is already mounted into the API server (from `setup/audit`), so no new volume
is needed – on a real kubeadm cluster check the `hostPath` volumes first.

## Task 17 – Immutability
```yaml
# kubectl -n m1-runtime edit deploy frontend
      containers:
        - name: web
          image: nginxinc/nginx-unprivileged:1.27-alpine
          securityContext:
            readOnlyRootFilesystem: true
            allowPrivilegeEscalation: false
          volumeMounts:
            - {name: tmp, mountPath: /tmp}
            - {name: cache, mountPath: /var/cache/nginx}
      volumes:
        - {name: tmp, emptyDir: {}}
        - {name: cache, emptyDir: {}}
```
