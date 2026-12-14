#!/bin/sh
# Report the k3s server's SQLite datastore (kine): size, compaction lag and
# the keys with the most rows. Also the server's client certificate and the
# renewal timer. Read-only: opens state.db read-only and changes nothing.
# Runs on the k3s server as root.
#
# Usage: `just k8s-report` appends it, run through the Proxmox guest agent.
# By hand, with the server VM's ID from `qm list`:
#   ssh root@pve.lan.qidux.com qm guest exec <id> --pass-stdin 1 -- sh -s \
#       < scripts/k3s-datastore-report.sh | jq -r '."out-data"'

db_dir=/var/lib/rancher/k3s/server/db
tls_dir=/var/lib/rancher/k3s/server/tls

section() { printf '\n===== %s =====\n' "$1"; }

section "Datastore files"
date
ls -l "${db_dir}"/state.db* 2>&1
df -h "${db_dir}"

# kine keeps every revision as a row until compaction deletes it. The
# compact_rev_key row's prev_revision is the revision compacted up to.
section "Datastore revisions"
python3 - "${db_dir}/state.db" <<'EOF'
import sqlite3
import sys
from collections import Counter

db = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True, timeout=30)
current = db.execute("SELECT MAX(id) FROM kine").fetchone()[0] or 0
compact = db.execute(
    "SELECT MAX(prev_revision) FROM kine WHERE name = 'compact_rev_key'"
).fetchone()[0] or 0
rows = db.execute("SELECT COUNT(*) FROM kine").fetchone()[0]
print(f"current revision: {current}")
print(f"compact revision: {compact}")
print(f"compaction lag:   {current - compact} revisions")
print(f"rows:             {rows}")

# Grouped by name, which kine indexes, so this reads the index and not the
# values. Keys are summed by their first three path parts, e.g.
# /registry/leases/kube-system.
prefixes = Counter()
for name, count in db.execute("SELECT name, COUNT(*) FROM kine GROUP BY name"):
    prefixes["/".join(name.split("/")[:4])] += count
print("\nrows  key prefix")
for prefix, count in prefixes.most_common(15):
    print(f"{count:>9}  {prefix}")
EOF

section "Compaction log (last 7 days)"
journalctl -u k3s --since -7d --no-pager 2>&1 | grep -i compact | tail -n 20

section "Server certificates (notAfter)"
for cert in client-admin client-controller client-scheduler serving-kube-apiserver; do
    printf '%s: %s\n' "${cert}" \
        "$(openssl x509 -noout -enddate -in "${tls_dir}/${cert}.crt" 2>&1 | cut -d= -f2)"
done

section "Renewal timer"
systemctl list-timers k3s-cert-renew.timer --no-pager 2>&1
journalctl -u k3s-cert-renew --no-pager -n 5 2>&1
