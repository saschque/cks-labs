#!/usr/bin/env bash
# Removes add-ons again to free resources. Usage: ./setup/uninstall.sh falco istio | all
set -uo pipefail

uninstall_traefik() { helm uninstall traefik -n traefik --wait 2>/dev/null; kubectl delete ns traefik --ignore-not-found --wait=false; }
uninstall_falco()   { helm uninstall falco -n falco --wait 2>/dev/null; kubectl delete ns falco --ignore-not-found --wait=false; }
uninstall_istio()   {
  helm uninstall istiod -n istio-system --wait 2>/dev/null; helm uninstall istio-base -n istio-system --wait 2>/dev/null
  kubectl delete ns istio-system --ignore-not-found --wait=false
}
uninstall_registry() { docker rm -f kind-registry 2>/dev/null; }

ALL=(istio falco traefik)
[[ $# -eq 0 ]] && { echo "Usage: $0 <addon...>|all   Add-ons: ${ALL[*]} registry"; exit 1; }
[[ "$1" == "all" ]] && set -- "${ALL[@]}"
for a in "$@"; do echo "==> Removing $a"; "uninstall_$a"; done
echo "✅ Done. Check: ./setup/resources.sh"
