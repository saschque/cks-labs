#!/usr/bin/env bash
# Installs optional add-ons. Usage: ./setup/install.sh traefik falco istio | all
set -euo pipefail
helm_repo() { helm repo add "$1" "$2" >/dev/null 2>&1 || true; helm repo update "$1" >/dev/null; }

install_traefik() {
  helm_repo traefik https://traefik.github.io/charts
  helm upgrade --install traefik traefik/traefik -n traefik --create-namespace \
    --set service.type=NodePort --set ports.web.nodePort=30080 --set ports.websecure.nodePort=30443 \
    --set nodeSelector."kubernetes\.io/hostname"=cks-control-plane \
    --set tolerations[0].key=node-role.kubernetes.io/control-plane --set tolerations[0].effect=NoSchedule \
    --wait
}

# Falco with the modern eBPF probe (needs a Linux kernel >= 5.8 with BTF – Docker Desktop's VM works)
install_falco() {
  helm_repo falcosecurity https://falcosecurity.github.io/charts
  helm upgrade --install falco falcosecurity/falco -n falco --create-namespace \
    --set driver.kind=modern_ebpf --set tty=true \
    --set falcosidekick.enabled=false --wait --timeout 5m
}

install_istio() {
  helm_repo istio https://istio-release.storage.googleapis.com/charts
  helm upgrade --install istio-base istio/base -n istio-system --create-namespace --wait
  helm upgrade --install istiod istio/istiod -n istio-system --wait
}

ALL=(traefik falco)
[[ $# -eq 0 ]] && { echo "Usage: $0 <addon...>|all   Add-ons: ${ALL[*]} istio"; exit 1; }
[[ "$1" == "all" ]] && set -- "${ALL[@]}"
for a in "$@"; do echo "==> Installing $a"; "install_$a"; done
echo "✅ Done."
