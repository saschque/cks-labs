# CKS Labs – Practice exercises for the Certified Kubernetes Security Specialist

Hands-on exercises for the **CKS** exam by the Linux Foundation / CNCF.
The exam is **performance-based**: about 15–20 tasks in 120 minutes on live clusters, using the
command line. A valid CKA is required to take it. This repo mirrors the six official domains and
runs on a local [kind](https://kind.sigs.k8s.io) cluster.

| # | Domain | Weight | Folder |
|---|--------|--------|--------|
| 1 | Cluster Setup | 15 % | [`01-cluster-setup`](01-cluster-setup/) |
| 2 | Cluster Hardening | 15 % | [`02-cluster-hardening`](02-cluster-hardening/) |
| 3 | System Hardening | 10 % | [`03-system-hardening`](03-system-hardening/) |
| 4 | Minimize Microservice Vulnerabilities | 20 % | [`04-microservice-vulnerabilities`](04-microservice-vulnerabilities/) |
| 5 | Supply Chain Security | 20 % | [`05-supply-chain`](05-supply-chain/) |
| 6 | Monitoring, Logging and Runtime Security | 20 % | [`06-monitoring-runtime`](06-monitoring-runtime/) |

Plus:
- [`mock-exams/`](mock-exams/) – full mock exams (120 min, 100 points, automatic scoring)
- [`CHEATSHEET.md`](CHEATSHEET.md) – the most important commands at a glance

> ⚠️ The official curriculum (github.com/cncf/curriculum) is the reference. Check before the
> exam whether the competencies, tools or the Kubernetes version have changed.

## Quick start

```bash
# 1. Create a local cluster (kind: 1 control plane + 2 workers, audit logging, seccomp profiles)
./setup/create-cluster.sh

# 2. Add-ons: Traefik (Ingress), Falco (runtime security), optionally Istio (mTLS)
./setup/install.sh traefik falco
./setup/install.sh istio

# 3. Work through the tasks
cat 01-cluster-setup/README.md

# 4. Check your result
./01-cluster-setup/verify.sh
```

Requirements: Docker, kind, kubectl, helm, jq, openssl, curl, python3 with PyYAML.
Security tools (locally or via `docker run`): trivy, kubesec, kube-linter, cosign, kube-bench (runs as a Job).

## Low on RAM? (8 GB laptops)

```bash
LITE=1 ./setup/install.sh falco         # smaller resource requests for Falco and Istio
./setup/resources.sh                    # what uses CPU/memory right now?
./setup/uninstall.sh istio              # remove add-ons you don't need at the moment
```

- **Only install add-ons when a domain needs them:** Traefik for 1.4, Falco for domain 6,
  Istio only for 4.7 / mock exam 3. Never run Falco and Istio together unless a task needs both.
- **Trivy:** keep the vulnerability DB cache between runs (`-v ~/.cache/trivy:/root/.cache/` with
  Docker) – re-downloading it costs time and memory. Delete scanned images afterwards
  (`docker image prune -a`), they fill up the disk quickly.
- **Local registry** (5.6 / mock exam 4): `./setup/uninstall.sh registry` when you're done.
- **Start over between domains:** `kind delete cluster --name cks && ./setup/create-cluster.sh`
  takes about a minute and frees everything.
- **Close the rest:** browser tabs and IDEs compete for the same RAM.
- **Windows/WSL2:** cap the VM in `%UserProfile%\\.wslconfig` (`[wsl2]` → `memory=5GB`, `swap=4GB`),
  otherwise Windows and Docker fight over the RAM.
- The three-node cluster itself needs roughly 1.5–2 GB; many tasks rely on the worker nodes, so
  there is no single-node mode here.

### kind vs. real machines

kind nodes are Docker containers, so `docker exec -it cks-control-plane bash` is your "SSH".
Static pod manifests, the kubelet config, audit logs, seccomp profiles, `crictl` and `systemctl`
work inside them like on a real node. The cluster is created with:
- audit logging enabled (policy in [`setup/audit/policy.yaml`](setup/audit/policy.yaml), log at
  `/var/log/kubernetes/audit/audit.log` on the control plane),
- seccomp profiles from [`setup/seccomp/`](setup/seccomp/) mounted on every node
  (`localhostProfile: profiles/<file>`),
- a containerd registry config for the local registry used in the signing tasks.

Some topics need real VMs (kubeadm upgrades, gVisor, AppArmor on hosts without it, Cilium
encryption): those tasks are marked **🖥 VM lab** and come with complete command sequences.

## Structure

```
0X-domain/
├── README.md        # tasks (scenario, requirements, time estimate)
├── SOLUTIONS.md     # reference solutions (only look AFTER your own attempt!)
├── verify.sh        # automatic check of your solution
└── scenarios/       # manifests and scripts that create insecure or suspicious setups
```

Helpers:
```bash
./setup/restart-apiserver.sh                        # after changing files the API server reads at start-up
./05-supply-chain/scenarios/local-registry.sh       # local OCI registry on localhost:5001
```

## Mock exams

Each exam: `setup.sh` (prepares the scenario) → 120 min timer → `verify.sh` (point-based scoring,
pass mark 66 %) → `SOLUTIONS.md`. Use a fresh cluster for each exam
(`kind delete cluster --name cks && ./setup/create-cluster.sh`) – several tasks change the API
server or kubelet configuration.

## Study strategy

1. **Static pod manifests are your daily bread:** API server flags, audit logging, encryption at
   rest and admission plugins all mean editing `/etc/kubernetes/manifests/kube-apiserver.yaml`.
   Always back it up **outside** the manifests folder and know how to debug a crashing API server
   (`crictl ps -a`, `crictl logs`, `/var/log/pods`).
2. **Know the tools:** Falco rules and output fields, `trivy image`, `kubesec scan`, kube-bench
   output, AppArmor (`apparmor_parser`, `aa-status`), seccomp profiles, `etcdctl`.
3. **securityContext by heart:** `runAsNonRoot`, `readOnlyRootFilesystem`,
   `allowPrivilegeEscalation`, `capabilities.drop: ["ALL"]`, `seccompProfile`, `appArmorProfile`.
4. **Know the docs:** NetworkPolicy, Pod Security Standards, EncryptionConfiguration, audit
   policy, RuntimeClass and ValidatingAdmissionPolicy examples are all on kubernetes.io.
5. **Time management:** skim all tasks, do quick wins first, flag long ones, come back later.

## Progress

- [ ] Domain 1 – Cluster setup
- [ ] Domain 2 – Cluster hardening
- [ ] Domain 3 – System hardening
- [ ] Domain 4 – Microservice vulnerabilities
- [ ] Domain 5 – Supply chain security
- [ ] Domain 6 – Monitoring, logging and runtime security
- [ ] Mock exam 1 ≥ 66 %
- [ ] Mock exam 2 ≥ 66 %
- [ ] Mock exam 3 ≥ 66 %
- [ ] Mock exam 4 ≥ 66 % in < 120 min
