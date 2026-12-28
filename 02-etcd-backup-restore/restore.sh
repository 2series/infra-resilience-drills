#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   ./restore.sh /path/to/etcd-snapshot-YYYYMMDDTHHMMSSZ.db
#
# Optional overrides:
#   DATA_DIR=/var/lib/etcd-restored
#   NODE_NAME=k8s-cp-0
#   INITIAL_CLUSTER="k8s-cp-0=https://10.0.0.10:2380"
#   INITIAL_ADVERTISE_PEER_URLS="https://10.0.0.10:2380"
#   SKIP_CHECKSUM=false

SNAPSHOT_FILE="${1:-}"
DATA_DIR="${DATA_DIR:-/var/lib/etcd-restored}"
NODE_NAME="${NODE_NAME:-k8s-cp-0}"
INITIAL_CLUSTER="${INITIAL_CLUSTER:-${NODE_NAME}=https://127.0.0.1:2380}"
INITIAL_ADVERTISE_PEER_URLS="${INITIAL_ADVERTISE_PEER_URLS:-https://127.0.0.1:2380}"
SKIP_CHECKSUM="${SKIP_CHECKSUM:-false}"

export ETCDCTL_API=3

if [[ -z "$SNAPSHOT_FILE" ]]; then
  echo "Usage: $0 <snapshot-file>" >&2
  exit 1
fi

if [[ ! -r "$SNAPSHOT_FILE" ]]; then
  echo "ERROR: snapshot file not readable: $SNAPSHOT_FILE" >&2
  exit 1
fi

# Never overwrite an existing data directory silently
if [[ -e "$DATA_DIR" ]]; then
  echo "ERROR: target DATA_DIR already exists: $DATA_DIR" >&2
  echo "Remove it or choose a fresh path (DATA_DIR=/var/lib/etcd-new)." >&2
  exit 1
fi

for bin in sha256sum awk date; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "ERROR: required command not found: $bin" >&2
    exit 1
  fi
done

checksum_file="${SNAPSHOT_FILE}.sha256"
if [[ "$SKIP_CHECKSUM" != "true" ]]; then
  if [[ ! -r "$checksum_file" ]]; then
    echo "ERROR: checksum file not found: $checksum_file" >&2
    echo "Re-run with SKIP_CHECKSUM=true only if you accept unverified input." >&2
    exit 1
  fi

  expected_hash="$(awk '{print $1}' "$checksum_file")"
  actual_hash="$(sha256sum "$SNAPSHOT_FILE" | awk '{print $1}')"
  if [[ "$expected_hash" != "$actual_hash" ]]; then
    echo "ERROR: checksum mismatch for $SNAPSHOT_FILE" >&2
    echo "  expected: $expected_hash" >&2
    echo "  actual:   $actual_hash" >&2
    exit 1
  fi
  echo "Checksum verified (SHA-256 matches)."
fi

start_ts="$(date +%s)"
echo "Restoring snapshot -> ${DATA_DIR}"

if command -v etcdutl >/dev/null 2>&1; then
  etcdutl snapshot restore "$SNAPSHOT_FILE" \
    --data-dir="$DATA_DIR" \
    --name="$NODE_NAME" \
    --initial-cluster="$INITIAL_CLUSTER" \
    --initial-advertise-peer-urls="$INITIAL_ADVERTISE_PEER_URLS"
elif command -v etcdctl >/dev/null 2>&1; then
  etcdctl snapshot restore "$SNAPSHOT_FILE" \
    --data-dir="$DATA_DIR" \
    --name="$NODE_NAME" \
    --initial-cluster="$INITIAL_CLUSTER" \
    --initial-advertise-peer-urls="$INITIAL_ADVERTISE_PEER_URLS"
else
  echo "ERROR: neither etcdutl nor etcdctl found in PATH" >&2
  exit 1
fi

elapsed="$(( $(date +%s) - start_ts ))"
echo "Snapshot restored into ${DATA_DIR} in ${elapsed}s."
echo ""
echo "Next manual cutover steps (kubeadm static pods):"
echo "  1. Move /etc/kubernetes/manifests/etcd.yaml and kube-apiserver.yaml out temporarily."
echo "  2. Update the etcd data-dir hostPath volume in etcd.yaml to: ${DATA_DIR}"
echo "  3. Move both manifests back into /etc/kubernetes/manifests/."
echo "  4. Verify cluster recovery: kubectl get nodes && kubectl get pods -A"
