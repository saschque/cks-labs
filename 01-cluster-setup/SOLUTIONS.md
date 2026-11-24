# Domain 1 – Solutions

> Only look after your own attempt!

## 1.1 – Default deny
```bash
kubectl create ns team-a
kubectl -n team-a run web --image=nginx:1.27 --labels=app=web
kubectl -n team-a run client --image=busybox:1.36 --labels=app=client -- sleep infinity
```
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: default-deny, namespace: team-a}
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-dns, namespace: team-a}
spec:
  podSelector: {}
  policyTypes: [Egress]
  egress:
    - to:
        - namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: kube-system}}
          podSelector: {matchLabels: {k8s-app: kube-dns}}
      ports: [{protocol: UDP, port: 53}, {protocol: TCP, port: 53}]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: client-to-web, namespace: team-a}
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
  ingress:
    - from: [{podSelector: {matchLabels: {app: client}}}]
      ports: [{protocol: TCP, port: 80}]
  egress:
    - to: [{podSelector: {matchLabels: {app: web}}}]
      ports: [{protocol: TCP, port: 80}]
```
(Splitting it into an ingress policy on `app=web` and an egress policy on `app=client` is cleaner.)
```bash
WEB=$(kubectl -n team-a get pod web -o jsonpath='{.status.podIP}')
kubectl -n team-a exec client -- wget -qO- -T 3 $WEB | head -3          # works
kubectl -n team-a exec client -- wget -qO- -T 3 https://kubernetes.default   # timeout
```

## 1.2 – Protect the node metadata endpoint
```bash
kubectl -n team-a run crawler --image=busybox:1.36 --labels=app=crawler -- sleep infinity
```
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: deny-metadata, namespace: team-a}
spec:
  podSelector: {matchLabels: {app: crawler}}
  policyTypes: [Egress]
  egress:
    - to:
        - ipBlock:
            cidr: 0.0.0.0/0
            except: [169.254.169.254/32]
```
NetworkPolicies are **additive (allow lists)**: this policy allows `crawler` egress to all IPs
except the metadata IP – it effectively overrides the egress part of `default-deny` for `crawler`.
In a real exam task, combine the `ipBlock` with the ports/destinations you actually need.
Note: `ipBlock` is meant for cluster-external IPs; pod IPs may also match it depending on the CNI.

## 1.3 – CIS benchmark with kube-bench
```bash
curl -sLO https://raw.githubusercontent.com/aquasecurity/kube-bench/main/job-master.yaml
curl -sLO https://raw.githubusercontent.com/aquasecurity/kube-bench/main/job-node.yaml
kubectl apply -f job-master.yaml -f job-node.yaml
kubectl logs job/kube-bench-master > /tmp/kb-master.txt
kubectl logs job/kube-bench-node | grep -E '^\[FAIL\]'
grep -E '^\[FAIL\]' /tmp/kb-master.txt | awk '{print $2}' > /tmp/kube-bench-fails.txt
grep -A3 -- '--profiling' /tmp/kb-master.txt        # remediation text
```
The job-master manifest pins the pod to a control-plane node via nodeSelector/tolerations – if it
stays `Pending` in kind, check that `node-role.kubernetes.io/control-plane` matches.
```bash
docker exec -it cks-control-plane bash
cd /etc/kubernetes/manifests
# add to the command list of each component:
#   - --profiling=false
vi kube-apiserver.yaml kube-controller-manager.yaml kube-scheduler.yaml
crictl ps        # wait until all three are running again
exit
kubectl delete job kube-bench-master && kubectl apply -f job-master.yaml
kubectl logs job/kube-bench-master | grep -i profiling        # [PASS]
```
Always edit the static pod manifests carefully – one typo and the API server doesn't start (keep a
copy outside the manifests directory!).

## 1.4 – Ingress with TLS
```bash
kubectl create ns web
kubectl -n web create deploy secure-web --image=nginx:1.27 && kubectl -n web expose deploy secure-web --port=80
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=secure.cks.lab" \
  -addext "subjectAltName=DNS:secure.cks.lab" -keyout /tmp/sec.key -out /tmp/sec.crt
kubectl -n web create secret tls secure-web-tls --cert=/tmp/sec.crt --key=/tmp/sec.key
```
```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: secure-web
  namespace: web
  annotations:
    traefik.ingress.kubernetes.io/router.entrypoints: websecure    # TLS entrypoint only
    traefik.ingress.kubernetes.io/router.tls: "true"
spec:
  ingressClassName: traefik
  tls:
    - hosts: [secure.cks.lab]
      secretName: secure-web-tls
  rules:
    - host: secure.cks.lab
      http:
        paths: [{path: /, pathType: Prefix, backend: {service: {name: secure-web, port: {number: 80}}}}]
```
```bash
curl -vk --resolve secure.cks.lab:30443:127.0.0.1 https://secure.cks.lab:30443/ 2>&1 | grep -E 'subject|<title>'
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: secure.cks.lab' localhost:30080/    # 404 – no plain HTTP
```
With ingress-nginx you would use `nginx.ingress.kubernetes.io/ssl-redirect: "true"` instead.

## 1.5 – Verify platform binaries
```bash
cd /tmp/cks-binaries
sha512sum -c SHA512SUMS 2>/dev/null | grep FAILED          # kubelet: FAILED
echo kubelet > /tmp/tampered.txt && rm kubelet

V=$(docker exec cks-worker kubelet --version | awk '{print $2}')       # e.g. v1.37.0
ARCH=$(docker exec cks-worker uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')
curl -sL "https://dl.k8s.io/release/$V/bin/linux/$ARCH/kubelet.sha512"; echo
docker exec cks-worker sha512sum /usr/bin/kubelet
```
Note: kind node images may contain self-built binaries – a mismatch there is expected; on a real
node, a mismatch means: don't run it.

## 1.6 – Restrict access to sensitive endpoints
```bash
kubectl -n admin-tools patch svc admin-ui --type=json -p='[
  {"op":"replace","path":"/spec/type","value":"ClusterIP"},
  {"op":"remove","path":"/spec/ports/0/nodePort"}]'
```
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: admin-ui-access, namespace: admin-tools}
spec:
  podSelector: {matchLabels: {app: admin-ui}}
  policyTypes: [Ingress]
  ingress:
    - from:
        - namespaceSelector: {matchLabels: {team: ops}}
          podSelector: {matchLabels: {role: operator}}
      ports: [{protocol: TCP, port: 80}]
```
Kubelet ports: **10250** (authenticated API), **10255** (read-only, should be disabled:
`readOnlyPort: 0`). In `/var/lib/kubelet/config.yaml`: `authentication.anonymous.enabled: false`,
`authentication.webhook.enabled: true`, `authorization.mode: Webhook`.
Test: `docker exec cks-worker curl -sk https://localhost:10250/pods` → `Unauthorized`.
