# Domain 2 – Cluster Hardening (15 %)

Competencies from the curriculum:
- Use Role Based Access Controls to minimize exposure
- Exercise caution in using service accounts e.g. disable defaults, minimize permissions on newly created ones
- Restrict access to Kubernetes API
- Upgrade Kubernetes to avoid vulnerabilities

```bash
kubectl apply -f 02-cluster-hardening/scenarios/rbac.yaml
```

---

## Task 2.1 – Least privilege for an application ⏱ 6 min

📖 Docs: [RBAC](https://kubernetes.io/docs/reference/access-authn-authz/rbac/) · [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/) · [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/)

The ServiceAccount `shop/shop-app` has a Role with `*` on everything. The application only needs
to **read ConfigMaps** and **read and update one Secret named `shop-db`** in namespace `shop`.
Reduce the Role `shop-app` to exactly that and verify with `kubectl auth can-i`.

---

## Task 2.2 – ServiceAccount defaults ⏱ 5 min

📖 Docs: [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/) · [Service account tokens](https://kubernetes.io/docs/concepts/security/service-accounts/)

1. The Deployment `shop/reports` uses the `default` ServiceAccount and has a token mounted that it
   never uses. Create a dedicated ServiceAccount `reports` without automatic token mounting and use it.
2. Disable automatic token mounting for the `default` ServiceAccount in namespace `shop`.
3. Check inside a `reports` pod that no token is mounted anymore.

---

## Task 2.3 – Find dangerous bindings ⏱ 6 min

📖 Docs: [RBAC](https://kubernetes.io/docs/reference/access-authn-authz/rbac/) · [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/)

1. List every subject that has `cluster-admin` through a ClusterRoleBinding. Write the
   ServiceAccounts among them (`namespace/name`) to `/tmp/cluster-admin-sas.txt`.
2. `tools/helm-runner` only needs to manage resources in namespace `tools`. Replace its
   cluster-admin binding with `admin` in namespace `tools`.

---

## Task 2.4 – Anonymous access ⏱ 5 min

📖 Docs: [Authentication](https://kubernetes.io/docs/reference/access-authn-authz/authentication/) · [Securing a cluster](https://kubernetes.io/docs/tasks/administer-cluster/securing-a-cluster/)

1. Test what an anonymous request can do: `curl -sk https://127.0.0.1:<port>/api/v1/namespaces/default/pods`
   (port from `kubectl config view`).
2. Find and remove the binding that gives `system:anonymous` access to resources.
3. Why can't you just set `--anonymous-auth=false` on a kubeadm API server without further changes?

---

## Task 2.5 – Long-lived tokens ⏱ 4 min

📖 Docs: [Service account tokens](https://kubernetes.io/docs/concepts/security/service-accounts/)

1. Find all Secrets of type `kubernetes.io/service-account-token` in the cluster (excluding
   `kube-system`). Write them to `/tmp/legacy-tokens.txt` (`namespace/name`) and delete them.
2. How does a workload get a token instead – and why is that better?

---

## Task 2.6 – Secure the kubelet API ⏱ 7 min

📖 Docs: [Kubelet authn/authz](https://kubernetes.io/docs/reference/access-authn-authz/kubelet-authn-authz/)

```bash
./02-cluster-hardening/scenarios/break-kubelet.sh
```
The kubelet on `cks-worker` now allows anonymous requests and authorizes everything.
1. Show the problem: `docker exec cks-control-plane curl -sk https://<cks-worker-ip>:10250/pods | head -c 200`.
2. Fix the kubelet configuration (anonymous auth off, authorization via the API server) and restart it.
3. Check that the request now returns `Unauthorized`.

---

## Task 2.7 – Restrict the API server ⏱ 5 min

📖 Docs: [Authentication](https://kubernetes.io/docs/reference/access-authn-authz/authentication/) · [Securing a cluster](https://kubernetes.io/docs/tasks/administer-cluster/securing-a-cluster/)

On `cks-control-plane`, check the API server manifest and answer in `/tmp/apiserver.txt`
(`key=value`, one per line):
- `authorization_mode=` the configured authorization modes
- `node_restriction=` `yes` if the `NodeRestriction` admission plugin is enabled
- `insecure_port=` `yes` if the API server listens without TLS (HTTP) anywhere
- `profiling=` the value of `--profiling` (or `default`)

Then make sure the API server is only reachable on the node's internal address (theory: which
flag/firewall setting would you use in a cloud environment?).

---

## Task 2.8 – Upgrade Kubernetes 🖥 VM lab ⏱ 15 min

📖 Docs: [Upgrading kubeadm clusters](https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/) · [Releases](https://kubernetes.io/releases/)

Keeping Kubernetes up to date is a security control. On a kubeadm VM cluster, upgrade the
control plane and one worker by one minor version (see the CKA labs for the full procedure) and
answer: how long is a Kubernetes minor version supported with patches?

---

✅ Check: `./02-cluster-hardening/verify.sh`
📖 Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
