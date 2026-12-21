# CKS Mock Exam 4 – 120 minutes

**Rules:** Set a 120-minute timer. Only use the Kubernetes docs and the docs of the tools used here.
No reference solutions. Pass mark: **67 out of 100 points**.

Preparation (before starting the timer, ideally on a fresh cluster):
```bash
./setup/create-cluster.sh
./setup/install.sh traefik falco
./05-supply-chain/scenarios/local-registry.sh
./mock-exams/exam-4/setup.sh
```
> ⚠️ Task 3 restarts the API server, task 2 the kubelet on `cks-worker`, task 11 taints a node.
> Keep backups of the files you change.

---

### Task 1 – Default deny with DNS (6 points) · Cluster setup

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/) · [DNS for services and pods](https://kubernetes.io/docs/concepts/services-networking/dns-pod-service/)

In namespace `m4-pay`, create the NetworkPolicy `deny-all` that denies **all ingress and egress**
traffic for all pods, and the NetworkPolicy `allow-dns` that allows egress to the cluster DNS
(pods `k8s-app=kube-dns` in `kube-system`, UDP and TCP port 53) for all pods.

### Task 2 – Kubelet read-only port (4 points) · Cluster setup

📖 Docs: [kubelet](https://kubernetes.io/docs/reference/command-line-tools-reference/kubelet/) · [kube-bench](https://github.com/aquasecurity/kube-bench)

kube-bench reports `4.2.4 Verify that the --read-only-port argument is set to 0` for `cks-worker`.
Fix it. The node must stay `Ready`.

### Task 3 – Admission plugin (5 points) · Cluster setup

📖 Docs: [Admission controllers](https://kubernetes.io/docs/reference/access-authn-authz/admission-controllers/)

Enable the `AlwaysPullImages` admission plugin on the API server (in addition to the plugins that
are already enabled). Verify that a new pod gets `imagePullPolicy: Always`.

### Task 4 – ServiceAccount tokens (5 points) · Cluster hardening

📖 Docs: [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/) · [Service account tokens](https://kubernetes.io/docs/concepts/security/service-accounts/)

The ServiceAccount `pipeline` in `m4-ci` has a long-lived token secret `pipeline-token`. Delete it,
and instead create a **time-bound** token for `pipeline` valid for 1 hour in `/tmp/m4-token.txt`.

### Task 5 – Who can delete secrets? (5 points) · Cluster hardening

📖 Docs: [RBAC](https://kubernetes.io/docs/reference/access-authn-authz/rbac/) · [Authorization](https://kubernetes.io/docs/reference/access-authn-authz/authorization/)

Find all ServiceAccounts in `m4-ci` that can `delete` secrets in `m4-ci`. Write their names to
`/tmp/m4-secret-deleters.txt` (one per line). Then change the Role `builder` so that `builder` can
only `get` and `list` secrets.

### Task 6 – Default ServiceAccounts (5 points) · Cluster hardening

📖 Docs: [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/) · [Service account tokens](https://kubernetes.io/docs/concepts/security/service-accounts/)

The `default` ServiceAccounts in `m4-pay` and `m4-ci` must not mount tokens automatically.

### Task 7 – Capabilities (5 points) · System hardening

📖 Docs: [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

Create pod `net-tool` in `m4-sys` (`busybox:1.36`, `sleep infinity`) that has **only** the
capability `NET_ADMIN` (all others dropped) and runs as root without privilege escalation.

### Task 8 – Runtime socket (5 points) · System hardening

📖 Docs: [Volumes](https://kubernetes.io/docs/concepts/storage/volumes/) · [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/)

A pod in `m4-sys` mounts the container runtime socket of its node – full control over every
container on that node. Write its name to `/tmp/m4-socket.txt` and delete it. Don't touch other pods.

### Task 9 – Pod Security restricted (7 points) · Microservice vulnerabilities

📖 Docs: [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/) · [Enforce via namespace labels](https://kubernetes.io/docs/tasks/configure-pod-container/enforce-standards-namespace-labels/)

Enforce the `restricted` Pod Security Standard in `m4-pay`. Make the Deployment `pay-api` compliant
(you may use `nginxinc/nginx-unprivileged:1.27-alpine`). It must have 1 ready replica.

### Task 10 – Least-privilege secret access (6 points) · Microservice vulnerabilities

📖 Docs: [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/) · [Distribute credentials](https://kubernetes.io/docs/tasks/inject-data-application/distribute-credentials-secure/) · [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/)

The ServiceAccount `pay-api` in `m4-pay` must be able to `get` the secret `stripe` – and **no other**
secret. Create the Role and RoleBinding `stripe-reader`.

### Task 11 – Dedicated tenant node (7 points) · Microservice vulnerabilities

📖 Docs: [Taints and tolerations](https://kubernetes.io/docs/concepts/scheduling-eviction/taint-and-toleration/) · [Assigning pods to nodes](https://kubernetes.io/docs/concepts/scheduling-eviction/assign-pod-node/)

Dedicate `cks-worker2` to tenant `m4-tenant`: taint it with `tenant=m4:NoSchedule` and label it
`tenant=m4`. Create the Deployment `tenant-app` in `m4-tenant` (`nginx:1.27-alpine`, 2 replicas)
whose pods run **only** on that node.

### Task 12 – Vulnerable Deployments (7 points) · Supply chain

📖 Docs: [Trivy](https://trivy.dev/) · [Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/)

Scan the images of all Deployments in `m4-supply` with Trivy. Scale every Deployment whose image
has at least one `CRITICAL` vulnerability to 0 replicas.

### Task 13 – Dockerfile misconfigurations (6 points) · Supply chain

📖 Docs: [Dockerfile reference](https://docs.docker.com/reference/dockerfile/)

Scan `/tmp/m4-Dockerfile` with `trivy config` and fix the file in place: pin the base image to
`python:3.12-slim`, replace `ADD <url>` with `COPY requirements.txt /app/requirements.txt`, remove
the `chmod 777`, expose only port 8000, run as user `10001`, and use the exec form for `CMD`.

### Task 14 – Image signing (7 points) · Supply chain

📖 Docs: [Cosign signing](https://docs.sigstore.dev/cosign/signing/signing_with_containers/)

Push `busybox:1.36` as `localhost:5001/m4-app:1.0` to the local registry. Create a cosign key pair
`/tmp/m4-cosign.key` / `/tmp/m4-cosign.pub` (empty password) and sign the image so that
`cosign verify --key /tmp/m4-cosign.pub` succeeds.

### Task 15 – Falco rule (7 points) · Monitoring & runtime

📖 Docs: [Falco rules](https://falco.org/docs/concepts/rules/) · [Falco outputs](https://falco.org/docs/concepts/outputs/)

Create a Falco rule `M4 write below binary dir` (priority `ERROR`) that fires when a file below
`/bin`, `/sbin`, `/usr/bin` or `/usr/sbin` is opened for **writing** inside a container. Output:
`%evt.time %k8s.pod.name %proc.name %fd.name`.

### Task 16 – Deleted Deployment (7 points) · Monitoring & runtime

📖 Docs: [Auditing](https://kubernetes.io/docs/tasks/debug/debug-cluster/audit/) · [RBAC](https://kubernetes.io/docs/reference/access-authn-authz/rbac/)

The Deployment `ledger` in `m4-ledger` was deleted. Using the audit log:
1. write the identity that deleted it to `/tmp/m4-deleter.txt`,
2. remove that identity's access to `m4-ledger`,
3. **recreate** the Deployment exactly as it was originally created (image, replicas, labels, env).

### Task 17 – Drift (6 points) · Monitoring & runtime

📖 Docs: [Falco rules](https://falco.org/docs/concepts/rules/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

A Deployment in `m4-runtime` modifies binaries inside its container. Find it (your rule from task 15
helps), write its name to `/tmp/m4-drift.txt` and scale it to 0. Make Deployment `cache` in
`m4-runtime` use a read-only root filesystem (Redis writes to `/data`). It must stay ready.

---

Check: `./mock-exams/exam-4/verify.sh` · Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
