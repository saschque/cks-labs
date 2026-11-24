#!/usr/bin/env bash
# Task 3.5 – loosens file permissions on cks-worker.
docker exec cks-worker sh -c 'chmod 666 /var/lib/kubelet/config.yaml && chmod 644 /etc/kubernetes/kubelet.conf'
echo "💥 File permissions on cks-worker changed."
