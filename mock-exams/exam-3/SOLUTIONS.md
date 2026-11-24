# CKS Mock Exam 3 – Solutions

## Task 1 – Namespace-based NetworkPolicy
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: api-from-frontend, namespace: m3-shop}
spec:
  podSelector: {matchLabels: {app: api}}
  policyTypes: [Ingress]
  ingress:
    - from: [{namespaceSelector: {matchLabels: {team: frontend}}}]
      ports: [{protocol: TCP, port: 80}]
```
As soon as a pod is selected by an Ingress policy, everything not allowed is denied – no separate
default-deny is needed for `app=api`.

## Task 2 – TLS
```bash
openssl req -x509 -nodes -newkey rsa:2048 -days 365 -subj "/CN=shop.m3.lab" \
  -addext "subjectAltName=DNS:shop.m3.lab" -keyout /tmp/m3-shop.key -out /tmp/m3-shop.crt
kubectl -n m3-shop create secret tls shop-tls --cert=/tmp/m3-shop.crt --key=/tmp/m3-shop.key
kubectl -n m3-shop create ingress shop --rule="shop.m3.lab/=api:80,tls=shop-tls"
```

## Task 3 – API server CIS settings
```bash
docker exec cks-control-plane cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak
docker exec -it cks-control-plane vi /etc/kubernetes/manifests/kube-apiserver.yaml
```
```yaml
    - --profiling=false
    - --audit-log-maxage=30
    - --audit-log-maxbackup=10
    - --audit-log-maxsize=100
```
The cluster setup already sets the audit flags (via kubeadm `extraArgs`) – **change** the existing
lines, don't add duplicates. Then `until kubectl get --raw /readyz; do sleep 3; done`.
If the API server doesn't come back: `crictl ps -a | grep apiserver`, `crictl logs <id>`, or
`/var/log/pods/kube-system_kube-apiserver-*`.

## Task 4 – Node read access
```bash
kubectl create clusterrole m3-node-reader --verb=get,list,watch --resource=nodes
kubectl create clusterrolebinding m3-node-reader --clusterrole=m3-node-reader --group=m3-ops
```

## Task 5 – Privilege escalation via RBAC
```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: intern, namespace: m3-shop}
rules:
  - apiGroups: [""]
    resources: ["pods", "pods/log"]
    verbs: ["get", "list"]
```
`kubectl apply -f` (or `kubectl edit role intern`). RBAC prevents escalation via `escalate`/`bind`
checks, but anyone who can edit Roles **and** RoleBindings in a namespace can bind any ClusterRole
they already hold – and with `*` on roles they can grant themselves everything in the namespace.

## Task 6 – Dedicated ServiceAccount
```bash
kubectl -n m3-shop create sa api
kubectl -n m3-shop patch deploy api -p '{"spec":{"template":{"spec":{"serviceAccountName":"api","automountServiceAccountToken":false}}}}'
```
(Alternatively set `automountServiceAccountToken: false` on the ServiceAccount.)

## Task 7 – Seccomp audit profile
```yaml
apiVersion: v1
kind: Pod
metadata: {name: logged, namespace: m3-sys}
spec:
  securityContext:
    seccompProfile: {type: Localhost, localhostProfile: profiles/audit.json}
  containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]
```
The logged syscalls show up in the node's kernel log / `/var/log/syslog` (`type=SECCOMP`).

## Task 8 – Host namespaces
```bash
kubectl -n m3-sys get pods -o json | jq -r '.items[] | select(.spec.hostNetwork or .spec.hostPID or .spec.hostIPC) | .metadata.name' | tee /tmp/m3-hostns.txt
kubectl -n m3-sys delete pod $(cat /tmp/m3-hostns.txt)
```

## Task 9 – Pod Security baseline
```bash
kubectl label ns m3-batch pod-security.kubernetes.io/enforce=baseline pod-security.kubernetes.io/warn=restricted
kubectl -n m3-batch patch deploy job-runner --type=json -p '[{"op":"replace","path":"/spec/template/spec/volumes/0","value":{"name":"work","emptyDir":{}}}]'
```
`hostPath` volumes are forbidden by `baseline`. After labeling, the existing pod keeps running –
the new ReplicaSet's pods are checked.

## Task 10 – mTLS
```bash
kubectl create ns m3-mesh && kubectl label ns m3-mesh istio-injection=enabled
```
```yaml
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata: {name: default, namespace: m3-mesh}
spec:
  mtls: {mode: STRICT}
```
A PeerAuthentication named `default` without selector in `istio-system` would apply mesh-wide.

## Task 11 – Sandboxed runtime scheduling
```bash
kubectl label node cks-worker2 sandbox=gvisor
```
```yaml
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata: {name: m3-gvisor}
handler: runsc
scheduling:
  nodeSelector: {sandbox: gvisor}
---
apiVersion: v1
kind: Pod
metadata: {name: sandboxed, namespace: m3-other}
spec:
  runtimeClassName: m3-gvisor
  containers: [{name: web, image: "nginx:1.27-alpine"}]
```
The RuntimeClass admission controller merges `scheduling.nodeSelector` (and tolerations) into the
pod – check `kubectl get pod sandboxed -o yaml | grep -A1 nodeSelector`.

## Task 12 – Scan an image list
```bash
while read -r img; do
  n=$(trivy image -q --severity CRITICAL --format json "$img" | jq '[.Results[]?.Vulnerabilities[]?] | length')
  echo "$img $n"; [[ $n -eq 0 ]] && echo "$img" >> /tmp/m3-safe.txt
done < /tmp/m3-images.txt
```

## Task 13 – Images by digest
```yaml
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicy
metadata: {name: m3-digest}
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
        .all(c, c.image.contains('@sha256:'))
      message: "Images must be referenced by digest."
---
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata: {name: m3-digest}
spec:
  policyName: m3-digest
  validationActions: [Deny]
  matchResources:
    namespaceSelector: {matchLabels: {m3-digest: required}}
```
```bash
kubectl label ns m3-shop m3-digest=required
D=$(kubectl -n m3-shop get pod -l app=api -o jsonpath='{.items[0].status.containerStatuses[0].imageID}')   # docker.io/library/nginx@sha256:...
kubectl -n m3-shop set image deploy/api c="$D"
```
The `imageID` of a running container is the resolved digest – an easy source for pinning.
(`docker buildx imagetools inspect nginx:1.27-alpine` or `crane digest` work too.)

## Task 14 – KubeLinter
```bash
docker run --rm -v /tmp:/w stackrox/kube-linter lint /w/m3-deploy.yaml
```
```yaml
apiVersion: apps/v1
kind: Deployment
metadata: {name: reports, namespace: m3-shop}
spec:
  replicas: 1
  selector: {matchLabels: {app: reports}}
  template:
    metadata: {labels: {app: reports}}
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 101
      containers:
        - name: reports
          image: nginxinc/nginx-unprivileged:1.27-alpine
          securityContext:
            privileged: false
            readOnlyRootFilesystem: true
            allowPrivilegeEscalation: false
```
```bash
docker run --rm -v /tmp:/w stackrox/kube-linter lint --include latest-tag,privileged-container,run-as-non-root,no-read-only-root-fs /w/m3-deploy.yaml
```

## Task 15 – Falco output
```bash
helm upgrade falco falcosecurity/falco -n falco --reuse-values --set falco.json_output=true
kubectl -n falco rollout status ds/falco
kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=5m | grep '^{' | \
  jq -r 'select(.rule | test("ensitive")) | .output_fields["k8s.pod.name"]' | sort -u
kubectl -n m3-runtime get pod -l app=auditor -o name | cut -d/ -f2 > /tmp/m3-falco.txt
```
On a host installation: `json_output: true` in `/etc/falco/falco.yaml`, then restart Falco.

## Task 16 – Who exec'd into the vault?
```bash
LOG="docker exec cks-control-plane cat /var/log/kubernetes/audit/audit.log"
$LOG | jq -r 'select(.objectRef.subresource=="exec" and .objectRef.name=="vault") | "\(.impersonatedUser.username // .user.username) \(.requestURI)"' | sort -u
# system:serviceaccount:m3-runtime:debugger /api/v1/namespaces/m3-runtime/pods/vault/exec?command=cat&command=%2Fvault%2Froot-token&...
echo system:serviceaccount:m3-runtime:debugger > /tmp/m3-exec-user.txt
echo /vault/root-token > /tmp/m3-exec-file.txt
kubectl -n m3-runtime edit role debugger      # remove the pods/exec rule
```
The command is URL-encoded in `requestURI` (`%2F` = `/`). The audit log never shows what happened
**inside** the exec session – that's what Falco is for.

## Task 17 – Immutability
```bash
kubectl -n m3-runtime get deploy -o json | jq -r '.items[] | select(any(.spec.template.spec.containers[];
  .securityContext.readOnlyRootFilesystem != true)) | .metadata.name' > /tmp/m3-mutable.txt
kubectl -n m3-runtime delete deploy toolbox
```
