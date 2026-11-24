#!/usr/bin/env bash
# Prepares CKS mock exam 4. Run before starting the timer.
set -euo pipefail

for ns in m4-pay m4-ci m4-sys m4-tenant m4-supply m4-ledger m4-runtime; do
  kubectl create ns "$ns" --dry-run=client -o yaml | kubectl apply -f -
done

# Task 2 – kubelet read-only port on cks-worker
docker exec cks-worker sh -c '
  mkdir -p /root/m4-backup && cp -n /var/lib/kubelet/config.yaml /root/m4-backup/
  sed -i "/^readOnlyPort:/d" /var/lib/kubelet/config.yaml && echo "readOnlyPort: 10255" >> /var/lib/kubelet/config.yaml
  systemctl restart kubelet'

kubectl apply -f - <<'EOF'
apiVersion: v1
kind: ServiceAccount
metadata: {name: pay-api, namespace: m4-pay}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: pay-api, namespace: m4-pay}
spec:
  selector: {matchLabels: {app: pay-api}}
  template:
    metadata: {labels: {app: pay-api}}
    spec:
      serviceAccountName: pay-api
      containers: [{name: api, image: "nginx:1.27"}]
---
apiVersion: v1
kind: Pod
metadata: {name: probe, namespace: m4-pay, labels: {app: probe}}
spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
---
apiVersion: v1
kind: Secret
metadata: {name: stripe, namespace: m4-pay}
stringData: {key: "sk_live_m4"}
---
apiVersion: v1
kind: Secret
metadata: {name: other, namespace: m4-pay}
stringData: {key: "not-for-pay-api"}
---
apiVersion: v1
kind: ServiceAccount
metadata: {name: pipeline, namespace: m4-ci}
---
apiVersion: v1
kind: Secret
metadata:
  name: pipeline-token
  namespace: m4-ci
  annotations: {kubernetes.io/service-account.name: pipeline}
type: kubernetes.io/service-account-token
---
apiVersion: v1
kind: ServiceAccount
metadata: {name: builder, namespace: m4-ci}
---
apiVersion: v1
kind: ServiceAccount
metadata: {name: tester, namespace: m4-ci}
---
apiVersion: v1
kind: ServiceAccount
metadata: {name: releaser, namespace: m4-ci}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: builder, namespace: m4-ci}
rules:
  - {apiGroups: [""], resources: ["secrets"], verbs: ["*"]}
  - {apiGroups: [""], resources: ["configmaps"], verbs: ["get", "list", "create"]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: builder, namespace: m4-ci}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: builder}
subjects: [{kind: ServiceAccount, name: builder, namespace: m4-ci}]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: tester, namespace: m4-ci}
rules: [{apiGroups: [""], resources: ["pods"], verbs: ["get", "list"]}]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: tester, namespace: m4-ci}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: tester}
subjects: [{kind: ServiceAccount, name: tester, namespace: m4-ci}]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: releaser, namespace: m4-ci}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: edit}
subjects: [{kind: ServiceAccount, name: releaser, namespace: m4-ci}]
---
apiVersion: v1
kind: Pod
metadata: {name: image-cleaner, namespace: m4-sys}
spec:
  containers:
    - name: c
      image: busybox:1.36
      command: ["sleep", "infinity"]
      volumeMounts: [{name: sock, mountPath: /run/containerd/containerd.sock}]
  volumes: [{name: sock, hostPath: {path: /run/containerd/containerd.sock, type: Socket}}]
---
apiVersion: v1
kind: Pod
metadata: {name: log-shipper, namespace: m4-sys}
spec:
  containers:
    - name: c
      image: busybox:1.36
      command: ["sleep", "infinity"]
      volumeMounts: [{name: logs, mountPath: /var/log/host, readOnly: true}]
  volumes: [{name: logs, hostPath: {path: /var/log, type: Directory}}]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: old-ui, namespace: m4-supply}
spec:
  selector: {matchLabels: {app: old-ui}}
  template:
    metadata: {labels: {app: old-ui}}
    spec: {containers: [{name: c, image: "nginx:1.19"}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: new-ui, namespace: m4-supply}
spec:
  selector: {matchLabels: {app: new-ui}}
  template:
    metadata: {labels: {app: new-ui}}
    spec: {containers: [{name: c, image: "nginx:1.27-alpine"}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: cache, namespace: m4-supply}
spec:
  selector: {matchLabels: {app: cache}}
  template:
    metadata: {labels: {app: cache}}
    spec: {containers: [{name: c, image: "redis:6.0"}]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: contractor, namespace: m4-ledger}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: edit}
subjects: [{apiGroup: rbac.authorization.k8s.io, kind: User, name: m4-contractor}]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: ledger, namespace: m4-ledger, labels: {tier: finance}}
spec:
  replicas: 2
  selector: {matchLabels: {app: ledger}}
  template:
    metadata: {labels: {app: ledger, tier: finance}}
    spec:
      containers:
        - name: ledger
          image: nginx:1.26-alpine
          env: [{name: LEDGER_MODE, value: strict}]
          ports: [{containerPort: 80}]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: updater, namespace: m4-runtime}
spec:
  selector: {matchLabels: {app: updater}}
  template:
    metadata: {labels: {app: updater}}
    spec:
      containers:
        - name: c
          image: busybox:1.36
          command: ["sh", "-c", "while true; do echo x > /usr/bin/helper; sleep 20; done"]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: cache, namespace: m4-runtime}
spec:
  selector: {matchLabels: {app: cache}}
  template:
    metadata: {labels: {app: cache}}
    spec: {containers: [{name: redis, image: "redis:7.4-alpine"}]}
EOF

cat > /tmp/m4-Dockerfile <<'EOF'
FROM python:latest
ADD https://example.com/requirements.txt /app/requirements.txt
RUN pip install -r /app/requirements.txt
COPY app.py /app/
RUN chmod 777 /app
EXPOSE 22 8000
CMD python /app/app.py
EOF

# Task 16 – the contractor deletes the ledger
sleep 5
kubectl -n m4-ledger delete deploy ledger --as=m4-contractor >/dev/null
echo "✅ Mock exam 4 ready – start your 120-minute timer."
