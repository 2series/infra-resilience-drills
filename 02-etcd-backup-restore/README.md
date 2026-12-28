# 02 — etcd Backup, Integrity Check & Restore

Reproducible scripts for snapshotting a `kubeadm` cluster’s etcd state, verifying snapshot integrity, and restoring cleanly without overwriting live files or leaving stale Kubernetes watch caches.

## Design Choices

- **Verify before trusting.** `backup.sh` validates `RETENTION_DAYS`, prevents same-second filename collisions (`timestamp-PID`), checks snapshot integrity (`etcdutl snapshot status`, falling back to `etcdctl` on older releases), and writes a `SHA-256` checksum locked to `chmod 600`.
- **Cache-safe Kubernetes restore.** `restore.sh` requires a compatible `etcdutl` supporting `--bump-revision` and `--mark-compacted` (and fails before creating `DATA_DIR` if missing). Bumping the revision higher than any revision observed since the snapshot forces Kubernetes API watches/informers to relist instead of serving stale cached state after rollback.
- **Path-safe checksum verification.** `restore.sh` strips filename escape prefixes from `.sha256` sidecars, computes the hash over stdin, and refuses to overwrite an existing `DATA_DIR`.
- **Zero silent failures.** Both scripts run under `set -euo pipefail`, validate required binaries and certificates up front, and pass `shellcheck -S warning`.

## Files

- `backup.sh` — Validates retention inputs, takes a collision-safe snapshot, verifies status, writes a SHA-256 sidecar, logs elapsed backup time, and prunes snapshots older than `RETENTION_DAYS` (default `7`).
- `restore.sh` — Validates `etcdutl` capabilities and SHA-256 integrity, restores into a fresh directory (`DATA_DIR`) with `--bump-revision` and `--mark-compacted`, logs elapsed restore time, and prints cutover steps.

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
     BUMP_REVISION=1000000000 \
     ./restore.sh /var/backups/etcd/etcd-snapshot-YYYYMMDDTHHMMSSZ-PID.db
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

> **Note on surviving controllers:** Because `restore.sh` enforces `--bump-revision` and `--mark-compacted`, Kubernetes informers re-sync cleanly from the bumped revision. If you ever perform a manual restore without revision bumping/compaction, restart surviving control-plane and cluster controllers (`kube-controller-manager`, `kube-scheduler`, and custom operators) so stale watch caches cannot persist removed objects.

## Notes on RTO & Off-Host Copies

- Always copy snapshots **and** `.sha256` files off the control-plane node (object storage or encrypted remote backup). Local snapshots alone do not survive host loss.
- Run a restore drill against an ephemeral VM to capture real wall-clock RTO before relying on the procedure during an incident.
