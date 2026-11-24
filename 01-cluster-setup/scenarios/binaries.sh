#!/usr/bin/env bash
# Task 1.5 – creates a few "downloaded" binaries and a checksum file. One of them was tampered with.
set -euo pipefail
D=/tmp/cks-binaries
rm -rf $D && mkdir -p $D && cd $D
for b in kube-apiserver kube-scheduler kubelet kubectl; do
  head -c 2048 /dev/urandom > "$b"
done
sha512sum kube-apiserver kube-scheduler kubelet kubectl > SHA512SUMS
# tamper with one binary after the checksums were published
printf 'malicious' >> kubelet
echo "Binaries and SHA512SUMS created in $D"
