# Domain 3 – Solutions

> Only look after your own attempt!

## 3.1 – seccomp RuntimeDefault
```yaml
apiVersion: v1
kind: Pod
metadata: {name: rt-default, namespace: hardening}
spec:
  securityContext:
    seccompProfile: {type: RuntimeDefault}
  containers: [{name: c, image: "busybox:1.36", command: ["sleep", "3600"]}]
```
```bash
kubectl -n hardening exec rt-default -- grep Seccomp /proc/1/status     # Seccomp: 2
```
Node-wide default: kubelet option `seccompDefault: true` in `/var/lib/kubelet/config.yaml`
(or `--seccomp-default`), then restart the kubelet. Without it, pods run `Unconfined` unless they
ask for a profile.

## 3.2 – Custom seccomp profile
```yaml
apiVersion: v1
kind: Pod
metadata: {name: no-chmod, namespace: hardening}
spec:
  securityContext:
    seccompProfile:
      type: Localhost
      localhostProfile: profiles/deny-chmod.json     # relative to /var/lib/kubelet/seccomp
  containers: [{name: c, image: "busybox:1.36", command: ["sleep", "3600"]}]
---
apiVersion: v1
kind: Pod
metadata: {name: audit-seccomp, namespace: hardening}
spec:
  securityContext:
    seccompProfile: {type: Localhost, localhostProfile: profiles/audit.json}
  containers: [{name: c, image: "busybox:1.36", command: ["sleep", "3600"]}]
```
```bash
kubectl -n hardening exec no-chmod -- chmod 777 /tmp      # Operation not permitted
kubectl -n hardening exec no-chmod -- touch /tmp/x        # works
```
`SCMP_ACT_LOG` writes to the kernel audit log: `/var/log/syslog` or `journalctl -k` on the node
(in kind: on the **host**, since the kernel is shared). If the profile file is missing on the node,
the pod fails with `CreateContainerError`.

## 3.3 – AppArmor
```bash
sudo apparmor_parser -q 03-system-hardening/scenarios/apparmor-deny-write
sudo aa-status | grep k8s-deny-write
```
```yaml
apiVersion: v1
kind: Pod
metadata: {name: aa-pod, namespace: hardening}
spec:
  containers:
    - name: c
      image: busybox:1.36
      command: ["sleep", "3600"]
      securityContext:
        appArmorProfile:
          type: Localhost
          localhostProfile: k8s-deny-write
```
```bash
kubectl -n hardening exec aa-pod -- touch /tmp/x          # Permission denied
kubectl -n hardening exec aa-pod -- cat /proc/1/attr/current   # k8s-deny-write (enforce)
```
A missing profile → the pod is rejected/blocked with an error like `apparmor profile not found`.
Before Kubernetes 1.30 this was configured with the annotation
`container.apparmor.security.beta.kubernetes.io/<container>: localhost/<profile>`.
On a real cluster, load the profile on **every** node (e.g. with a DaemonSet or config management).

## 3.4 – Minimize the host attack surface
```bash
docker exec cks-worker ss -tlpn | grep 4444            # httpd, pid X
docker exec cks-worker crictl ps | grep exporter
docker exec cks-worker crictl inspect <container-id> | jq -r '.status.labels["io.kubernetes.pod.namespace"] + "/" + .status.labels["io.kubernetes.pod.name"]'
echo "monitoring-legacy/$(kubectl -n monitoring-legacy get pods -o jsonpath='{.items[?(@.spec.nodeName=="cks-worker")].metadata.name}')" > /tmp/port-4444.txt
kubectl delete ns monitoring-legacy
```
Dangerous settings: `hostNetwork: true` (listens on the node's interfaces), `hostPID: true` (sees
and can signal all node processes), `privileged: true` + `hostPath: /` (full root access to the node).
On real nodes, also remove unneeded packages and services (`systemctl list-units --type=service`,
`apt list --installed`) and close unused ports.

## 3.5 – File permissions on nodes
```bash
docker exec cks-worker sh -c 'chown root:root /var/lib/kubelet/config.yaml /etc/kubernetes/kubelet.conf \
  && chmod 600 /var/lib/kubelet/config.yaml /etc/kubernetes/kubelet.conf \
  && stat -c "%a %U:%G %n" /var/lib/kubelet/config.yaml /etc/kubernetes/kubelet.conf'
```

## 3.6 – Least privilege for workloads
```yaml
apiVersion: apps/v1
kind: Deployment
metadata: {name: least-priv, namespace: hardening}
spec:
  selector: {matchLabels: {app: least-priv}}
  template:
    metadata: {labels: {app: least-priv}}
    spec:
      automountServiceAccountToken: false
      securityContext:
        runAsNonRoot: true
        runAsUser: 101
        seccompProfile: {type: RuntimeDefault}
      containers:
        - name: web
          image: nginxinc/nginx-unprivileged:1.27-alpine
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities: {drop: ["ALL"]}
          volumeMounts:
            - {name: tmp, mountPath: /tmp}
            - {name: cache, mountPath: /var/cache/nginx}
      volumes:
        - {name: tmp, emptyDir: {}}
        - {name: cache, emptyDir: {}}
```

## 3.7 – Minimize external network access
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: fetcher-egress, namespace: hardening}
spec:
  podSelector: {matchLabels: {app: fetcher}}
  policyTypes: [Egress]
  egress:
    - to:
        - namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: kube-system}}
          podSelector: {matchLabels: {k8s-app: kube-dns}}
      ports: [{protocol: UDP, port: 53}, {protocol: TCP, port: 53}]
    - to:
        - ipBlock: {cidr: 203.0.113.0/24}
      ports: [{protocol: TCP, port: 443}]
```
On the node level, the same idea is a host firewall (`ufw`/`iptables`/cloud security groups) that
only opens the ports Kubernetes needs (6443, 10250, 2379-2380 for etcd peers, NodePort range).
