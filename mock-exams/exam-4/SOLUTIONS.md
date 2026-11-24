# CKS Mock Exam 4 – Solutions

## Task 1 – Default deny with DNS
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: deny-all, namespace: m4-pay}
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-dns, namespace: m4-pay}
spec:
  podSelector: {}
  policyTypes: [Egress]
  egress:
    - to:
        - namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: kube-system}}
          podSelector: {matchLabels: {k8s-app: kube-dns}}
      ports:
        - {protocol: UDP, port: 53}
        - {protocol: TCP, port: 53}
```
`namespaceSelector` and `podSelector` in the **same** list item = AND. As two items they would mean
"all of kube-system OR every kube-dns pod anywhere".

## Task 2 – Kubelet read-only port
```bash
docker exec -it cks-worker bash
sed -i 's/^readOnlyPort:.*/readOnlyPort: 0/' /var/lib/kubelet/config.yaml
systemctl restart kubelet
curl -s -m 3 localhost:10255/pods || echo closed
```
The read-only port serves pod and node data without any authentication.

## Task 3 – Admission plugin
```bash
docker exec cks-control-plane cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak
docker exec cks-control-plane sed -i 's/--enable-admission-plugins=NodeRestriction$/--enable-admission-plugins=NodeRestriction,AlwaysPullImages/' \
  /etc/kubernetes/manifests/kube-apiserver.yaml
until kubectl get --raw /readyz >/dev/null 2>&1; do sleep 3; done
kubectl run test --image=busybox:1.36 --dry-run=server -o jsonpath='{.spec.containers[0].imagePullPolicy}'   # Always
```
`AlwaysPullImages` makes sure a pod can only use a private image if its credentials allow pulling it
– otherwise any pod on the node could use the cached image.

## Task 4 – ServiceAccount tokens
```bash
kubectl -n m4-ci delete secret pipeline-token
kubectl -n m4-ci create token pipeline --duration=1h > /tmp/m4-token.txt
cut -d. -f2 /tmp/m4-token.txt | base64 -d 2>/dev/null | jq '{sub, exp, iat}'
```
Bound tokens are short-lived, audience-bound and invalidated when the pod/ServiceAccount is deleted.
Legacy secret-based tokens never expire.

## Task 5 – Who can delete secrets?
```bash
for sa in $(kubectl -n m4-ci get sa -o jsonpath='{.items[*].metadata.name}'); do
  [[ $(kubectl auth can-i delete secrets -n m4-ci --as=system:serviceaccount:m4-ci:$sa) == yes ]] && echo $sa
done | tee /tmp/m4-secret-deleters.txt       # builder, releaser
kubectl -n m4-ci edit role builder           # secrets: verbs ["get", "list"]
```
`releaser` gets the permission via the ClusterRole `edit` – the task only asks to change `builder`.
`kubectl who-can` (krew plugin `who-can`) answers the same question the other way round.

## Task 6 – Default ServiceAccounts
```bash
for ns in m4-pay m4-ci; do kubectl -n $ns patch sa default -p '{"automountServiceAccountToken": false}'; done
```

## Task 7 – Capabilities
```yaml
apiVersion: v1
kind: Pod
metadata: {name: net-tool, namespace: m4-sys}
spec:
  containers:
    - name: c
      image: busybox:1.36
      command: ["sleep", "infinity"]
      securityContext:
        allowPrivilegeEscalation: false
        capabilities:
          drop: ["ALL"]
          add: ["NET_ADMIN"]
```

## Task 8 – Runtime socket
```bash
kubectl -n m4-sys get pods -o json | jq -r '.items[] | select(any(.spec.volumes[]?; .hostPath.path // "" | test("sock"))) | .metadata.name'
echo image-cleaner > /tmp/m4-socket.txt && kubectl -n m4-sys delete pod image-cleaner
```

## Task 9 – Pod Security restricted
```bash
kubectl label ns m4-pay pod-security.kubernetes.io/enforce=restricted
```
```yaml
# kubectl -n m4-pay edit deploy pay-api
    spec:
      serviceAccountName: pay-api
      securityContext:
        runAsNonRoot: true
        seccompProfile: {type: RuntimeDefault}
      containers:
        - name: api
          image: nginxinc/nginx-unprivileged:1.27-alpine
          securityContext:
            allowPrivilegeEscalation: false
            capabilities: {drop: ["ALL"]}
```

## Task 10 – Least-privilege secret access
```bash
kubectl -n m4-pay create role stripe-reader --verb=get --resource=secrets --resource-name=stripe
kubectl -n m4-pay create rolebinding stripe-reader --role=stripe-reader --serviceaccount=m4-pay:pay-api
```
`resourceNames` can't restrict `list`/`watch` collections or `create` – that's why only `get` is granted.

## Task 11 – Dedicated tenant node
```bash
kubectl taint node cks-worker2 tenant=m4:NoSchedule
kubectl label node cks-worker2 tenant=m4
```
```yaml
apiVersion: apps/v1
kind: Deployment
metadata: {name: tenant-app, namespace: m4-tenant}
spec:
  replicas: 2
  selector: {matchLabels: {app: tenant-app}}
  template:
    metadata: {labels: {app: tenant-app}}
    spec:
      nodeSelector: {tenant: m4}
      tolerations:
        - {key: tenant, operator: Equal, value: m4, effect: NoSchedule}
      containers: [{name: web, image: "nginx:1.27-alpine"}]
```
The taint keeps others **off** the node, the nodeSelector keeps the tenant **on** it – you need both.

## Task 12 – Vulnerable Deployments
```bash
for d in $(kubectl -n m4-supply get deploy -o name); do
  img=$(kubectl -n m4-supply get $d -o jsonpath='{.spec.template.spec.containers[0].image}')
  n=$(trivy image -q --severity CRITICAL --format json "$img" | jq '[.Results[]?.Vulnerabilities[]?] | length')
  echo "$d $img $n"; [[ $n -gt 0 ]] && kubectl -n m4-supply scale $d --replicas=0
done
```

## Task 13 – Dockerfile misconfigurations
```bash
trivy config /tmp/m4-Dockerfile
```
```dockerfile
FROM python:3.12-slim
COPY requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt
COPY app.py /app/
EXPOSE 8000
USER 10001
CMD ["python", "/app/app.py"]
```
Trivy findings include: `:latest` tag (DS001), running as root / no `USER` (DS002), port 22 exposed
(DS004), `ADD` instead of `COPY` (DS005) and missing `HEALTHCHECK` (DS026, low).

## Task 14 – Image signing
```bash
docker tag busybox:1.36 localhost:5001/m4-app:1.0 && docker push localhost:5001/m4-app:1.0
cd /tmp && COSIGN_PASSWORD="" cosign generate-key-pair --output-key-prefix m4-cosign
DIGEST=$(docker inspect --format '{{index .RepoDigests 0}}' localhost:5001/m4-app:1.0)
COSIGN_PASSWORD="" cosign sign --key /tmp/m4-cosign.key --tlog-upload=false --allow-insecure-registry -y "$DIGEST"
cosign verify --key /tmp/m4-cosign.pub --insecure-ignore-tlog --allow-insecure-registry localhost:5001/m4-app:1.0
```
Always sign the digest, not the tag – tags can be moved to another image.

## Task 15 – Falco rule
```yaml
# /tmp/m4-falco.yaml
customRules:
  m4-rules.yaml: |-
    - rule: M4 write below binary dir
      desc: A file below a binary directory was opened for writing in a container
      condition: >
        open_write and container and
        (fd.directory in (/bin, /sbin, /usr/bin, /usr/sbin) or fd.name startswith /usr/bin/ or fd.name startswith /bin/)
      output: "%evt.time %k8s.pod.name %proc.name %fd.name"
      priority: ERROR
```
```bash
helm upgrade falco falcosecurity/falco -n falco --reuse-values -f /tmp/m4-falco.yaml
```
`open_write` is a macro from the default rules (`evt.type in (open,openat,openat2) and evt.is_open_write=true and fd.typechar='f'…`).

## Task 16 – Deleted Deployment
```bash
LOG="docker exec cks-control-plane cat /var/log/kubernetes/audit/audit.log"
$LOG | jq -r 'select(.objectRef.resource=="deployments" and .objectRef.name=="ledger" and .verb=="delete")
  | "\(.stageTimestamp) user=\(.user.username) as=\(.impersonatedUser.username // "-")"'
echo m4-contractor > /tmp/m4-deleter.txt
kubectl -n m4-ledger delete rolebinding contractor
$LOG | jq -c 'select(.objectRef.resource=="deployments" and .objectRef.name=="ledger" and .verb=="create" and .stage=="ResponseComplete") | .requestObject' \
  | tail -1 | jq 'del(.metadata.annotations, .metadata.resourceVersion, .metadata.uid, .status)' > /tmp/ledger.json
kubectl create -f /tmp/ledger.json
```
For a `create` POST the `objectRef.name` can be empty in older versions – then filter by
`.requestObject.metadata.name=="ledger"`. The setup policy logs creations at level `Request`, so the
full submitted object is in the log. Deletions carry no body – which is why you need the create event.

## Task 17 – Drift
```bash
kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=5m | grep 'usr/bin'
echo updater > /tmp/m4-drift.txt && kubectl -n m4-runtime scale deploy updater --replicas=0
```
```yaml
# kubectl -n m4-runtime edit deploy cache
      containers:
        - name: redis
          image: redis:7.4-alpine
          securityContext: {readOnlyRootFilesystem: true}
          volumeMounts: [{name: data, mountPath: /data}]
      volumes: [{name: data, emptyDir: {}}]
```
