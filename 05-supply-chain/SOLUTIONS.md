# Domain 5 – Solutions

> Only look after your own attempt!

## 5.1 – Minimize the base image
Problems:
```
FROM ubuntu:latest – unpinned tag, large general-purpose base image
build tools (build-essential, golang) end up in the runtime image
unneeded tools in the image (curl, wget, vim, netcat) – attack surface
ADD from a URL – no checksum verification, use curl + checksum or COPY
COPY . copies everything (secrets, .git) – use .dockerignore / copy only needed files
secret in ENV DB_PASSWORD – baked into the image layers
EXPOSE 22 – SSH has no place in a container
USER root – runs as root
no multi-stage build – compiler and sources are shipped
apt cache not cleaned, no --no-install-recommends
```
```dockerfile
FROM golang:1.23.4-alpine3.21 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY *.go ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /server .

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /server /server
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/server"]
```
Secrets belong in Kubernetes Secrets (or a secret manager) at runtime – never in the image.
Pin by digest (`image@sha256:...`) for full reproducibility.

## 5.2 – Static analysis with kubesec
```bash
docker run -i kubesec/kubesec:v2 scan /dev/stdin < 05-supply-chain/scenarios/workload.yaml | jq '.[0].score' > /tmp/kubesec-before.txt
docker run -i kubesec/kubesec:v2 scan /dev/stdin < 05-supply-chain/scenarios/workload.yaml | jq '.[0].scoring'
```
```yaml
apiVersion: apps/v1
kind: Deployment
metadata: {name: legacy-api, namespace: supply}
spec:
  replicas: 1
  selector: {matchLabels: {app: legacy-api}}
  template:
    metadata: {labels: {app: legacy-api}}
    spec:
      serviceAccountName: default
      automountServiceAccountToken: false
      securityContext:
        runAsNonRoot: true
        runAsUser: 10001
        seccompProfile: {type: RuntimeDefault}
      containers:
        - name: api
          image: nginxinc/nginx-unprivileged:1.27-alpine
          resources:
            requests: {cpu: 50m, memory: 64Mi}
            limits: {cpu: 200m, memory: 128Mi}
          securityContext:
            privileged: false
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
```bash
docker run -i kubesec/kubesec:v2 scan /dev/stdin < /tmp/workload-fixed.yaml | jq '.[0] | {score, critical: .scoring.critical}'
kubectl apply -f /tmp/workload-fixed.yaml
```
Without Docker: `kubesec scan file.yaml` (binary) or the public API
`curl -sSX POST --data-binary @file.yaml https://v2.kubesec.io/scan`.

## 5.3 – Scan images in use
```bash
kubectl -n supply get pods -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.spec.containers[*].image}{"\n"}{end}'
for img in $(kubectl -n supply get pods -o jsonpath='{.items[*].spec.containers[*].image}' | tr ' ' '\n' | sort -u); do
  n=$(trivy image -q --severity CRITICAL --format json "$img" | jq '[.Results[]?.Vulnerabilities[]?] | length')
  echo "$img $n"
done
# docker run --rm aquasec/trivy image ... works too (add -v ~/.cache/trivy:/root/.cache/ to keep the DB)
kubectl -n supply delete pod web-old cache-old
printf 'web-old\ncache-old\n' > /tmp/critical-pods.txt
```
Results change over time as new CVEs appear – trust your scan, not this list. The idea: old,
Debian-based images collect criticals; pinned, current, minimal images rarely do.

## 5.4 – SBOM
```bash
trivy image --format spdx-json -o /tmp/nginx.spdx.json nginx:1.27-alpine
trivy image --format cyclonedx -o /tmp/nginx.cdx.json nginx:1.27-alpine
# or: syft nginx:1.27-alpine -o spdx-json=/tmp/nginx.spdx.json -o cyclonedx-json=/tmp/nginx.cdx.json
jq -r '.packages[] | select(.name|test("^(libssl3|openssl)$")) | "\(.name) \(.versionInfo)"' /tmp/nginx.spdx.json
jq -r '.packages[] | select(.name=="libssl3") | .versionInfo' /tmp/nginx.spdx.json > /tmp/openssl-version.txt
trivy sbom /tmp/nginx.spdx.json          # scan the SBOM itself for vulnerabilities
```
With SBOMs stored for every image you ship, a new CVE becomes a query ("which images contain
libssl3 < x.y.z?") instead of rescanning everything. SBOMs can be attached to images as signed
attestations (`cosign attest --type spdxjson`).

## 5.5 – Permitted registries
```yaml
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicy
metadata: {name: allowed-registries}
spec:
  failurePolicy: Fail
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods", "pods/ephemeralcontainers"]
  variables:
    - name: images
      expression: >-
        object.spec.containers.map(c, c.image)
        + (has(object.spec.initContainers) ? object.spec.initContainers.map(c, c.image) : [])
        + (has(object.spec.ephemeralContainers) ? object.spec.ephemeralContainers.map(c, c.image) : [])
  validations:
    - expression: >-
        variables.images.all(i, i.startsWith('registry.k8s.io/') || i.startsWith('localhost:5001/'))
      message: "Only images from registry.k8s.io/ and localhost:5001/ are allowed."
---
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata: {name: allowed-registries}
spec:
  policyName: allowed-registries
  validationActions: [Deny]
  matchResources:
    namespaceSelector:
      matchLabels: {registry-policy: strict}
```
```bash
kubectl create ns restricted-reg && kubectl label ns restricted-reg registry-policy=strict
kubectl -n restricted-reg run bad --image=nginx:1.27          # denied by ValidatingAdmissionPolicy
kubectl -n restricted-reg run ok --image=registry.k8s.io/pause:3.10
```
Watch out: `nginx` without a registry means `docker.io/library/nginx`. A prefix check like
`startsWith('registry.k8s.io')` without the trailing `/` would also allow `registry.k8s.io.evil.com`.

## 5.6 – Sign and verify images
```bash
docker tag busybox:1.36 localhost:5001/busybox:1.36 && docker push localhost:5001/busybox:1.36
docker tag busybox:1.36 localhost:5001/busybox:unsigned && docker push localhost:5001/busybox:unsigned
cd /tmp && COSIGN_PASSWORD="" cosign generate-key-pair
DIGEST=$(docker inspect --format '{{index .RepoDigests 0}}' localhost:5001/busybox:1.36)   # localhost:5001/busybox@sha256:...
COSIGN_PASSWORD="" cosign sign --key /tmp/cosign.key --tlog-upload=false --allow-insecure-registry "$DIGEST"
cosign verify --key /tmp/cosign.pub --insecure-ignore-tlog --allow-insecure-registry localhost:5001/busybox:1.36
cosign verify --key /tmp/cosign.pub --insecure-ignore-tlog --allow-insecure-registry localhost:5001/busybox:unsigned   # no signatures found
```
`--tlog-upload=false` / `--insecure-ignore-tlog` skip the public Rekor transparency log for this
local lab – in production you keep it. Enforcement in the cluster: Kyverno `verifyImages`,
Sigstore **policy-controller**, Gatekeeper with an external data provider, or a custom
ImagePolicyWebhook.

## 5.7 – ImagePolicyWebhook
```yaml
# /etc/kubernetes/admission/admission-config.yaml
apiVersion: apiserver.config.k8s.io/v1
kind: AdmissionConfiguration
plugins:
  - name: ImagePolicyWebhook
    configuration:
      imagePolicy:
        kubeConfigFile: /etc/kubernetes/admission/image-policy.kubeconfig
        allowTTL: 50
        denyTTL: 50
        retryBackoff: 500
        defaultAllow: false
```
```yaml
# /etc/kubernetes/admission/image-policy.kubeconfig
apiVersion: v1
kind: Config
clusters:
  - name: image-policy
    cluster:
      server: https://image-policy.example.com/review
      certificate-authority: /etc/kubernetes/admission/webhook-ca.crt
users:
  - name: api-server
    user:
      client-certificate: /etc/kubernetes/pki/apiserver.crt
      client-key: /etc/kubernetes/pki/apiserver.key
contexts:
  - name: default
    context: {cluster: image-policy, user: api-server}
current-context: default
```
API server manifest:
```yaml
    - --enable-admission-plugins=NodeRestriction,ImagePolicyWebhook
    - --admission-control-config-file=/etc/kubernetes/admission/admission-config.yaml
# + volumeMount/hostPath for /etc/kubernetes/admission (readOnly)
```
With `defaultAllow: false`, an unreachable backend means **every pod is denied** (fail closed) –
secure, but it can block the cluster. `defaultAllow: true` fails open. Static pods created by the
kubelet are not affected, but their mirror pods are.

## 5.8 – KubeLinter
```bash
docker run --rm -v "$PWD":/w stackrox/kube-linter lint /w/05-supply-chain/scenarios/workload.yaml
docker run --rm -v /tmp:/w stackrox/kube-linter lint /w/workload-fixed.yaml
```
Original: `latest-tag`, `privileged-container`, `privilege-escalation-container`,
`run-as-non-root`, `no-read-only-root-fs`, `unset-cpu-requirements`, `unset-memory-requirements`,
dangerous capabilities (`SYS_ADMIN`). The fixed version typically only reports info-level checks
(e.g. missing probes or anti-affinity).
