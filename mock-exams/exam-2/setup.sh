#!/usr/bin/env bash
# Prepares CKS mock exam 2. Run before starting the timer.
set -euo pipefail

for ns in m2-crawl m2-admin m2-tools m2-sys m2-app m2-supply m2-prod m2-runtime; do
  kubectl create ns "$ns" --dry-run=client -o yaml | kubectl apply -f -
done

# Task 2 – binaries with a checksum list, one of them tampered
rm -rf /tmp/m2-bin && mkdir -p /tmp/m2-bin
for b in kubectl kubelet kube-proxy kubeadm; do head -c 200000 /dev/urandom > /tmp/m2-bin/$b; done
(cd /tmp/m2-bin && sha512sum kubectl kubelet kube-proxy kubeadm > /tmp/m2-SHA512SUMS)
printf 'backdoor' >> /tmp/m2-bin/kube-proxy

# Task 4 – insecure kubelet on cks-worker2
docker exec cks-worker2 sh -c '
  mkdir -p /root/m2-backup && cp -n /var/lib/kubelet/config.yaml /root/m2-backup/
  sed -i "/^authentication:/,/^authorization:/ s/enabled: false/enabled: true/" /var/lib/kubelet/config.yaml
  sed -i "/^authorization:/,/^[a-z]/ s/mode: Webhook/mode: AlwaysAllow/" /var/lib/kubelet/config.yaml
  systemctl restart kubelet'

# Task 6 – CSR for a new user
openssl req -new -newkey rsa:2048 -nodes -subj "/CN=m2-dev/O=m2-developers" \
  -keyout /tmp/m2-dev.key -out /tmp/m2-dev.csr 2>/dev/null

kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata: {name: crawler, namespace: m2-crawl, labels: {app: crawler}}
spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
---
apiVersion: v1
kind: Pod
metadata: {name: indexer, namespace: m2-crawl, labels: {app: indexer}}
spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: dashboard, namespace: m2-admin}
spec:
  selector: {matchLabels: {app: dashboard}}
  template:
    metadata: {labels: {app: dashboard}}
    spec: {containers: [{name: c, image: "nginx:1.27-alpine"}]}
---
apiVersion: v1
kind: Service
metadata: {name: dashboard, namespace: m2-admin}
spec:
  type: NodePort
  selector: {app: dashboard}
  ports: [{port: 80, nodePort: 30777}]
---
apiVersion: v1
kind: ServiceAccount
metadata: {name: deployer, namespace: m2-tools}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata: {name: m2-deployer-admin}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: cluster-admin}
subjects: [{kind: ServiceAccount, name: deployer, namespace: m2-tools}]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: agent, namespace: m2-sys}
spec:
  selector: {matchLabels: {app: agent}}
  template:
    metadata: {labels: {app: agent}}
    spec:
      hostPID: true
      containers:
        - name: agent
          image: busybox:1.36
          command: ["sleep", "infinity"]
          securityContext: {privileged: true}
          volumeMounts: [{name: root, mountPath: /host}]
      volumes: [{name: root, hostPath: {path: /}}]
---
apiVersion: v1
kind: Secret
metadata: {name: db-pass, namespace: m2-app}
stringData: {password: "m2-plain-text"}
---
apiVersion: v1
kind: Pod
metadata: {name: worker, namespace: m2-app}
spec:
  containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]
---
apiVersion: v1
kind: ServiceAccount
metadata: {name: ghost, namespace: m2-tools}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: ghost, namespace: m2-tools}
rules:
  - {apiGroups: [""], resources: ["secrets", "configmaps"], verbs: ["get", "list", "create"]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: ghost, namespace: m2-tools}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: ghost}
subjects: [{kind: ServiceAccount, name: ghost, namespace: m2-tools}]
---
apiVersion: v1
kind: Secret
metadata: {name: m2-keys, namespace: m2-tools}
stringData: {key: "very-secret"}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: metrics, namespace: m2-runtime}
spec:
  selector: {matchLabels: {app: metrics}}
  template:
    metadata: {labels: {app: metrics}}
    spec:
      containers:
        - name: c
          image: busybox:1.36
          command: ["sh", "-c", "cp /bin/busybox /tmp/kdevtmpfsi && exec /tmp/kdevtmpfsi sh -c 'while true; do nc -w 1 xmr.pool.example 3333 </dev/null 2>/dev/null; sleep 15; done'"]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: exporter, namespace: m2-runtime}
spec:
  selector: {matchLabels: {app: exporter}}
  template:
    metadata: {labels: {app: exporter}}
    spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
EOF

cat > /tmp/m2-pod.yaml <<'EOF'
apiVersion: v1
kind: Pod
metadata: {name: scanner, namespace: m2-supply}
spec:
  hostNetwork: true
  containers:
    - name: scanner
      image: nginx:1.27-alpine
      securityContext:
        privileged: true
        capabilities: {add: ["SYS_ADMIN", "NET_ADMIN"]}
EOF

# Task 16 – activity of a suspicious identity (shows up in the audit log)
sleep 5
AS="--as=system:serviceaccount:m2-tools:ghost"
kubectl -n m2-tools get secret m2-keys -o yaml $AS >/dev/null
kubectl -n m2-tools create configmap exfil --from-literal=data=very-secret $AS >/dev/null
echo "✅ Mock exam 2 ready – start your 120-minute timer."
