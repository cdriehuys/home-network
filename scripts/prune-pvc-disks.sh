#!/usr/bin/env bash
# Find Proxmox CSI volumes nothing uses any more, and optionally delete them.
# The `proxmox` StorageClass is Retain, so deleting a PVC leaves its PV
# `Released` and its disk on the host. How and when to run it:
# docs/runbooks/k8s-prune-unused-volumes.md.
#
# Lists two kinds of leftovers:
#   * Released PVs: the PVC is gone; the PV and its disk remain.
#   * Orphan disks: a vm-9999-pvc-* disk on the host with no PV at all.
# A disk that appears in any VM's config (attached or unused) is never a
# candidate.
#
# Without --delete it only lists, and changes nothing. With --delete it asks
# before each deletion: the PV first (kubectl), then the disk (pvesm free).
# Deleted disks are gone for good; they aren't in any backup once detached.
#
# Usage: `just k8s-prune-volumes [--delete]`, or from the repo:
#   KUBECONFIG=platform/.kubeconfig.<instance> bash scripts/prune-pvc-disks.sh [--delete]

set -euo pipefail

: "${KUBECONFIG:?Set KUBECONFIG to platform/.kubeconfig.<instance>}"
export KUBECONFIG
PVE="${PVE:-root@pve.lan.qidux.com}"
DRIVER="csi.proxmox.sinextra.dev"

delete=false
case "${1:-}" in
  "") ;;
  --delete) delete=true ;;
  *) echo "usage: $0 [--delete]" >&2; exit 2 ;;
esac

confirm() {
  local answer
  read -r -p "$1 [y/N] " answer || answer=""
  [[ "$answer" == "y" || "$answer" == "Y" ]]
}

# PVs from this driver: name, phase, size, claim, and storage/volume from the
# handle (<region>/<zone>/<storage>/<volume>).
pvs="$(kubectl get pv -o json | jq -r --arg d "$DRIVER" '
  .items[] | select(.spec.csi.driver == $d)
  | [ .metadata.name, .status.phase, .spec.capacity.storage,
      ((.spec.claimRef.namespace // "-") + "/" + (.spec.claimRef.name // "-")),
      (.spec.csi.volumeHandle | split("/") | .[2] + ":" + .[3]) ] | @tsv')"

# CSI disks on the host (volid and size) and every CSI disk any VM config names.
host="$(ssh -n -o BatchMode=yes "$PVE" '
  pvesm list local-lvm | awk "\$1 ~ /:vm-9999-pvc-/ {print \"disk\t\" \$1 \"\t\" \$4}"
  grep -ho "[a-z0-9-]*:vm-9999-pvc-[a-z0-9-]*" /etc/pve/qemu-server/*.conf 2>/dev/null \
    | sort -u | sed "s/^/inuse\t/"
')"
disks="$(awk -F'\t' '$1 == "disk" {print $2 "\t" $3}' <<<"$host")"
inuse="$(awk -F'\t' '$1 == "inuse" {print $2}' <<<"$host")"

is_in_use() { grep -qxF "$1" <<<"$inuse"; }
human() { numfmt --to=iec "$1" 2>/dev/null || echo "$1"; }

released=()
while IFS=$'\t' read -r name phase size claim volid; do
  [[ -z "$name" || "$phase" != "Released" ]] && continue
  if is_in_use "$volid"; then
    echo "skip: PV $name is Released but $volid is still in a VM config" >&2
    continue
  fi
  released+=("$name"$'\t'"$size"$'\t'"$claim"$'\t'"$volid")
done <<<"$pvs"

known_volids="$(cut -f5 <<<"$pvs")"
orphans=()
while IFS=$'\t' read -r volid bytes; do
  [[ -z "$volid" ]] && continue
  grep -qxF "$volid" <<<"$known_volids" && continue
  if is_in_use "$volid"; then
    echo "skip: $volid has no PV but is in a VM config" >&2
    continue
  fi
  orphans+=("$volid"$'\t'"$(human "$bytes")")
done <<<"$disks"

echo "Released PVs (PVC deleted, disk kept): ${#released[@]}"
for row in "${released[@]}"; do
  IFS=$'\t' read -r name size claim volid <<<"$row"
  printf '  %s  %s  was %s  disk %s\n' "$name" "$size" "$claim" "$volid"
done
echo "Orphan disks (no PV): ${#orphans[@]}"
for row in "${orphans[@]}"; do
  IFS=$'\t' read -r volid size <<<"$row"
  printf '  %s  %s\n' "$volid" "$size"
done

if ! $delete; then
  [[ ${#released[@]} -gt 0 || ${#orphans[@]} -gt 0 ]] && echo "Run with --delete to remove them, one prompt each."
  exit 0
fi

for row in "${released[@]}"; do
  IFS=$'\t' read -r name size claim volid <<<"$row"
  if confirm "Delete PV $name (was $claim) and disk $volid?"; then
    kubectl delete pv "$name"
    ssh -n -o BatchMode=yes "$PVE" "pvesm free '$volid'"
  fi
done
for row in "${orphans[@]}"; do
  IFS=$'\t' read -r volid size <<<"$row"
  if confirm "Delete orphan disk $volid ($size)?"; then
    ssh -n -o BatchMode=yes "$PVE" "pvesm free '$volid'"
  fi
done
