# 02 — etcd Backup, Integrity Check & Restore

Reproducible scripts for snapshotting a `kubeadm` cluster’s etcd state, verifying snapshot integrity, and restoring to a clean data directory without overwriting live files.

## Design Choices

- **Verify before trusting.** `backup.sh` checks snapshot structure (`etcdutl snapshot status`, falling back to `etcdctl` on older releases) and writes a `SHA-256` checksum locked to `chmod 600`.
- **Safe restore path.** `restore.sh` verifies the checksum by comparing hashes directly (works even after copying files to a clean machine under a new path) and refuses to overwrite an existing `DATA_DIR`.
- **Zero silent failures.** Both scripts run under `set -euo pipefail`, validate required binaries and certificates up front, and pass `shellcheck -S warning`.

## Files

- `backup.sh` — Takes a timestamped snapshot, verifies status, records its SHA-256 hash, prints elapsed backup time, and prunes snapshots older than `RETENTION_DAYS` (default `7`).
- `restore.sh` — Validates the SHA-256 hash, restores the snapshot into a fresh directory (`DATA_DIR`), prints elapsed restore time, and lists the static-pod cutover steps.

## Usage

```bash
# Make executable
chmod +x backup.sh restore.sh

# 1. Take and verify a snapshot (default kubeadm PKI paths)
sudo ./backup.sh

# Override defaults if using custom paths or endpoints
sudo ETCD_ENDPOINTS="https://10.0.0.10:2379" \
     BACKUP_DIR="/mnt/backups/etcd" \
     RETENTION_DAYS=14 \
     ./backup.sh

# 2. Restore to a clean directory (never overwrites an existing DATA_DIR)
sudo DATA_DIR="/var/lib/etcd-restored" \
     NODE_NAME="k8s-cp-0" \
     INITIAL_CLUSTER="k8s-cp-0=https://10.0.0.10:2380" \
     INITIAL_ADVERTISE_PEER_URLS="https://10.0.0.10:2380" \
     ./restore.sh /var/backups/etcd/etcd-snapshot-YYYYMMDDTHHMMSSZ.db
```

## Static-Pod Cutover & Verification

1. Temporarily move `/etc/kubernetes/manifests/etcd.yaml` and `kube-apiserver.yaml` out of the manifests directory so kubelet stops both cleanly.
2. Update the etcd `hostPath` data-dir volume in `etcd.yaml` to match the restored `DATA_DIR`.
3. Move both manifests back into `/etc/kubernetes/manifests/`.
4. Verify API responsiveness and workload state:

```bash
kubectl get nodes
kubectl get pods -A
```

## Notes on RTO & Off-Host Copies

- Always copy snapshots **and** `.sha256` files off the control-plane node (object storage or encrypted remote backup). Local snapshots alone do not survive host loss.
- Run a restore drill against an ephemeral VM to capture real wall-clock RTO before relying on the procedure during an incident.
