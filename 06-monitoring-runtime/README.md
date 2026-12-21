# Domain 6 – Monitoring, Logging and Runtime Security (20 %)

Competencies from the curriculum:
- Perform behavioral analytics to detect malicious activities
- Detect threats within physical infrastructure, apps, networks, data, users and workloads
- Investigate and identify phases of attack and bad actors within the environment
- Ensure immutability of containers at runtime
- Use Kubernetes audit logs to monitor access

Add-on: `./setup/install.sh falco`

```bash
kubectl apply -f 06-monitoring-runtime/scenarios/suspicious.yaml
```

> Falco runs as a DaemonSet in namespace `falco`. Logs: `kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco`.
> Rules: `kubectl -n falco get cm falco-rules -o yaml` (defaults) – custom rules go into
> `customRules` via Helm or a separate rules file.

---

## Task 6.1 – Falco: detect a shell ⏱ 6 min

📖 Docs: [Falco rules](https://falco.org/docs/concepts/rules/) · [Falco outputs](https://falco.org/docs/concepts/outputs/)

1. Start an interactive shell in the `web` pod (`kubectl exec -it`) and run `id` in it.
2. Find the corresponding Falco alert. Which rule fired?
3. Write `<namespace>/<pod>` of the **other** pod in namespace `runtime` that Falco reports for
   reading a sensitive file to `/tmp/falco-shadow.txt`.

---

## Task 6.2 – Custom Falco rule ⏱ 10 min

📖 Docs: [Falco rules](https://falco.org/docs/concepts/rules/) · [Falco outputs](https://falco.org/docs/concepts/outputs/) · [Using Helm](https://helm.sh/docs/intro/using_helm/)

Write a Falco rule `Package manager in container` (priority `WARNING`) that fires when `apk`, `apt`,
`apt-get`, `yum`, `dnf` or `pip` is **executed** inside a container. The output must contain the
time, container name, image, user name and the command line – in this format:
```
%evt.time,%container.name,%container.image.repository,%user.name,%proc.cmdline
```
Load it via `helm upgrade` (`customRules`) and trigger it with `kubectl -n runtime exec deploy/web -- apk info`.

---

## Task 6.3 – Detect a miner ⏱ 6 min

📖 Docs: [crictl](https://kubernetes.io/docs/tasks/debug/debug-cluster/crictl/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

Something in the cluster connects to a mining pool.
1. Find the pod (namespace and name) using Falco and/or by inspecting processes
   (`crictl ps`, `ps` on the node via `docker exec`, `/proc`).
2. Write `<namespace>/<pod>,<process name>` to `/tmp/miner.txt`.
3. Scale the responsible Deployment to 0 replicas.

---

## Task 6.4 – Audit policy ⏱ 10 min

📖 Docs: [Auditing](https://kubernetes.io/docs/tasks/debug/debug-cluster/audit/)

The cluster already writes audit logs (`/var/log/kubernetes/audit/audit.log` on `cks-control-plane`,
policy at `/etc/kubernetes/audit/policy.yaml` – mounted from `setup/audit/policy.yaml`).
Change the policy so that:
- `secrets` in **all** namespaces are logged at level `Metadata` (never with request bodies),
- `pods` changes (`create`, `update`, `patch`, `delete`) in namespace `audit-lab` are logged at level `RequestResponse`,
- `get`/`list`/`watch` on `events` and `endpoints` are **not** logged,
- everything else is logged at `Metadata`,
- the stage `RequestReceived` is omitted.

Restart the API server (`./setup/restart-apiserver.sh`) and confirm it is healthy.

---

## Task 6.5 – Investigate the audit log ⏱ 8 min

📖 Docs: [Auditing](https://kubernetes.io/docs/tasks/debug/debug-cluster/audit/)

```bash
./06-monitoring-runtime/scenarios/audit-actions.sh
```
Using **only** the audit log on `cks-control-plane`, answer:
1. Which user created the privileged pod `escape` in `audit-lab`? → `/tmp/audit-pod-creator.txt`
2. Which user read and deleted the secret `stolen`? → `/tmp/audit-secret-user.txt`
3. Extract all audit events of that user into `/tmp/audit-intruder.json` (one JSON object per line).
4. Contain the incident: remove the user's permissions and delete the pod.

---

## Task 6.6 – Immutability at runtime ⏱ 6 min

📖 Docs: [crictl](https://kubernetes.io/docs/tasks/debug/debug-cluster/crictl/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/) · [Volumes](https://kubernetes.io/docs/concepts/storage/volumes/)

1. Find all pods in namespace `runtime` that are **not** immutable: they run privileged or don't have
   `readOnlyRootFilesystem: true`. Write their names to `/tmp/mutable-pods.txt`.
2. Delete the privileged pod's Deployment.
3. Make the Deployment `web` immutable (read-only root filesystem + emptyDirs where nginx writes) –
   it must still be ready.

---

## Task 6.7 – Behavioral analysis without tools ⏱ 5 min

📖 Docs: [crictl](https://kubernetes.io/docs/tasks/debug/debug-cluster/crictl/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

Without Falco: which syscalls does the `shell-spawner` container make? Use `strace` on the node
(`docker exec cks-worker…`), or find its processes in `/proc` and show their parent chain.
How do you get from a container ID (`crictl ps`) to the host PID and back to the pod?

---

✅ Check: `./06-monitoring-runtime/verify.sh`
📖 Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
