# Domain 1 – Cluster Setup (15 %)

Competencies from the curriculum:
- Use Network security policies to restrict cluster level access
- Use CIS benchmark to review the security configuration of Kubernetes components (etcd, kubelet, kubedns, kubeapi)
- Properly set up Ingress with TLS
- Protect node metadata and endpoints
- Verify platform binaries before deploying

Add-on for 1.4: `./setup/install.sh traefik`

---

## Task 1.1 – Default deny ⏱ 5 min

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

In namespace `team-a` (create it, with two pods `web` (`nginx:1.27`, label `app=web`) and `client`
(busybox, `sleep infinity`, label `app=client`)):
1. `default-deny`: deny **all** ingress and egress traffic.
2. `allow-dns`: allow DNS egress to CoreDNS only.
3. `client-to-web`: allow `app=client` → `app=web` on TCP 80 (both directions of the policy needed).
4. Verify that `client` can reach `web` and nothing else (e.g. not `kubernetes.default`).

---

## Task 1.2 – Protect the node metadata endpoint ⏱ 5 min

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

Cloud VMs expose instance metadata (credentials!) on `169.254.169.254`. In namespace `team-a`,
create a pod `crawler` (busybox, `sleep infinity`, label `app=crawler`) and a policy `deny-metadata`
that allows pods with `app=crawler` egress to **everything except** `169.254.169.254/32`.
How does it interact with `default-deny` from 1.1?

---

## Task 1.3 – CIS benchmark with kube-bench ⏱ 12 min

📖 Docs: [kube-bench](https://github.com/aquasecurity/kube-bench) · [Jobs](https://kubernetes.io/docs/concepts/workloads/controllers/job/)

1. Run kube-bench as a Job on the control-plane node
   (`https://raw.githubusercontent.com/aquasecurity/kube-bench/main/job-master.yaml`) and on a worker
   (`job-node.yaml`). Read the results with `kubectl logs`.
2. Write the IDs of all **FAIL** results for the control plane to `/tmp/kube-bench-fails.txt`.
3. Fix these checks on `cks-control-plane`:
   - `1.2.x` – the API server must run with `--profiling=false`,
   - `1.3.x` – the controller manager must run with `--profiling=false`,
   - `1.4.x` – the scheduler must run with `--profiling=false`.
4. Rerun the control-plane job and confirm the three checks pass.

---

## Task 1.4 – Ingress with TLS ⏱ 6 min

📖 Docs: [Ingress](https://kubernetes.io/docs/concepts/services-networking/ingress/) · [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/)

1. Deploy `nginx:1.27` as `secure-web` with a service in namespace `web`.
2. Create a certificate and key for `secure.cks.lab` (`openssl`, CN + SAN) and the TLS Secret `secure-web-tls`.
3. Create an Ingress `secure-web` (class `traefik`) that serves the host **only via TLS**.
   Traefik: the annotation `traefik.ingress.kubernetes.io/router.entrypoints: websecure` binds a
   router to the TLS entrypoint only.
4. Test: `curl -vk --resolve secure.cks.lab:30443:127.0.0.1 https://secure.cks.lab:30443/` and check
   that the presented certificate is yours.

---

## Task 1.5 – Verify platform binaries ⏱ 5 min

📖 Docs: [Releases](https://kubernetes.io/releases/)

```bash
./01-cluster-setup/scenarios/binaries.sh
```
1. In `/tmp/cks-binaries/`, find the binary whose checksum doesn't match `SHA512SUMS`. Write its name
   to `/tmp/tampered.txt` and delete it.
2. Verify that the `kubelet` binary on node `cks-worker` matches the official release:
   find the version, download the official SHA-512 (`https://dl.k8s.io/release/<version>/bin/linux/<arch>/kubelet.sha512`)
   and compare.

---

## Task 1.6 – Restrict access to sensitive endpoints ⏱ 6 min

📖 Docs: [Network policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

```bash
kubectl apply -f 01-cluster-setup/scenarios/exposed.yaml
```
The admin UI in `admin-tools` is exposed on every node via NodePort 30999.
1. Make it reachable **only inside the cluster** (no NodePort).
2. Only pods with `role=operator` in namespaces labeled `team=ops` may reach it.
3. Which kubelet ports exist on a node, and how can you check that the kubelet does not allow
   anonymous access? (`docker exec cks-worker cat /var/lib/kubelet/config.yaml`)

---

✅ Check: `./01-cluster-setup/verify.sh`
📖 Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
