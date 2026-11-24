# CKS Cheatsheet

## Setup in the exam terminal
```bash
alias k=kubectl
export do="--dry-run=client -o yaml"
export now="--force --grace-period=0"
source <(kubectl completion bash); complete -o default -F __start_kubectl k
k config use-context <ctx>                # ALWAYS first!
```

## Static pod manifests (control plane)
```bash
cp /etc/kubernetes/manifests/kube-apiserver.yaml /root/kube-apiserver.yaml.bak   # backup OUTSIDE manifests/
vi /etc/kubernetes/manifests/kube-apiserver.yaml
watch crictl ps                           # wait for the new container
crictl ps -a | grep apiserver; crictl logs <id>
ls /var/log/pods/kube-system_kube-apiserver-*/kube-apiserver/
journalctl -u kubelet -f                  # manifest YAML errors show up here
```
New file the API server needs → flag **+** `volumeMounts` **+** `hostPath` volume.

## API server flags worth knowing
```
--anonymous-auth=false                    --profiling=false
--authorization-mode=Node,RBAC            --enable-admission-plugins=NodeRestriction,...
--audit-policy-file=...                   --audit-log-path=... --audit-log-maxage/maxbackup/maxsize
--encryption-provider-config=...          --admission-control-config-file=...
--kubelet-certificate-authority=...       --tls-min-version=VersionTLS12
```

## Kubelet (`/var/lib/kubelet/config.yaml`)
```yaml
authentication: {anonymous: {enabled: false}, webhook: {enabled: true}}
authorization: {mode: Webhook}
readOnlyPort: 0
protectKernelDefaults: true
```
`systemctl restart kubelet` · flags in `/var/lib/kubelet/kubeadm-flags.env` override the file.

## NetworkPolicies
```yaml
spec:
  podSelector: {}                         # all pods
  policyTypes: [Ingress, Egress]          # no rules = deny all
  egress:
    - to: [{ipBlock: {cidr: 0.0.0.0/0, except: [169.254.169.254/32]}}]
    - to: [{namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: kube-system}},
            podSelector: {matchLabels: {k8s-app: kube-dns}}}]      # same item = AND
      ports: [{port: 53, protocol: UDP}, {port: 53, protocol: TCP}]
```

## RBAC
```bash
k auth can-i <verb> <resource> -n <ns> --as=system:serviceaccount:<ns>:<sa>
k auth can-i --list --as=<user> -n <ns>
k get clusterrolebindings -o json | jq -r '.items[] | select(.roleRef.name=="cluster-admin") | .metadata.name'
k create role r --verb=get --resource=secrets --resource-name=only-this
k create token <sa> --duration=1h
```
CSR: `spec.request` = `base64 -w0 < x.csr`, signer `kubernetes.io/kube-apiserver-client`,
`usages: ["client auth"]` → `k certificate approve x`.

## securityContext
```yaml
spec:
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 10001
    seccompProfile: {type: RuntimeDefault}      # or Localhost + localhostProfile: profiles/x.json
  containers:
    - securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        privileged: false
        capabilities: {drop: ["ALL"], add: ["NET_BIND_SERVICE"]}
        appArmorProfile: {type: Localhost, localhostProfile: k8s-deny-write}
```

## Pod Security Admission
```bash
k label ns x pod-security.kubernetes.io/enforce=restricted pod-security.kubernetes.io/warn=restricted
k label --dry-run=server --overwrite ns x pod-security.kubernetes.io/enforce=restricted   # who would violate?
```
`privileged` › `baseline` (no host namespaces/hostPath/privileged) › `restricted` (non-root, drop ALL,
seccomp, no privilege escalation). PSA checks **pods** – look at `describe rs` for rejections.

## AppArmor & seccomp
```bash
apparmor_parser -q /etc/apparmor.d/profile    # load (on EVERY node the pod may run on)
aa-status | grep <name>
ls /var/lib/kubelet/seccomp/                  # localhostProfile is relative to this
```

## Encryption at rest
```yaml
apiVersion: apiserver.config.k8s.io/v1
kind: EncryptionConfiguration
resources:
  - resources: ["secrets"]
    providers:
      - aescbc: {keys: [{name: key1, secret: <head -c 32 /dev/urandom | base64>}]}
      - identity: {}                          # first provider writes, all can read
```
```bash
k get secrets -A -o json | k replace -f -     # re-encrypt
ETCDCTL_API=3 etcdctl --cacert=/etc/kubernetes/pki/etcd/ca.crt --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key get /registry/secrets/<ns>/<name> | hexdump -C | head   # k8s:enc:aescbc:v1:
```

## RuntimeClass
```yaml
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata: {name: gvisor}
handler: runsc
scheduling: {nodeSelector: {sandbox: gvisor}}
# pod: spec.runtimeClassName: gvisor
```

## Supply chain
```bash
trivy image -q --severity HIGH,CRITICAL nginx:1.19
trivy image --format spdx-json -o sbom.json <img>        # cyclonedx too; trivy sbom sbom.json
trivy config Dockerfile
docker run -i kubesec/kubesec:v2 scan /dev/stdin < pod.yaml
kube-linter lint deploy.yaml
cosign generate-key-pair; cosign sign --key cosign.key <img@digest>; cosign verify --key cosign.pub <img>
k get pods -A -o jsonpath='{.items[*].spec.containers[*].image}' | tr ' ' '\n' | sort -u
sha512sum -c SHA512SUMS
```

## ValidatingAdmissionPolicy (CEL)
```yaml
validations:
  - expression: "object.spec.containers.all(c, c.image.startsWith('registry.k8s.io/'))"
# + ValidatingAdmissionPolicyBinding: policyName, validationActions: [Deny], matchResources.namespaceSelector
```
ImagePolicyWebhook: `--enable-admission-plugins=...,ImagePolicyWebhook`,
`--admission-control-config-file` → AdmissionConfiguration (`kubeConfigFile`, `allowTTL`, `denyTTL`,
`retryBackoff`, `defaultAllow: false` = fail closed).

## Audit logging
```yaml
apiVersion: audit.k8s.io/v1
kind: Policy
omitStages: ["RequestReceived"]
rules:                                        # first match wins
  - level: None
    resources: [{group: "", resources: ["events"]}]
  - level: Metadata
    resources: [{group: "", resources: ["secrets", "configmaps"]}]
  - level: RequestResponse
    namespaces: ["prod"]
    verbs: ["create", "update", "patch", "delete"]
    resources: [{group: "apps", resources: ["deployments"]}]
  - level: Metadata
```
```bash
jq -r 'select(.objectRef.resource=="secrets") | "\(.user.username) \(.impersonatedUser.username // "") \(.verb) \(.objectRef.name)"' audit.log
```
Levels: `None` < `Metadata` < `Request` (+ request body) < `RequestResponse` (+ response body).

## Falco
```bash
k -n falco logs -l app.kubernetes.io/name=falco -c falco --since=10m | grep -i <rule>
# host install: /etc/falco/falco.yaml, falco_rules.yaml, falco_rules.local.yaml; systemctl restart falco
```
```yaml
- rule: Package manager in container
  condition: spawned_process and container and proc.name in (apk, apt, apt-get, yum, pip)
  output: "%evt.time %container.name %container.image.repository %user.name %proc.cmdline"
  priority: WARNING
```
Fields: `container.id/name`, `k8s.ns.name`, `k8s.pod.name`, `proc.name/cmdline/pname`, `fd.name`,
`user.name`, `evt.type`. Macros: `spawned_process`, `container`, `open_write`, `open_read`.

## Host investigation
```bash
ss -ltnp | grep <port>                        # who listens?
ps -eo pid,ppid,user,comm,args --forest
crictl ps; crictl inspect <id> | jq '.info.pid'
cat /proc/<pid>/cgroup                        # → pod UID / container ID
cat /proc/<pid>/status | grep Cap; ls -l /proc/<pid>/exe
find / -perm -4000 -type f 2>/dev/null        # setuid binaries
systemctl list-units --type=service --state=running; systemctl disable --now <svc>
```

## Immutability checks
```bash
k get pods -A -o json | jq -r '.items[] | select(any(.spec.containers[]; .securityContext.privileged == true or
  .securityContext.readOnlyRootFilesystem != true)) | "\(.metadata.namespace)/\(.metadata.name)"'
k get pods -A -o json | jq -r '.items[] | select(.spec.hostNetwork or .spec.hostPID or .spec.hostIPC) | .metadata.name'
```
