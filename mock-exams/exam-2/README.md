# CKS Mock Exam 2 – 120 minutes

**Rules:** Set a 120-minute timer. Only use the Kubernetes docs and the docs of the tools used here.
No reference solutions. Pass mark: **67 out of 100 points**.

Preparation (before starting the timer, ideally on a fresh cluster):
```bash
./setup/create-cluster.sh
./setup/install.sh traefik falco
./mock-exams/exam-2/setup.sh
```
> ⚠️ Task 9 restarts the API server, task 4 the kubelet on `cks-worker2`. Keep backups of the files
> you change.

---

### Task 1 – Egress NetworkPolicy (6 points) · Cluster setup

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/)

Pods with `app=crawler` in `m2-crawl` must not reach the cloud metadata endpoint `169.254.169.254`.
All other egress must keep working. Name the policy `m2-no-metadata`. Other pods in the namespace
must not be affected.

### Task 2 – Verify binaries (4 points) · Cluster setup

📖 Docs: [Releases](https://kubernetes.io/releases/)

`/tmp/m2-bin` contains four binaries; `/tmp/m2-SHA512SUMS` contains their official checksums.
Delete every binary that doesn't match and write its name to `/tmp/m2-tampered.txt`.

### Task 3 – Exposed service (5 points) · Cluster setup

📖 Docs: [Service](https://kubernetes.io/docs/concepts/services-networking/service/)

The Service `dashboard` in `m2-admin` is reachable on every node via NodePort `30777`. Make it
reachable only inside the cluster (keep port 80 and the name).

### Task 4 – Kubelet (6 points) · Cluster hardening

📖 Docs: [Kubelet authn/authz](https://kubernetes.io/docs/reference/access-authn-authz/kubelet-authn-authz/) · [kubelet](https://kubernetes.io/docs/reference/command-line-tools-reference/kubelet/)

The kubelet on `cks-worker2` allows anonymous requests and authorizes everything. Fix its
configuration: anonymous authentication off, authorization mode `Webhook`. The node must be `Ready`.

### Task 5 – Excessive permissions (5 points) · Cluster hardening

📖 Docs: [RBAC](https://kubernetes.io/docs/reference/access-authn-authz/rbac/) · [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/)

The ServiceAccount `deployer` in `m2-tools` is cluster-admin. Remove that and give it the
ClusterRole `edit`, but only in namespace `m2-tools` (RoleBinding `deployer-edit`).

### Task 6 – User certificate (4 points) · Cluster hardening

📖 Docs: [RBAC](https://kubernetes.io/docs/reference/access-authn-authz/rbac/) · [CertificateSigningRequest](https://kubernetes.io/docs/reference/access-authn-authz/certificate-signing-requests/)

`/tmp/m2-dev.csr` belongs to the new user `m2-dev`. Create a CertificateSigningRequest `m2-dev`
(signer `kubernetes.io/kube-apiserver-client`, 1 day), approve it and store the certificate in
`/tmp/m2-dev.crt`. Allow `m2-dev` to `get`/`list` pods in `m2-tools` (Role and RoleBinding `m2-dev`).

### Task 7 – Privileged workload (5 points) · System hardening

📖 Docs: [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

The Deployment `agent` in `m2-sys` has far too much access to the host. Remove `hostPID`, the
`hostPath` volume and privileged mode, drop all capabilities. It must keep running.

### Task 8 – Seccomp localhost profile (5 points) · System hardening

📖 Docs: [seccomp](https://kubernetes.io/docs/tutorials/security/seccomp/)

The profile `deny-chmod.json` is available on all nodes under the kubelet seccomp directory
(`profiles/deny-chmod.json`). Create pod `no-chmod` in `m2-sys` (`busybox:1.36`, `sleep infinity`)
that uses it. `chmod` inside the container must fail.

### Task 9 – Encryption at rest (8 points) · Microservice vulnerabilities

📖 Docs: [Encrypting data at rest](https://kubernetes.io/docs/tasks/administer-cluster/encrypt-data/)

Configure encryption at rest for **secrets** with the `aesgcm` provider (EncryptionConfiguration
at `/etc/kubernetes/enc/m2.yaml` on `cks-control-plane`). Make sure the existing secret
`m2-app/db-pass` is stored encrypted in etcd.

### Task 10 – Multi-tenancy (6 points) · Microservice vulnerabilities

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/) · [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/)

Create namespace `m2-tenant` with:
- Pod Security `baseline` enforced,
- a ResourceQuota `tenant-quota` that allows at most 10 pods,
- a NetworkPolicy `same-ns` that allows ingress only from pods in the same namespace.

### Task 11 – Harden a pod (6 points) · Microservice vulnerabilities

📖 Docs: [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/) · [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/)

Recreate pod `worker` in `m2-app` so that it runs as user `1000` / group `3000`, refuses to run as
root, has no ServiceAccount token mounted and drops all capabilities.

### Task 12 – kubesec (6 points) · Supply chain

📖 Docs: [kubesec](https://kubesec.io/)

Scan `/tmp/m2-pod.yaml` with kubesec and write the score to `/tmp/m2-kubesec.txt`. Fix the
manifest so that kubesec reports no critical findings and create the pod.

### Task 13 – Allowed registries (8 points) · Supply chain

📖 Docs: [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/) · [Admission controllers](https://kubernetes.io/docs/reference/access-authn-authz/admission-controllers/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

In namespaces labeled `m2-registry=strict`, only images from `registry.k8s.io/` and `quay.io/` may
be used (also in init containers). Implement it with a ValidatingAdmissionPolicy
`m2-registries` and a binding, then label namespace `m2-prod`.

### Task 14 – SBOM (6 points) · Supply chain

📖 Docs: [Trivy](https://trivy.dev/)

Create an SBOM in SPDX JSON format for `alpine:3.20` at `/tmp/m2-alpine.spdx.json`. Write the
version of the `busybox` package in it to `/tmp/m2-busybox-version.txt`.

### Task 15 – Falco rule (7 points) · Monitoring & runtime

📖 Docs: [Falco rules](https://falco.org/docs/concepts/rules/) · [Falco outputs](https://falco.org/docs/concepts/outputs/)

Add a Falco rule `M2 netcat in container` (priority `CRITICAL`) that fires when a process named
`nc` or `ncat` is started in a container. Output format:
`%evt.time %k8s.ns.name %k8s.pod.name %proc.cmdline`.

### Task 16 – Audit investigation (7 points) · Monitoring & runtime

📖 Docs: [Auditing](https://kubernetes.io/docs/tasks/debug/debug-cluster/audit/)

Someone read the secret `m2-keys` in `m2-tools` and copied its content into a ConfigMap. Using the
audit log, find the identity, write it to `/tmp/m2-intruder.txt`, write the name of the ConfigMap to
`/tmp/m2-configmap.txt`, delete the ConfigMap and remove the identity's RoleBinding.

### Task 17 – Miner (6 points) · Monitoring & runtime

📖 Docs: [crictl](https://kubernetes.io/docs/tasks/debug/debug-cluster/crictl/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

A pod in `m2-runtime` connects to a mining pool. Write `<pod>,<process name>` to `/tmp/m2-miner.txt`
and scale its Deployment to 0.

---

Check: `./mock-exams/exam-2/verify.sh` · Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
