# Kubernetes: shrink the datastore

**When:** `state.db` on the k3s server is much larger than its live data,
usually after kine's compaction stopped and caught up again
([quirks](../systems/kubernetes.md#quirks)). `just k8s-report` shows both: the
file size under "Datastore files", the live rows under "Datastore revisions".
A few thousand rows fit in about 15 MB.

## Before you start

* Compaction must be running: `just k8s-report` shows `COMPACT` lines from
  the last 5 minutes and a lag of about 1,000 revisions. If it doesn't,
  restart k3s first and wait for it to catch up. A `VACUUM` doesn't compact.
* Expect the API to be down for a few seconds while k3s is stopped. Pods keep
  running.
* Each step runs on the server as root, through the Proxmox guest agent:
  `ssh root@pve.lan.qidux.com qm guest exec <id> --timeout 600 --pass-stdin 1 -- sh -s < script.sh | jq -r '."out-data"'`,
  with the server VM's ID from `qm list`. `just ssh <prefix>-server` and
  `sudo sh` work too.

## Steps

1. Back up the live rows while k3s runs. `VACUUM INTO` writes only live data,
   so the copy is small:

   ```sh
   python3 - <<'EOF'
   import sqlite3, time
   src = sqlite3.connect("file:/var/lib/rancher/k3s/server/db/state.db?mode=ro", uri=True, timeout=30)
   dest = f"/root/state-before-vacuum-{time.strftime('%Y%m%d%H%M')}.db"
   src.execute("VACUUM INTO ?", (dest,))
   print(dest, sqlite3.connect(dest).execute("PRAGMA integrity_check").fetchone()[0])
   EOF
   ```

   It should print the backup's path and `ok`.
2. Stop k3s, vacuum, and start it again, in one script so k3s restarts even
   if the `VACUUM` fails:

   ```sh
   trap 'systemctl start --no-block k3s' EXIT
   systemctl stop k3s
   python3 - <<'EOF'
   import sqlite3
   db = sqlite3.connect("/var/lib/rancher/k3s/server/db/state.db", timeout=30)
   db.execute("VACUUM")
   db.execute("PRAGMA wal_checkpoint(TRUNCATE)")
   print(db.execute("PRAGMA integrity_check").fetchone()[0])
   EOF
   ls -l /var/lib/rancher/k3s/server/db/
   ```

   It should print `ok`, and `state.db` should be a few MB.

## Verify

* `kubectl get nodes`: every node `Ready`.
* `kubectl -n argocd get applications`: every app `Synced` and `Healthy`.
* Five minutes later, `just k8s-report` shows a new `COMPACT` line and a lag
  of about 1,000.
* Then delete the backup from `/root`.

## If something goes wrong

* **`integrity_check` doesn't print `ok`, or k3s won't start:** stop k3s,
  copy the backup over `state.db`, delete `state.db-wal` and `state.db-shm`,
  and start k3s. The backup is missing only the few seconds of writes
  before the stop.
