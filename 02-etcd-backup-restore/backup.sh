#!/usr/bin/env bash
set -euo pipefail

# Configurable paths (override via environment variables for non-kubeadm layouts)
ETCD_ENDPOINTS="${ETCD_ENDPOINTS:-https://127.0.0.1:2379}"
ETCD_CACERT="${ETCD_CACERT:-/etc/kubernetes/pki/etcd/ca.crt}"
ETCD_CERT="${ETCD_CERT:-/etc/kubernetes/pki/etcd/server.crt}"
ETCD_KEY="${ETCD_KEY:-/etc/kubernetes/pki/etcd/server.key}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/etcd}"
RETENTION_DAYS="${RETENTION_DAYS:-7}"

export ETCDCTL_API=3

if ! [[ "$RETENTION_DAYS" =~ ^[0-9]+$ ]]; then
  echo "ERROR: RETENTION_DAYS must be a non-negative integer (got: $RETENTION_DAYS)" >&2
  exit 1
fi

for bin in etcdctl sha256sum date find; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "ERROR: required command not found: $bin" >&2
    exit 1
  fi
done

for file in "$ETCD_CACERT" "$ETCD_CERT" "$ETCD_KEY"; do
  if [[ ! -r "$file" ]]; then
    echo "ERROR: required certificate/key not readable: $file" >&2
    exit 1
  fi
done

mkdir -p "$BACKUP_DIR"

timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
snapshot_file="${BACKUP_DIR}/etcd-snapshot-${timestamp}-$$.db"
checksum_file="${snapshot_file}.sha256"

if [[ -e "$snapshot_file" || -e "$checksum_file" ]]; then
  echo "ERROR: target snapshot path already exists: $snapshot_file" >&2
  exit 1
fi

start_ts="$(date +%s)"

echo "Taking etcd snapshot -> ${snapshot_file}"
etcdctl snapshot save "$snapshot_file" \
  --endpoints="$ETCD_ENDPOINTS" \
  --cacert="$ETCD_CACERT" \
  --cert="$ETCD_CERT" \
  --key="$ETCD_KEY"

# Verify snapshot integrity (prefer etcdutl on etcd >= 3.5, fallback to etcdctl)
echo "Verifying snapshot integrity..."
if command -v etcdutl >/dev/null 2>&1; then
  etcdutl snapshot status "$snapshot_file" --write-out=table
else
  etcdctl snapshot status "$snapshot_file" --write-out=table
fi

sha256sum "$snapshot_file" > "$checksum_file"
chmod 600 "$snapshot_file" "$checksum_file"

elapsed="$(( $(date +%s) - start_ts ))"
echo "Snapshot verified and checksummed in ${elapsed}s: ${checksum_file}"

# Prune snapshots and checksums older than RETENTION_DAYS
find "$BACKUP_DIR" -maxdepth 1 -type f \( -name "etcd-snapshot-*.db" -o -name "etcd-snapshot-*.db.sha256" \) -mtime +"$RETENTION_DAYS" -delete
echo "Pruned snapshots older than ${RETENTION_DAYS} days from ${BACKUP_DIR}."
