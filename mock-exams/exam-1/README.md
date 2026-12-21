# CKS Mock Exam 1 – 120 minutes

**Rules:** Set a 120-minute timer. Only use the Kubernetes docs and the docs of the tools used here
(Falco, Trivy, etcd, AppArmor, kubesec…). No reference solutions. Pass mark: **67 out of 100 points**.

Preparation (before starting the timer, ideally on a fresh cluster):
```bash
./setup/create-cluster.sh
./setup/install.sh traefik falco
./mock-exams/exam-1/setup.sh
```
> ⚠️ Task 16 restarts the API server. Keep a backup of every static pod manifest you change
> (outside `/etc/kubernetes/manifests`!).

---

### Task 1 – NetworkPolicies (7 points) · Cluster setup

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/)

In namespace `m1-web`:
- create `default-deny` that denies all **ingress** traffic to all pods,
- create `db-access` that allows traffic to pods `app=db` on TCP port 80 **only** from pods `app=backend`.

### Task 2 – Ingress with TLS (4 points) · Cluster setup

📖 Docs: [Ingress](https://kubernetes.io/docs/concepts/services-networking/ingress/) · [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/) · [Service](https://kubernetes.io/docs/concepts/services-networking/service/)

Create the TLS secret `m1-tls` in `m1-web` from `/tmp/m1-tls.crt` and `/tmp/m1-tls.key`, and an
Ingress `m1-ing` that serves `https://m1.cks.lab/` from Service `web:80` using that secret.

### Task 3 – CIS benchmark (4 points) · Cluster setup

📖 Docs: [kube-bench](https://github.com/aquasecurity/kube-bench)

kube-bench reports for the control plane:
- `1.3.2 Ensure that the --profiling argument is set to false` (controller manager)
- `1.4.1 Ensure that the --profiling argument is set to false` (scheduler)

Fix both on `cks-control-plane` and make sure both components are running again.

### Task 4 – RBAC (6 points) · Cluster hardening

📖 Docs: [RBAC](https://kubernetes.io/docs/reference/access-authn-authz/rbac/) · [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/)

The Role `ci-role` in `m1-ci` allows everything. Reduce it so the ServiceAccount `m1-ci` can only
`get`, `list`, `watch` pods and `create`, `update`, `patch` deployments in `m1-ci`.

### Task 5 – ServiceAccount tokens (4 points) · Cluster hardening

📖 Docs: [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/) · [Service account tokens](https://kubernetes.io/docs/concepts/security/service-accounts/)

The ServiceAccount `m1-ci` must not get its token mounted automatically. Recreate pod `runner`
(same spec otherwise) so that it has no token mounted.

### Task 6 – Anonymous access (5 points) · Cluster hardening

📖 Docs: [Authentication](https://kubernetes.io/docs/reference/access-authn-authz/authentication/) · [Securing a cluster](https://kubernetes.io/docs/tasks/administer-cluster/securing-a-cluster/)

Some binding gives unauthenticated users read access to the cluster. Find and remove it.
Write its name to `/tmp/m1-anon.txt`.

### Task 7 – Seccomp (5 points) · System hardening

📖 Docs: [seccomp](https://kubernetes.io/docs/tutorials/security/seccomp/)

Create pod `hardened` in `m1-web` (`nginx:1.27-alpine`) that uses the container runtime's default
seccomp profile and disallows privilege escalation.

### Task 8 – Host footprint (5 points) · System hardening

📖 Docs: [Securing a cluster](https://kubernetes.io/docs/tasks/administer-cluster/securing-a-cluster/) · [crictl](https://kubernetes.io/docs/tasks/debug/debug-cluster/crictl/)

Something listens on TCP port **5555** on the nodes. Find the workload responsible, write it as
`<namespace>/<kind>/<name>` to `/tmp/m1-port.txt`, and remove it. Don't touch anything else.

### Task 9 – Pod Security Standards (7 points) · Microservice vulnerabilities

📖 Docs: [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/) · [Enforce via namespace labels](https://kubernetes.io/docs/tasks/configure-pod-container/enforce-standards-namespace-labels/)

Enforce the `restricted` Pod Security Standard in namespace `m1-secure`. The Deployment `app` must
afterwards run with 1 ready replica – you may change the image to `nginxinc/nginx-unprivileged:1.27-alpine`.

### Task 10 – Secrets (6 points) · Microservice vulnerabilities

📖 Docs: [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/) · [Distribute credentials](https://kubernetes.io/docs/tasks/inject-data-application/distribute-credentials-secure/)

Pod `consumer` in `m1-app` gets the secret `api-creds` as an environment variable. Change it so the
token is only available as the file `/etc/api/token` (read-only mount) and no secret environment
variable is used anymore.

### Task 11 – RuntimeClass (7 points) · Microservice vulnerabilities

📖 Docs: [RuntimeClass](https://kubernetes.io/docs/concepts/containers/runtime-class/)

Create a RuntimeClass `m1-sandbox` with handler `runsc`. Create a Deployment `isolated` in `m1-app`
(`nginx:1.27-alpine`, 1 replica) that uses it. (The pods won't start in kind – that's expected.)

### Task 12 – Image scanning (7 points) · Supply chain

📖 Docs: [Trivy](https://trivy.dev/)

Scan the images of all pods in `m1-images` with Trivy. Delete every pod whose image has at least one
`CRITICAL` vulnerability. Leave the others running.

### Task 13 – Admission policy (7 points) · Supply chain

📖 Docs: [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/) · [Admission controllers](https://kubernetes.io/docs/reference/access-authn-authz/admission-controllers/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

Create a ValidatingAdmissionPolicy `m1-no-latest` with a binding that **denies** pods in namespaces
labeled `m1-policy=enforced` if any container image uses the tag `:latest` or has no tag at all.
Label `m1-app` accordingly.

### Task 14 – Dockerfile (6 points) · Supply chain

📖 Docs: [Dockerfile reference](https://docs.docker.com/reference/dockerfile/)

Fix `/tmp/m1-Dockerfile` in place: pin the base image to `node:22-alpine`, remove the secret, run as
the user `node`. Keep everything else.

### Task 15 – Falco (7 points) · Monitoring & runtime

📖 Docs: [Falco rules](https://falco.org/docs/concepts/rules/) · [Falco outputs](https://falco.org/docs/concepts/outputs/)

One Deployment in `m1-runtime` regularly reads a sensitive file. Find it with Falco, write its name
to `/tmp/m1-falco.txt` and scale it to 0.

### Task 16 – Audit logging (7 points) · Monitoring & runtime

📖 Docs: [Auditing](https://kubernetes.io/docs/tasks/debug/debug-cluster/audit/)

Create the audit policy `/etc/kubernetes/audit/m1-policy.yaml` on `cks-control-plane` and switch the
API server to it:
- don't log anything in stage `RequestReceived`,
- log `secrets` and `configmaps` at level `Metadata`,
- log `deployments` changes in namespace `m1-app` at level `Request`,
- log nothing else.

Keep the existing audit log path.

### Task 17 – Immutability (6 points) · Monitoring & runtime

📖 Docs: [crictl](https://kubernetes.io/docs/tasks/debug/debug-cluster/crictl/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

Make Deployment `frontend` in `m1-runtime` immutable: read-only root filesystem, no privilege
escalation. It must still have 1 ready replica.

---

Check: `./mock-exams/exam-1/verify.sh` · Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
