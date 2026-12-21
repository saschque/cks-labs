# Domain 4 – Minimize Microservice Vulnerabilities (20 %)

Competencies from the curriculum:
- Use appropriate pod security standards
- Manage Kubernetes secrets
- Understand and implement isolation techniques (multi-tenancy, sandboxed containers, etc.)
- Implement Pod-to-Pod encryption (Cilium, Istio)

Add-on for 4.7: `./setup/install.sh istio`

---

## Task 4.1 – Pod Security Standards ⏱ 6 min

📖 Docs: [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/) · [Enforce via namespace labels](https://kubernetes.io/docs/tasks/configure-pod-container/enforce-standards-namespace-labels/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

1. Create the namespace `prod` that **enforces** `baseline`, and **warns** and **audits** `restricted`
   (all at version `latest`).
2. Create the namespace `sandbox` that enforces `restricted`.
3. Check **before** labeling which existing pods in namespace `kube-system` would violate
   `restricted` (dry run on the namespace label).
4. Create a Deployment `api` in `sandbox` (`nginxinc/nginx-unprivileged:1.27-alpine`) that is admitted.

---

## Task 4.2 – Encryption at rest ⏱ 12 min

📖 Docs: [Encrypting data at rest](https://kubernetes.io/docs/tasks/administer-cluster/encrypt-data/) · [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/)

Secrets are stored unencrypted in etcd.
1. Prove it: create the Secret `default/plain` (`password=visible`) and read it **directly from etcd**
   (`etcdctl get /registry/secrets/default/plain`).
2. Create an `EncryptionConfiguration` at `/etc/kubernetes/enc/enc.yaml` on `cks-control-plane` that
   encrypts **secrets** with `aescbc` (new 32-byte key) and still reads unencrypted data (`identity`
   as fallback).
3. Configure the API server to use it (flag + volume mount) and wait until it is back.
4. Re-encrypt **all** existing secrets and verify in etcd that `default/plain` now starts with
   `k8s:enc:aescbc:v1:`.

---

## Task 4.3 – Handle secrets carefully ⏱ 5 min

📖 Docs: [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/) · [Distribute credentials](https://kubernetes.io/docs/tasks/inject-data-application/distribute-credentials-secure/) · [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/)

1. Create a Secret `app-db` (`password=S3cure!`) in `prod`.
2. Create a pod `db-client` (busybox, sleep, compliant with `baseline`) that gets the password as a
   **file** at `/run/secrets/db/password` with mode `0400` – **not** as an environment variable.
3. Why are environment variables a worse place for secrets?
4. Who can read the Secret? Check which ServiceAccounts and users in `prod` can `get secrets`.

---

## Task 4.4 – Sandboxed containers (RuntimeClass) ⏱ 6 min

📖 Docs: [RuntimeClass](https://kubernetes.io/docs/concepts/containers/runtime-class/)

1. Create a `RuntimeClass` `gvisor` with handler `runsc`.
2. Create a pod `sandboxed` (`nginx:1.27`) in `sandbox` that uses it. In kind it will fail – read the
   event and explain why.
3. 🖥 VM lab: install gVisor (`runsc`) on a node, register the handler in containerd and run the pod.
   How can you tell from inside the pod that it runs in gVisor (`dmesg`)?

---

## Task 4.5 – Multi-tenancy ⏱ 6 min

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/) · [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/)

Set up namespace `tenant-red` as an isolated tenant:
- default deny for ingress, allow traffic only from within `tenant-red`,
- ResourceQuota (`requests.cpu: 2`, `requests.memory: 2Gi`, max. 20 pods) and a LimitRange with defaults,
- Pod Security `restricted` enforced,
- the group `red-team` gets `edit` only in `tenant-red`.

---

## Task 4.6 – Harden an insecure workload ⏱ 8 min

📖 Docs: [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/) · [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

```bash
kubectl apply -f 04-microservice-vulnerabilities/scenarios/insecure-app.yaml
```
The Deployment `payments/gateway` violates almost every best practice. List all problems in
`/tmp/gateway-issues.txt` (one per line) and fix the Deployment so that it is admitted under the
`restricted` Pod Security Standard (label the namespace accordingly). The API key must still be
available to the app (as a file).
Non-root variant of the image: `nginxinc/nginx-unprivileged:1.27-alpine` (listens on port 8080).

---

## Task 4.7 – Pod-to-pod encryption with Istio ⏱ 10 min

📖 Docs: [Istio PeerAuthentication](https://istio.io/latest/docs/reference/config/security/peer_authentication/)

1. Create namespace `mesh` with sidecar injection, deploy `httpbin` (`kennethreitz/httpbin`, service
   port 80) and a client `sleep` (`curlimages/curl`, `sleep infinity`) in it.
2. Enforce **STRICT** mTLS in `mesh`.
3. Show that a client in a namespace **without** sidecar can't talk to `httpbin` anymore, while
   `mesh/sleep` can.
4. Alternative with Cilium 🖥 VM lab: how would you enable transparent encryption (WireGuard)?

---

✅ Check: `./04-microservice-vulnerabilities/verify.sh`
📖 Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
