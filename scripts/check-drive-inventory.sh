#!/usr/bin/env bash
# Compare the generated TrueNAS disk snapshot with the hand-kept drive inventory
# and report anything out of sync. Exits 1 if a problem is found.
#
# Usage: scripts/check-drive-inventory.sh docs/inventory/truenas-disks.md docs/inventory/drives.csv
set -euo pipefail

snapshot="${1:-docs/inventory/truenas-disks.md}"
inventory="${2:-docs/inventory/drives.csv}"
host="freenas"

# Serials of attached disks: first column of the table, skipping header/separator.
attached=$(awk -F'|' '/^\| / && $2 !~ /Serial|---/ { gsub(/ /, "", $2); print $2 }' "$snapshot")

# Inventory columns: Serial,Vendor,Model,Capacity,Host,First Use,Retired,Status,Comments
# Only Comments may contain quoted commas, so splitting the first 8 fields is safe.
declare -A status hostof
while IFS=, read -r serial _ _ _ h _ _ s _; do
    status["$serial"]="$s"
    hostof["$serial"]="$h"
done < <(tail -n +2 "$inventory")

problems=0
report() { echo "  - $1"; problems=$((problems + 1)); }

echo "Checking $snapshot against $inventory"
for serial in $attached; do
    if [[ -z "${status[$serial]+x}" ]]; then
        report "$serial is attached but missing from the inventory. Add a row."
    elif [[ "${status[$serial]}" != "In Use" && "${status[$serial]}" != "Suspect" ]]; then
        report "$serial is attached but its status is '${status[$serial]}'. Expected 'In Use' or 'Suspect'."
    elif [[ "${hostof[$serial]}" != "$host" ]]; then
        report "$serial is attached to $host but its host is '${hostof[$serial]}'."
    fi
done

for serial in "${!status[@]}"; do
    if [[ "${hostof[$serial]}" == "$host" && ( "${status[$serial]}" == "In Use" || "${status[$serial]}" == "Suspect" ) ]]; then
        grep -qx "$serial" <<<"$attached" || report "$serial is listed as '${status[$serial]}' on $host but isn't attached. Update its status."
    fi
done

if (( problems == 0 )); then
    echo "  Inventory matches the snapshot."
else
    echo "$problems problem(s). Fix drives.csv, then commit both files with the reason."
    exit 1
fi
