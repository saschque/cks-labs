#!/usr/bin/env bash
# Prepares CKS mock exam 3. Run before starting the timer.
set -euo pipefail

for ns in m3-shop m3-frontend m3-other m3-sys m3-batch m3-runtime; do
  kubectl create ns "$ns" --dry-run=client -o yaml | kubectl apply -f -
done
kubectl label ns m3-frontend team=frontend --overwrite >/dev/null

kubectl apply -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata: {name: api, namespace: m3-shop}
spec:
  selector: {matchLabels: {app: api}}
  template:
    metadata: {labels: {app: api}}
    spec: {containers: [{name: c, image: "nginx:1.27-alpine"}]}
---
apiVersion: v1
kind: Service
metadata: {name: api, namespace: m3-shop}
spec: {selector: {app: api}, ports: [{port: 80}]}
---
apiVersion: v1
kind: Pod
metadata: {name: client, namespace: m3-frontend}
spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
---
apiVersion: v1
kind: Pod
metadata: {name: client, namespace: m3-other}
spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: intern, namespace: m3-shop}
rules:
  - {apiGroups: [""], resources: ["pods", "pods/log"], verbs: ["get", "list"]}
  - {apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles", "rolebindings"], verbs: ["*"]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: intern, namespace: m3-shop}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: intern}
subjects: [{apiGroup: rbac.authorization.k8s.io, kind: User, name: m3-intern}]
---
apiVersion: v1
kind: Pod
metadata: {name: ipc-share, namespace: m3-sys}
spec:
  hostIPC: true
  containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]
---
apiVersion: v1
kind: Pod
metadata: {name: net-probe, namespace: m3-sys}
spec:
  hostNetwork: true
  containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]
---
apiVersion: v1
kind: Pod
metadata: {name: plain, namespace: m3-sys}
spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: job-runner, namespace: m3-batch}
spec:
  selector: {matchLabels: {app: job-runner}}
  template:
    metadata: {labels: {app: job-runner}}
    spec:
      containers:
        - name: c
          image: busybox:1.36
          command: ["sh", "-c", "while true; do date >> /work/log; sleep 10; done"]
          volumeMounts: [{name: work, mountPath: /work}]
      volumes: [{name: work, hostPath: {path: /tmp/job-runner, type: DirectoryOrCreate}}]
---
apiVersion: v1
kind: ServiceAccount
metadata: {name: debugger, namespace: m3-runtime}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: debugger, namespace: m3-runtime}
rules:
  - {apiGroups: [""], resources: ["pods"], verbs: ["get", "list"]}
  - {apiGroups: [""], resources: ["pods/exec"], verbs: ["create", "get"]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: debugger, namespace: m3-runtime}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: debugger}
subjects: [{kind: ServiceAccount, name: debugger, namespace: m3-runtime}]
---
apiVersion: v1
kind: Pod
metadata: {name: vault, namespace: m3-runtime, labels: {app: vault}}
spec:
  containers:
    - name: c
      image: busybox:1.36
      command: ["sh", "-c", "mkdir -p /vault && echo s.r00t-t0ken > /vault/root-token && sleep infinity"]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: auditor, namespace: m3-runtime}
spec:
  selector: {matchLabels: {app: auditor}}
  template:
    metadata: {labels: {app: auditor}}
    spec:
      containers:
        - name: c
          image: busybox:1.36
          command: ["sh", "-c", "while true; do sh -c 'cat /etc/shadow >/dev/null 2>&1'; sleep 30; done"]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: toolbox, namespace: m3-runtime}
spec:
  selector: {matchLabels: {app: toolbox}}
  template:
    metadata: {labels: {app: toolbox}}
    spec:
      containers:
        - name: c
          image: busybox:1.36
          command: ["sleep", "infinity"]
          securityContext: {privileged: true}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: static-site, namespace: m3-runtime}
spec:
  selector: {matchLabels: {app: static-site}}
  template:
    metadata: {labels: {app: static-site}}
    spec:
      containers:
        - name: web
          image: nginxinc/nginx-unprivileged:1.27-alpine
          securityContext: {readOnlyRootFilesystem: true, allowPrivilegeEscalation: false}
          volumeMounts: [{name: tmp, mountPath: /tmp}]
      volumes: [{name: tmp, emptyDir: {}}]
EOF

printf '%s\n' nginx:1.19 nginx:1.27-alpine registry.k8s.io/pause:3.10 python:3.7 > /tmp/m3-images.txt

cat > /tmp/m3-deploy.yaml <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata: {name: reports, namespace: m3-shop}
spec:
  replicas: 1
  selector: {matchLabels: {app: reports}}
  template:
    metadata: {labels: {app: reports}}
    spec:
      containers:
        - name: reports
          image: nginxinc/nginx-unprivileged:latest
          securityContext:
            privileged: true
EOF

# Task 16 – somebody execs into the vault pod
kubectl -n m3-runtime wait --for=condition=Ready pod/vault --timeout=120s >/dev/null
kubectl -n m3-runtime exec vault --as=system:serviceaccount:m3-runtime:debugger -- cat /vault/root-token >/dev/null
echo "✅ Mock exam 3 ready – start your 120-minute timer."
