#!/usr/bin/env bash
# Prepares CKS mock exam 1. Run before starting the timer.
set -euo pipefail

for ns in m1-web m1-ci m1-legacy m1-secure m1-app m1-images m1-runtime; do
  kubectl create ns "$ns" --dry-run=client -o yaml | kubectl apply -f -
done

# Task 2 – certificate files
openssl req -x509 -nodes -newkey rsa:2048 -days 30 -subj "/CN=m1.cks.lab" \
  -keyout /tmp/m1-tls.key -out /tmp/m1-tls.crt 2>/dev/null

kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata: {name: frontend, namespace: m1-web, labels: {app: frontend}}
spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
---
apiVersion: v1
kind: Pod
metadata: {name: backend, namespace: m1-web, labels: {app: backend}}
spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
---
apiVersion: v1
kind: Pod
metadata: {name: db, namespace: m1-web, labels: {app: db}}
spec: {containers: [{name: c, image: "nginx:1.27-alpine"}]}
---
apiVersion: v1
kind: Service
metadata: {name: db, namespace: m1-web}
spec: {selector: {app: db}, ports: [{port: 80}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: web, namespace: m1-web}
spec:
  selector: {matchLabels: {app: web}}
  template:
    metadata: {labels: {app: web}}
    spec: {containers: [{name: c, image: "nginx:1.27-alpine"}]}
---
apiVersion: v1
kind: Service
metadata: {name: web, namespace: m1-web}
spec: {selector: {app: web}, ports: [{port: 80}]}
---
apiVersion: v1
kind: ServiceAccount
metadata: {name: m1-ci, namespace: m1-ci}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: ci-role, namespace: m1-ci}
rules: [{apiGroups: ["*"], resources: ["*"], verbs: ["*"]}]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: ci-role, namespace: m1-ci}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: ci-role}
subjects: [{kind: ServiceAccount, name: m1-ci, namespace: m1-ci}]
---
apiVersion: v1
kind: Pod
metadata: {name: runner, namespace: m1-ci}
spec:
  serviceAccountName: m1-ci
  containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata: {name: m1-anon-view}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: view}
subjects: [{apiGroup: rbac.authorization.k8s.io, kind: Group, name: system:unauthenticated}]
---
apiVersion: apps/v1
kind: DaemonSet
metadata: {name: telemetry, namespace: m1-legacy}
spec:
  selector: {matchLabels: {app: telemetry}}
  template:
    metadata: {labels: {app: telemetry}}
    spec:
      hostNetwork: true
      containers:
        - name: c
          image: busybox:1.36
          command: ["sh", "-c", "while true; do nc -l -p 5555 >/dev/null 2>&1; done"]
---
apiVersion: apps/v1
kind: DaemonSet
metadata: {name: node-agent, namespace: m1-legacy}
spec:
  selector: {matchLabels: {app: node-agent}}
  template:
    metadata: {labels: {app: node-agent}}
    spec:
      containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: app, namespace: m1-secure}
spec:
  selector: {matchLabels: {app: app}}
  template:
    metadata: {labels: {app: app}}
    spec: {containers: [{name: web, image: "nginx:1.27"}]}
---
apiVersion: v1
kind: Secret
metadata: {name: api-creds, namespace: m1-app}
stringData: {token: "m1-t0ken-xyz"}
---
apiVersion: v1
kind: Pod
metadata: {name: consumer, namespace: m1-app}
spec:
  containers:
    - name: c
      image: busybox:1.36
      command: ["sleep", "infinity"]
      env: [{name: API_TOKEN, valueFrom: {secretKeyRef: {name: api-creds, key: token}}}]
---
apiVersion: v1
kind: Pod
metadata: {name: legacy-web, namespace: m1-images}
spec: {containers: [{name: c, image: "nginx:1.19"}]}
---
apiVersion: v1
kind: Pod
metadata: {name: modern-web, namespace: m1-images}
spec: {containers: [{name: c, image: "nginx:1.27-alpine"}]}
---
apiVersion: v1
kind: Pod
metadata: {name: legacy-cache, namespace: m1-images}
spec: {containers: [{name: c, image: "redis:6.0"}]}
---
apiVersion: v1
kind: Pod
metadata: {name: pause, namespace: m1-images}
spec: {containers: [{name: c, image: "registry.k8s.io/pause:3.10"}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: reporter, namespace: m1-runtime}
spec:
  selector: {matchLabels: {app: reporter}}
  template:
    metadata: {labels: {app: reporter}}
    spec:
      containers:
        - name: c
          image: busybox:1.36
          command: ["sh", "-c", "while true; do sh -c 'cat /etc/shadow >/dev/null 2>&1'; sleep 30; done"]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: collector, namespace: m1-runtime}
spec:
  selector: {matchLabels: {app: collector}}
  template:
    metadata: {labels: {app: collector}}
    spec: {containers: [{name: c, image: "busybox:1.36", command: ["sleep", "infinity"]}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: frontend, namespace: m1-runtime}
spec:
  selector: {matchLabels: {app: frontend}}
  template:
    metadata: {labels: {app: frontend}}
    spec: {containers: [{name: web, image: "nginxinc/nginx-unprivileged:1.27-alpine"}]}
EOF

cat > /tmp/m1-Dockerfile <<'EOF'
FROM node:latest
WORKDIR /app
COPY . .
RUN npm install
ENV NPM_TOKEN=npm_live_abc123
EXPOSE 3000
USER root
CMD ["node", "server.js"]
EOF
echo "✅ Mock exam 1 ready – start your 120-minute timer."
