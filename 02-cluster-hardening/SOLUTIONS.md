# Domain 2 – Solutions

> Only look after your own attempt!

## 2.1 – Least privilege for an application
```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: shop-app, namespace: shop}
rules:
  - apiGroups: [""]
    resources: ["configmaps"]
    verbs: ["get", "list", "watch"]
  - apiGroups: [""]
    resources: ["secrets"]
    resourceNames: ["shop-db"]
    verbs: ["get", "update", "patch"]
```
```bash
kubectl apply -f role.yaml        # replaces the rules
SA=system:serviceaccount:shop:shop-app
kubectl auth can-i list configmaps -n shop --as=$SA          # yes
kubectl auth can-i get secret/shop-db -n shop --as=$SA       # yes
kubectl auth can-i get secret/other -n shop --as=$SA         # no
kubectl auth can-i list secrets -n shop --as=$SA             # no (resourceNames doesn't cover list)
kubectl auth can-i delete pods -n shop --as=$SA              # no
```

## 2.2 – ServiceAccount defaults
```bash
kubectl -n shop create sa reports
kubectl -n shop patch sa reports -p '{"automountServiceAccountToken":false}'
kubectl -n shop set serviceaccount deploy reports reports
kubectl -n shop patch sa default -p '{"automountServiceAccountToken":false}'
kubectl -n shop exec deploy/reports -- ls /var/run/secrets/kubernetes.io/serviceaccount   # No such file or directory
```
`automountServiceAccountToken` in the pod spec overrides the ServiceAccount setting – set it on
both levels to be safe.

## 2.3 – Find dangerous bindings
```bash
kubectl get clusterrolebindings -o json | jq -r '
  .items[] | select(.roleRef.name=="cluster-admin") | .subjects[]?
  | select(.kind=="ServiceAccount") | "\(.namespace)/\(.name)"' | sort -u > /tmp/cluster-admin-sas.txt
kubectl delete clusterrolebinding helm-runner-admin
kubectl -n tools create rolebinding helm-runner-admin --clusterrole=admin --serviceaccount=tools:helm-runner
kubectl auth can-i create deploy -n tools --as=system:serviceaccount:tools:helm-runner      # yes
kubectl auth can-i create deploy -n default --as=system:serviceaccount:tools:helm-runner    # no
```

## 2.4 – Anonymous access
```bash
API=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
curl -sk $API/api/v1/namespaces/default/pods | head -5      # returns pods → anonymous has rights!
kubectl get clusterrolebindings,rolebindings -A -o json | jq -r '
  .items[] | select(any(.subjects[]?; .name=="system:anonymous" or .name=="system:unauthenticated"))
  | "\(.kind) \(.metadata.namespace // "-") \(.metadata.name)"'
kubectl delete clusterrolebinding public-read
curl -sk $API/api/v1/namespaces/default/pods | jq -r .reason        # Forbidden
```
kubeadm's liveness/readiness probes of the API server call `/livez` and `/readyz` without
credentials. With `--anonymous-auth=false`, these probes fail and the kubelet keeps restarting the
API server. Newer versions support an `AuthenticationConfiguration` that allows anonymous access
**only** for specific health endpoints – the recommended middle ground.

## 2.5 – Long-lived tokens
```bash
kubectl get secrets -A --field-selector type=kubernetes.io/service-account-token -o json | jq -r '
  .items[] | select(.metadata.namespace!="kube-system") | "\(.metadata.namespace)/\(.metadata.name)"' > /tmp/legacy-tokens.txt
while IFS=/ read ns name; do kubectl -n $ns delete secret $name; done < /tmp/legacy-tokens.txt
```
Use **bound, projected tokens**: the kubelet requests them via the TokenRequest API, they have an
audience, expire (default 1 h) and are invalidated when the pod is deleted. For external use:
`kubectl create token <sa> --duration=...`. Secret-based tokens never expire.

## 2.6 – Secure the kubelet API
```bash
IP=$(kubectl get node cks-worker -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}')
docker exec cks-control-plane curl -sk https://$IP:10250/pods | head -c 200     # pod list!
docker exec -it cks-worker bash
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
systemctl restart kubelet && exit
docker exec cks-control-plane curl -sk https://$IP:10250/pods      # Unauthorized
```
`Webhook` = the kubelet asks the API server (SubjectAccessReview) whether the caller may access
`nodes/proxy`, `nodes/log`, etc.

## 2.7 – Restrict the API server
```bash
docker exec cks-control-plane grep -E -- '--(authorization-mode|enable-admission-plugins|insecure-port|profiling|bind-address|advertise-address)' \
  /etc/kubernetes/manifests/kube-apiserver.yaml
cat > /tmp/apiserver.txt <<'EOF'
authorization_mode=Node,RBAC
node_restriction=yes
insecure_port=no
profiling=default
EOF
```
The insecure port was removed in Kubernetes 1.20. To limit reachability: `--bind-address` to the
internal IP, firewall/security groups on 6443, private API endpoints in managed clusters, and
`NodeRestriction` so kubelets can only modify their own Node/Pod objects.

## 2.8 – Upgrade Kubernetes (🖥 VM)
Same procedure as in the CKA labs (`kubeadm upgrade plan/apply`, drain, kubelet/kubectl upgrade,
uncordon; control plane first, one minor version at a time). The three most recent minor versions
are maintained, which gives each minor release roughly **14 months** of patch support (12 months
standard + 2 months upgrade period).
