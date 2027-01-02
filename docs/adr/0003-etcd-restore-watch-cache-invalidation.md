# 3. Enforce etcd revision bumping and compaction on restore

Date: 2027-01-01

## Status
Accepted

## Context
When rolling back a Kubernetes cluster via an etcd snapshot restore, surviving API server watcher caches and client informers can retain outdated object state if they observed higher revisions after the snapshot timestamp.

## Decision Drivers
- **Data Integrity:** Prevent phantom object retention where deleted resources reappear in client caches post-restore.
- **Safety Guard:** Fail early if the restore utility lacks support for revision forcing.

## Decision
Our restore pipeline (`restore.sh`) mandates the use of `etcdutl snapshot restore` with `--bump-revision` and `--mark-compacted`, forcing surviving controllers and watchers to relist state from the new higher revision floor.

## Consequences
- **Positive:** Eliminates stale cache synchronization races after control-plane rollbacks.
- **Negative:** Requires a modern, compatible `etcdutl` binary present on the host environment during recovery.
