# Domain 5 – Supply Chain Security (20 %)

Competencies from the curriculum:
- Minimize base image footprint
- Understand your supply chain (e.g. SBOM, CI/CD, artifact repositories)
- Secure your supply chain (permitted registries, sign and validate artifacts, etc.)
- Perform static analysis of user workloads and container images (e.g. Kubesec, KubeLinter)

Tools (run them locally or via Docker): `trivy` (`aquasec/trivy`), `kubesec` (`kubesec/kubesec:v2`),
`kube-linter` (`stackrox/kube-linter`), `cosign`, `docker`.

```bash
kubectl apply -f 05-supply-chain/scenarios/images.yaml
```

---

## Task 5.1 – Minimize the base image ⏱ 8 min

📖 Docs: [Dockerfile reference](https://docs.docker.com/reference/dockerfile/) · [Multi-stage builds](https://docs.docker.com/build/building/multi-stage/)

1. List every security problem in `scenarios/Dockerfile.bad` in `/tmp/dockerfile-issues.txt`
   (one per line – at least 6).
2. Write an improved `/tmp/Dockerfile.good` for the same Go app: multi-stage build, pinned base image
   versions, minimal final image (distroless or `scratch`), non-root user, no secrets, only port 8080.

---

## Task 5.2 – Static analysis with kubesec ⏱ 6 min

📖 Docs: [kubesec](https://kubesec.io/)

1. Scan `scenarios/workload.yaml` with kubesec and write the score to `/tmp/kubesec-before.txt`.
2. Fix the manifest (`/tmp/workload-fixed.yaml`) until kubesec reports **no critical** findings and a
   score ≥ 5, and deploy it to namespace `supply`.

---

## Task 5.3 – Scan images in use ⏱ 8 min

📖 Docs: [Trivy](https://trivy.dev/)

1. List all images used by pods in namespace `supply`.
2. Scan them with Trivy for `CRITICAL` vulnerabilities only.
3. Delete every pod in `supply` whose image has at least one `CRITICAL` vulnerability, and write
   their names to `/tmp/critical-pods.txt`.

---

## Task 5.4 – SBOM ⏱ 6 min

📖 Docs: [Trivy](https://trivy.dev/)

1. Create an SBOM for `nginx:1.27-alpine` in **SPDX JSON** format at `/tmp/nginx.spdx.json`
   (Trivy or Syft) and one in **CycloneDX** format at `/tmp/nginx.cdx.json`.
2. Find the version of the `openssl`/`libssl3` package in the SBOM and write it to `/tmp/openssl-version.txt`.
3. How can an SBOM help when the next OpenSSL CVE is published?

---

## Task 5.5 – Permitted registries ⏱ 8 min

📖 Docs: [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/) · [Admission controllers](https://kubernetes.io/docs/reference/access-authn-authz/admission-controllers/) · [Labels and selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

Only images from `registry.k8s.io/` and `localhost:5001/` may run in namespace `restricted-reg`.
1. Implement it with a **ValidatingAdmissionPolicy** `allowed-registries` (CEL) and a binding that
   applies it to namespaces with the label `registry-policy=strict`.
2. Label `restricted-reg` and show that `nginx:1.27` is rejected while
   `registry.k8s.io/pause:3.10` is admitted.
3. Also check init containers and ephemeral containers.

---

## Task 5.6 – Sign and verify images ⏱ 10 min

📖 Docs: [Cosign signing](https://docs.sigstore.dev/cosign/signing/signing_with_containers/)

```bash
./05-supply-chain/scenarios/local-registry.sh
```
1. Push `busybox:1.36` to the local registry as `localhost:5001/busybox:1.36`.
2. Create a cosign key pair (`/tmp/cosign.key`, `/tmp/cosign.pub`) and **sign** the image (by digest).
3. **Verify** the signature with the public key, and show that verification fails for an unsigned
   image (`localhost:5001/busybox:unsigned`).
4. How would you enforce signature verification at admission time in the cluster?

---

## Task 5.7 – ImagePolicyWebhook 🖥 VM lab (or careful kind lab) ⏱ 10 min

📖 Docs: [Admission controllers](https://kubernetes.io/docs/reference/access-authn-authz/admission-controllers/)

The classic CKS way to enforce image policies is the `ImagePolicyWebhook` admission plugin.
1. Write an `AdmissionConfiguration` (`/etc/kubernetes/admission/admission-config.yaml`) that enables
   `ImagePolicyWebhook` with a kubeconfig pointing to `https://image-policy.example.com/review`,
   `allowTTL: 50`, `denyTTL: 50`, `retryBackoff: 500` and `defaultAllow: false`.
2. Enable the plugin on the API server (`--enable-admission-plugins`, `--admission-control-config-file`,
   volume mounts).
3. What happens to new pods when the webhook backend is unreachable, and why?

> ⚠️ With `defaultAllow: false` and no backend, **no new pods can be created** – including
> control-plane pods if they are recreated. Keep a copy of the original API server manifest.

---

## Task 5.8 – KubeLinter ⏱ 4 min

📖 Docs: [KubeLinter](https://docs.kubelinter.io/)

Run `kube-linter lint` on `scenarios/workload.yaml` and on your fixed version from 5.2. Which checks
fail for the original, and which remain for the fixed one?

---

✅ Check: `./05-supply-chain/verify.sh`
📖 Solutions: [`SOLUTIONS.md`](SOLUTIONS.md)
