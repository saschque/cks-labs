# Domain 3 – System Hardening (10 %)

Competencies from the curriculum:
- Minimize host OS footprint (reduce attack surface)
- Using least-privilege identity and access management
- Minimize external access to the network
- Appropriately use kernel hardening tools such as AppArmor, seccomp

Preparation: `kubectl create ns hardening`

The kind cluster mounts `setup/seccomp/` as `/var/lib/kubelet/seccomp/profiles/` on every node.

---

## Task 3.1 – seccomp RuntimeDefault ⏱ 4 min

📖 Docs: [seccomp](https://kubernetes.io/docs/tutorials/security/seccomp/)

1. Create a pod `rt-default` (busybox, `sleep 3600`) that uses the container runtime's default
   seccomp profile.
2. Check inside the container (`grep Seccomp /proc/1/status`) that seccomp is active (mode `2`).
3. How do you make `RuntimeDefault` the default for **all** pods on a node?

---

## Task 3.2 – Custom seccomp profile ⏱ 6 min

📖 Docs: [seccomp](https://kubernetes.io/docs/tutorials/security/seccomp/)

The profile `setup/seccomp/deny-chmod.json` blocks the `chmod` family of syscalls.
The kind nodes mount `setup/seccomp/` at `/var/lib/kubelet/seccomp/profiles/`.
1. Create a pod `no-chmod` (busybox, `sleep 3600`) that uses this profile (type `Localhost`).
2. Show that `chmod 777 /tmp` fails inside the pod while `touch /tmp/x` works.
3. Create a pod `audit-seccomp` with `setup/seccomp/audit.json` (logs every syscall). Where would you
   find the logged syscalls on a node?

---

## Task 3.3 – AppArmor ⏱ 8 min

📖 Docs: [AppArmor](https://kubernetes.io/docs/tutorials/security/apparmor/) · [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/)

> Needs a Linux host with AppArmor enabled (e.g. Ubuntu). kind nodes share the host kernel, so a
> profile loaded on the host is available to all nodes. On macOS/Windows, read along or use a VM.

1. Load the profile `scenarios/apparmor-deny-write` on the host (`sudo apparmor_parser -q <file>`)
   and check it with `sudo aa-status | grep k8s-deny-write`.
2. Create a pod `aa-pod` (busybox, `sleep 3600`) whose container uses this profile
   (`securityContext.appArmorProfile`).
3. Show that `touch /tmp/x` fails inside the pod.
4. What happens if a pod references a profile that is not loaded on its node?

---

## Task 3.4 – Minimize the host attack surface ⏱ 6 min

📖 Docs: [Securing a cluster](https://kubernetes.io/docs/tasks/administer-cluster/securing-a-cluster/)

```bash
kubectl apply -f 03-system-hardening/scenarios/host-footprint.yaml
```
1. On node `cks-worker`, list all listening TCP ports and their processes (`ss -tlpn`).
   Something listens on port 4444.
2. Find out which pod opens it (`crictl ps`, `crictl inspect`) and write `namespace/pod` to
   `/tmp/port-4444.txt`.
3. The workload is not needed anymore – remove it. Which three settings in its pod spec made it
   dangerous?

---

## Task 3.5 – File permissions on nodes ⏱ 4 min

📖 Docs: [Securing a cluster](https://kubernetes.io/docs/tasks/administer-cluster/securing-a-cluster/)

```bash
./03-system-hardening/scenarios/break-perms.sh
```
CIS benchmark section 4 requires restrictive permissions on kubelet files. Fix the permissions of
`/var/lib/kubelet/config.yaml` and `/etc/kubernetes/kubelet.conf` on `cks-worker` (owner `root:root`,
mode `600`).

---

## Task 3.6 – Least privilege for workloads ⏱ 5 min

📖 Docs: [Security context](https://kubernetes.io/docs/tasks/configure-pod-container/security-context/) · [Volumes](https://kubernetes.io/docs/concepts/storage/volumes/) · [Service accounts](https://kubernetes.io/docs/tasks/configure-pod-container/configure-service-account/)

Create a Deployment `least-priv` in `hardening` (`nginxinc/nginx-unprivileged:1.27-alpine`) that:
runs as a non-root UID, has a read-only root filesystem (with writable `emptyDir`s for `/tmp`
and `/var/cache/nginx`), drops all capabilities, disallows privilege escalation, does not mount a
ServiceAccount token and uses `RuntimeDefault` seccomp.

---

## Task 3.7 – Minimize external network access ⏱ 5 min

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/)

Pods with `app=fetcher` in `hardening` may only connect to DNS and to the external network
`203.0.113.0/24` on TCP 443 – nothing else, including other pods. Name: `fetcher-egress`.

---

✅ Check: `./03-system-hardening/verify.sh`
📖 Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
