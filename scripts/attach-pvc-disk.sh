#!/usr/bin/env bash
# Give a kept Proxmox CSI disk (vm-9999-pvc-<uid>) to a PVC through a
# hand-written static PV, so an app on a rebuilt or replacement cluster starts
# with its old data. How and when to run it:
# docs/runbooks/k8s-attach-kept-volume.md.
#
# The PV copies what the provisioner would write: the same driver, handle,
# volumeAttributes (backup=1 keeps the disk in the nightly backup) and node
# affinity. Its claimRef names the PVC, so the PVC binds to it, and not to a
# new empty disk, whether the PVC exists yet or Argo CD creates it later. The PV is
# named after the disk (pvc-<uid>), and its size is the disk's size.
#
# It refuses, before changing anything, when:
#   * the disk isn't on local-lvm, or a VM still has it (the app on the other
#     cluster is still running, or the disk is attached elsewhere),
#   * a PV already uses the disk, or the PV name is taken,
#   * the PVC exists and is already bound.
#
# Usage: `just k8s-attach-volume <namespace> <pvc> <disk>`, or from the repo:
#   KUBECONFIG=platform/.kubeconfig.<instance> bash scripts/attach-pvc-disk.sh <namespace> <pvc> <disk>
# <disk> is the volume name, such as vm-9999-pvc-a4da3673-dddb-4410-97c3-6122b0229efa.

set -euo pipefail

: "${KUBECONFIG:?Set KUBECONFIG to platform/.kubeconfig.<instance>}"
export KUBECONFIG
PVE="${PVE:-root@pve.lan.qidux.com}"
DRIVER="csi.proxmox.sinextra.dev"
STORAGE="local-lvm"
REGION="homelab"
ZONE="pve"

if [[ $# -ne 3 ]]; then
  echo "usage: $0 <namespace> <pvc> <disk>" >&2
  exit 2
fi
ns="$1" pvc="$2" disk="${3#"$STORAGE":}"
if [[ ! "$disk" =~ ^vm-9999-pvc-[a-z0-9-]+$ ]]; then
  echo "Expected a disk named vm-9999-pvc-<uid>, got '$disk'." >&2
  exit 2
fi
pv="${disk#vm-9999-}"
volid="$STORAGE:$disk"
handle="$REGION/$ZONE/$STORAGE/$disk"

confirm() {
  local answer
  read -r -p "$1 [y/N] " answer || answer=""
  [[ "$answer" == "y" || "$answer" == "Y" ]] || { echo "Stopped." >&2; exit 1; }
}

# The disk: its size in bytes, and every VM config that names it.
# shellcheck disable=SC2016 # expanded on the host
host="$(ssh -n -o BatchMode=yes "$PVE" "
  pvesm list $STORAGE | awk '\$1 == \"$volid\" {print \"size\t\" \$4}'
  grep -lE ':$disk(,|\$)' /etc/pve/qemu-server/*.conf 2>/dev/null | sed 's/^/vm\t/'
  true
")"
bytes="$(awk -F'\t' '$1 == "size" {print $2}' <<<"$host")"
if [[ -z "$bytes" ]]; then
  echo "No disk $volid on the host." >&2
  exit 1
fi
if grep -q '^vm' <<<"$host"; then
  echo "A VM still has $volid:" >&2
  awk -F'\t' '$1 == "vm" {print "  " $2}' <<<"$host" >&2
  echo "Scale the app that uses it to 0 (on the old cluster too) and wait for it to detach." >&2
  exit 1
fi
gib=$(( (bytes + 1073741823) / 1073741824 ))

# Nothing in this cluster uses the disk or the names yet.
used_by="$(kubectl get pv -o json | jq -r --arg h "$handle" \
  '.items[] | select(.spec.csi.volumeHandle == $h) | .metadata.name')"
if [[ -n "$used_by" ]]; then
  echo "PV $used_by already uses $volid." >&2
  exit 1
fi
if kubectl get pv "$pv" >/dev/null 2>&1; then
  echo "A PV named $pv already exists, for another disk." >&2
  exit 1
fi
if bound_to="$(kubectl -n "$ns" get pvc "$pvc" -o jsonpath='{.spec.volumeName}' 2>/dev/null)"; then
  if [[ -n "$bound_to" ]]; then
    echo "PVC $ns/$pvc is already bound to PV $bound_to." >&2
    echo "If that PV is a new, empty disk, scale the app to 0 and delete the PVC first." >&2
    exit 1
  fi
  pvc_state="exists, waiting for a volume"
else
  pvc_state="doesn't exist yet: it binds when Argo CD creates it"
fi

echo "Disk: $volid (${gib} GiB), not attached to any VM."
echo "PV:   $pv, for PVC $ns/$pvc, which $pvc_state."
confirm "Create PV $pv?"

kubectl apply -f - <<EOF
apiVersion: v1
kind: PersistentVolume
metadata:
  name: $pv
  annotations:
    pv.kubernetes.io/provisioned-by: $DRIVER
spec:
  accessModes:
    - ReadWriteOnce
  capacity:
    storage: ${gib}Gi
  claimRef:
    apiVersion: v1
    kind: PersistentVolumeClaim
    namespace: $ns
    name: $pvc
  csi:
    driver: $DRIVER
    fsType: ext4
    volumeHandle: $handle
    volumeAttributes:
      backup: "1"
      iothread: "1"
      replicate: "0"
      storage: $STORAGE
  nodeAffinity:
    required:
      nodeSelectorTerms:
        - matchExpressions:
            - key: topology.kubernetes.io/region
              operator: In
              values: [$REGION]
            - key: topology.kubernetes.io/zone
              operator: In
              values: [$ZONE]
  persistentVolumeReclaimPolicy: Retain
  storageClassName: proxmox
  volumeMode: Filesystem
EOF

cat <<EOF

Created PV $pv. Next, from the runbook: let Argo CD create or keep PVC
$ns/$pvc and start the app, then check:

  kubectl -n $ns get pvc $pvc        # Bound to $pv
  ssh $PVE "grep -H $disk /etc/pve/qemu-server/*.conf"   # backup=1
EOF
