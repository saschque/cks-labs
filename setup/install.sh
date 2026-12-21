#!/usr/bin/env bash
# Installs optional add-ons. Usage: ./setup/install.sh traefik falco istio | all
set -euo pipefail
# Lite mode (smaller footprint for laptops with little RAM): LITE=1 ./setup/install.sh falco istio
LITE="${LITE:-0}"
lite() { [[ "$LITE" == "1" ]] && printf '%s\n' "$@"; return 0; }   # prints extra helm args in lite mode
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
    --set falcosidekick.enabled=false \
    $(lite --set=resources.requests.cpu=50m --set=resources.requests.memory=128Mi \
      --set=resources.limits.memory=512Mi) \
    --wait --timeout 5m
}

install_istio() {
  helm_repo istio https://istio-release.storage.googleapis.com/charts
  helm upgrade --install istio-base istio/base -n istio-system --create-namespace --wait
  helm upgrade --install istiod istio/istiod -n istio-system \
    $(lite --set=pilot.resources.requests.cpu=100m --set=pilot.resources.requests.memory=256Mi \
      --set=pilot.autoscaleEnabled=false --set=global.proxy.resources.requests.cpu=10m \
      --set=global.proxy.resources.requests.memory=40Mi) \
    --wait
}

ALL=(traefik falco)
[[ $# -eq 0 ]] && { echo "Usage: $0 <addon...>|all   Add-ons: ${ALL[*]} istio"; exit 1; }
[[ "$1" == "all" ]] && set -- "${ALL[@]}"
for a in "$@"; do echo "==> Installing $a"; "install_$a"; done
echo "✅ Done."
