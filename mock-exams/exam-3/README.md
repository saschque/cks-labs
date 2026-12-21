# CKS Mock Exam 3 – 120 minutes

**Rules:** Set a 120-minute timer. Only use the Kubernetes docs and the docs of the tools used here.
No reference solutions. Pass mark: **67 out of 100 points**.

Preparation (before starting the timer, ideally on a fresh cluster):
```bash
./setup/create-cluster.sh
./setup/install.sh traefik falco istio
./mock-exams/exam-3/setup.sh
```
> ⚠️ Task 3 restarts the API server. Keep a backup of its manifest outside `/etc/kubernetes/manifests`.

---

### Task 1 – Namespace-based NetworkPolicy (6 points) · Cluster setup

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

Create the NetworkPolicy `api-from-frontend` in `m3-shop`: pods `app=api` accept traffic on TCP
port 80 **only** from pods in namespaces labeled `team=frontend`. Nothing else may reach them.

### Task 2 – TLS (4 points) · Cluster setup

📖 Docs: [Ingress](https://kubernetes.io/docs/concepts/services-networking/ingress/) · [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/) · [Service](https://kubernetes.io/docs/concepts/services-networking/service/)

Create a self-signed certificate for `shop.m3.lab` with `openssl` (key and cert in `/tmp/m3-shop.key`
and `/tmp/m3-shop.crt`), store it in the TLS secret `shop-tls` in `m3-shop`, and create the Ingress
`shop` that serves `https://shop.m3.lab/` from Service `api:80`.

### Task 3 – API server CIS settings (5 points) · Cluster setup

📖 Docs: [kube-bench](https://github.com/aquasecurity/kube-bench) · [Auditing](https://kubernetes.io/docs/tasks/debug/debug-cluster/audit/)

Configure the API server on `cks-control-plane` according to these CIS recommendations:
`--profiling=false`, `--audit-log-maxage=30`, `--audit-log-maxbackup=10`, `--audit-log-maxsize=100`.
The API server must be healthy afterwards.

### Task 4 – Node read access (5 points) · Cluster hardening

📖 Docs: [RBAC](https://kubernetes.io/docs/reference/access-authn-authz/rbac/)

Members of the group `m3-ops` must be able to `get`, `list` and `watch` nodes – nothing else.
Use a ClusterRole and a ClusterRoleBinding, both named `m3-node-reader`.

### Task 5 – Privilege escalation via RBAC (5 points) · Cluster hardening

📖 Docs: [RBAC](https://kubernetes.io/docs/reference/access-authn-authz/rbac/)

The user `m3-intern` can manage Roles and RoleBindings in `m3-shop` and could grant themselves
anything. Remove those permissions, keep read access to pods and pod logs.

### Task 6 – Dedicated ServiceAccount (5 points) · Cluster hardening

📖 Docs: [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/) · [Service account tokens](https://kubernetes.io/docs/concepts/security/service-accounts/)

Create the ServiceAccount `api` in `m3-shop` and make the Deployment `api` use it. Pods of the
Deployment must not have a ServiceAccount token mounted.

### Task 7 – Seccomp audit profile (5 points) · System hardening

📖 Docs: [seccomp](https://kubernetes.io/docs/tutorials/security/seccomp/) · [Auditing](https://kubernetes.io/docs/tasks/debug/debug-cluster/audit/)

Create pod `logged` in `m3-sys` (`busybox:1.36`, `sleep infinity`) that uses the localhost seccomp
profile `profiles/audit.json` (logs all syscalls, blocks nothing).

### Task 8 – Host namespaces (5 points) · System hardening

📖 Docs: [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

Find all pods in `m3-sys` that share a host namespace (network, PID or IPC). Write their names to
`/tmp/m3-hostns.txt` (one per line) and delete them.

### Task 9 – Pod Security baseline (7 points) · Microservice vulnerabilities

📖 Docs: [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/) · [Enforce via namespace labels](https://kubernetes.io/docs/tasks/configure-pod-container/enforce-standards-namespace-labels/) · [Volumes](https://kubernetes.io/docs/concepts/storage/volumes/)

Enforce the `baseline` Pod Security Standard in `m3-batch` (and warn for `restricted`). Fix the
Deployment `job-runner` so it is admitted: replace its `hostPath` volume with an `emptyDir`. It must
have 1 ready replica.

### Task 10 – mTLS (6 points) · Microservice vulnerabilities

📖 Docs: [Istio PeerAuthentication](https://istio.io/latest/docs/reference/config/security/peer_authentication/)

Istio is installed. Create namespace `m3-mesh` with automatic sidecar injection and enforce
**STRICT** mTLS for all workloads in it (PeerAuthentication `default`).

### Task 11 – Sandboxed runtime scheduling (7 points) · Microservice vulnerabilities

📖 Docs: [RuntimeClass](https://kubernetes.io/docs/concepts/containers/runtime-class/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

Only node `cks-worker2` will get gVisor. Label it `sandbox=gvisor`, create the RuntimeClass
`m3-gvisor` (handler `runsc`) so that pods using it are **automatically** scheduled onto nodes with
that label, and create pod `sandboxed` in `m3-other` (`nginx:1.27-alpine`) using it.

### Task 12 – Scan an image list (6 points) · Supply chain

📖 Docs: [Trivy](https://trivy.dev/)

Scan all images in `/tmp/m3-images.txt` with Trivy. Write every image **without** any `CRITICAL`
vulnerability to `/tmp/m3-safe.txt` (one per line, exact names as in the list).

### Task 13 – Images by digest (7 points) · Supply chain

📖 Docs: [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/) · [Admission controllers](https://kubernetes.io/docs/reference/access-authn-authz/admission-controllers/)

In namespaces labeled `m3-digest=required`, pods may only use images referenced by digest
(`…@sha256:…`). Implement it with the ValidatingAdmissionPolicy `m3-digest` and a binding, and
label `m3-shop`. Make sure the `api` Deployment still works (pin it by digest).

### Task 14 – KubeLinter (7 points) · Supply chain

📖 Docs: [KubeLinter](https://docs.kubelinter.io/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

Lint `/tmp/m3-deploy.yaml` with kube-linter. Fix the file in place so that the checks
`latest-tag`, `privileged-container`, `run-as-non-root` and `no-read-only-root-fs` pass. Keep the
image repository `nginxinc/nginx-unprivileged`.

### Task 15 – Falco output (7 points) · Monitoring & runtime

📖 Docs: [Falco rules](https://falco.org/docs/concepts/rules/) · [Falco outputs](https://falco.org/docs/concepts/outputs/)

Configure Falco to log in **JSON** format. Then find the pod in `m3-runtime` that reads a sensitive
file and write its name to `/tmp/m3-falco.txt`.

### Task 16 – Who exec'd into the vault? (7 points) · Monitoring & runtime

📖 Docs: [Auditing](https://kubernetes.io/docs/tasks/debug/debug-cluster/audit/)

Someone ran a command inside pod `vault` in `m3-runtime`. Using the audit log, write the identity to
`/tmp/m3-exec-user.txt` and the file they read to `/tmp/m3-exec-file.txt`. Then make sure that
identity can no longer exec into pods.

### Task 17 – Immutability (6 points) · Monitoring & runtime

📖 Docs: [crictl](https://kubernetes.io/docs/tasks/debug/debug-cluster/crictl/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

Write the names of all **Deployments** in `m3-runtime` whose containers don't have a read-only root
filesystem to `/tmp/m3-mutable.txt`. Delete the one running privileged.

---

Check: `./mock-exams/exam-3/verify.sh` · Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
