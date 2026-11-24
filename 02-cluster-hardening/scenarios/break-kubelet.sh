#!/usr/bin/env bash
# Task 2.6 – makes the kubelet on cks-worker insecure (anonymous access + AlwaysAllow).
set -euo pipefail
docker exec cks-worker sh -c '
  mkdir -p /root/cks-backup && cp -n /var/lib/kubelet/config.yaml /root/cks-backup/
  sed -i "/^authentication:/,/^authorization:/ s/enabled: false/enabled: true/" /var/lib/kubelet/config.yaml
  sed -i "/^authorization:/,/^[a-z]/ s/mode: Webhook/mode: AlwaysAllow/" /var/lib/kubelet/config.yaml
  systemctl restart kubelet'
echo "💥 kubelet on cks-worker is now insecure. Restore: docker exec cks-worker cp /root/cks-backup/config.yaml /var/lib/kubelet/ && docker exec cks-worker systemctl restart kubelet"
