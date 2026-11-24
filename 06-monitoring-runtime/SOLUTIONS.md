# Domain 6 – Solutions

> Only look after your own attempt!

## 6.1 – Falco: detect a shell
```bash
kubectl -n runtime exec -it deploy/web -- sh -c id
kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=5m | grep -i shell
# Notice  A shell was spawned in a container with an attached terminal ... (rule: Terminal shell in container)
kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=10m | grep -iE 'sensitive|shadow'
# Warning Sensitive file opened for reading by non-trusted program (file=/etc/shadow ... k8s_ns=runtime k8s_pod_name=shell-spawner-...)
POD=$(kubectl -n runtime get pod -l app=shell-spawner -o jsonpath='{.items[0].metadata.name}')
echo "runtime/$POD" > /tmp/falco-shadow.txt
```
JSON output (`-o json` in Falco config) makes grepping by `output_fields.k8s.pod.name` easier.

## 6.2 – Custom Falco rule
`/tmp/falco-custom.yaml`:
```yaml
customRules:
  package-manager.yaml: |-
    - list: package_mgmt_binaries_custom
      items: [apk, apt, apt-get, yum, dnf, pip, pip3]
    - rule: Package manager in container
      desc: A package manager was executed inside a container
      condition: >
        spawned_process and container and proc.name in (package_mgmt_binaries_custom)
      output: >
        %evt.time,%container.name,%container.image.repository,%user.name,%proc.cmdline
      priority: WARNING
      tags: [container, mitre_persistence]
```
```bash
helm upgrade falco falcosecurity/falco -n falco --reuse-values -f /tmp/falco-custom.yaml
kubectl -n falco rollout status ds/falco
kubectl -n runtime exec deploy/web -- apk info >/dev/null
kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=2m | grep 'Package manager'
```
On a plain host install: put the rule into `/etc/falco/falco_rules.local.yaml` (loaded after
`falco_rules.yaml`, so it can override) and restart Falco (`systemctl restart falco`).
To change an existing rule, copy it into the local file with the same name, or use
`override: {condition: append}`.

## 6.3 – Detect a miner
```bash
kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --since=10m | grep -iE 'miner|pool|outbound|4444'
# or: find the process on the nodes
for n in cks-worker cks-worker2; do docker exec $n sh -c 'ps -eo pid,comm,args | grep -E "xmrig|nc -w"' ; done
docker exec cks-worker2 crictl ps            # map the container …
docker exec cks-worker2 crictl inspect <id> | jq '.info.config.metadata.name, .status.labels'
POD=$(kubectl -n runtime get pod -l app=miner -o jsonpath='{.items[0].metadata.name}')
echo "runtime/$POD,xmrig" > /tmp/miner.txt
kubectl -n runtime scale deploy miner --replicas=0
```
Falco's default rule `Detect outbound connections to common miner pool ports` uses a list of ports
and domains; extend `miner_ports`/`miner_domains` for your environment.

## 6.4 – Audit policy
`setup/audit/policy.yaml` (= `/etc/kubernetes/audit/policy.yaml` on the node):
```yaml
apiVersion: audit.k8s.io/v1
kind: Policy
omitStages: ["RequestReceived"]
rules:
  - level: None
    verbs: ["get", "list", "watch"]
    resources:
      - group: ""
        resources: ["events", "endpoints"]
  - level: Metadata
    resources:
      - group: ""
        resources: ["secrets"]
  - level: RequestResponse
    namespaces: ["audit-lab"]
    verbs: ["create", "update", "patch", "delete"]
    resources:
      - group: ""
        resources: ["pods"]
  - level: Metadata
```
Order matters – **first match wins**. Secrets must come before any rule with a body level.
```bash
./setup/restart-apiserver.sh
docker exec cks-control-plane tail -n 2 /var/log/kubernetes/audit/audit.log | jq -c '{verb,level,stage}'
```
On a kubeadm host the flags are `--audit-policy-file`, `--audit-log-path`, `--audit-log-maxage`,
`--audit-log-maxbackup`, `--audit-log-maxsize`, plus `hostPath` volumes for the policy and the log
directory. Editing only the policy file requires an API server restart – it is read at start-up.

## 6.5 – Investigate the audit log
```bash
LOG="docker exec cks-control-plane cat /var/log/kubernetes/audit/audit.log"
$LOG | jq -r 'select(.objectRef.resource=="pods" and .objectRef.name=="escape" and .verb=="create" and .stage=="ResponseComplete") | .impersonatedUser.username // .user.username' | sort -u
# system:serviceaccount:audit-lab:intruder
$LOG | jq -r 'select(.objectRef.resource=="pods" and .objectRef.name=="escape" and .verb=="create") | .impersonatedUser.username // .user.username' | sort -u > /tmp/audit-pod-creator.txt
$LOG | jq -r 'select(.objectRef.resource=="secrets" and .objectRef.name=="stolen" and (.verb=="get" or .verb=="delete")) | .impersonatedUser.username // .user.username' | sort -u > /tmp/audit-secret-user.txt
$LOG | jq -c 'select((.impersonatedUser.username // .user.username)=="system:serviceaccount:audit-lab:intruder")' > /tmp/audit-intruder.json
kubectl -n audit-lab delete rolebinding intruder-admin
kubectl -n audit-lab delete pod escape --grace-period=0 --force
```
Note: the scenario uses impersonation (`--as`), so `.user` is the authenticated caller (the admin)
and `.impersonatedUser` is the identity the request ran as – look at both fields in real
investigations. Without impersonation, `.user` is the actor.
With the 6.4 policy, the pod creation is logged with `requestObject` (shows `privileged: true`),
the secret only with metadata.

## 6.6 – Immutability at runtime
```bash
kubectl -n runtime get pods -o json | jq -r '.items[] | select(any(.spec.containers[];
  (.securityContext.privileged == true) or (.securityContext.readOnlyRootFilesystem != true))) | .metadata.name' > /tmp/mutable-pods.txt
kubectl -n runtime delete deploy debug-tools
```
```yaml
# kubectl -n runtime edit deploy web
    spec:
      containers:
        - name: web
          image: nginxinc/nginx-unprivileged:1.27-alpine
          securityContext:
            readOnlyRootFilesystem: true
            allowPrivilegeEscalation: false
          volumeMounts:
            - {name: tmp, mountPath: /tmp}
            - {name: cache, mountPath: /var/cache/nginx}
      volumes:
        - {name: tmp, emptyDir: {}}
        - {name: cache, emptyDir: {}}
```
Immutability = read-only root filesystem, no privileged mode, no shell/package manager in the image
(distroless), no `kubectl exec` for humans (RBAC on `pods/exec`), and redeploy instead of patching.

## 6.7 – Behavioral analysis without tools
```bash
N=$(kubectl -n runtime get pod -l app=shell-spawner -o jsonpath='{.items[0].spec.nodeName}')
CID=$(docker exec $N crictl ps --name app -q | head -1)
PID=$(docker exec $N crictl inspect $CID | jq '.info.pid')
docker exec $N ps -o pid,ppid,comm -e | awk -v p=$PID '$1==p || $2==p'
docker exec $N cat /proc/$PID/status | grep -E 'PPid|Cap'
docker exec $N sh -c "apt-get update -qq && apt-get install -y -qq strace >/dev/null; strace -f -p $PID -e trace=execve,openat -o /tmp/st.txt & sleep 25; kill %1; grep -E 'execve|shadow' /tmp/st.txt"
# back from PID to pod: /proc/<pid>/cgroup contains the pod UID and container ID
docker exec $N cat /proc/$PID/cgroup
```
