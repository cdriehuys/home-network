#!/bin/sh
# Print a Markdown snapshot of the disks attached to the NAS. Read-only.
#
# Normally run through `just nas-snapshot`, which writes
# docs/inventory/truenas-disks.md and checks it against drives.csv.
# Manual use:
#   ssh root@freenas.lan.qidux.com 'sh -s' < scripts/truenas-disk-snapshot.sh

POOL="${1:-Primary}"

glabels=$(glabel status | awk '$1 ~ /^gptid\// { print $1, $3 }')
zstat=$(zpool status -p "$POOL" | awk '$1 ~ /^gptid\// { print $1, $2, $3, $4, $5 }')
devlist=$(camcontrol devlist)

# Raw value of SMART attribute $2 from `smartctl -A` output $1, or "-".
attr() {
    printf '%s\n' "$1" | awk -v id="$2" '$1 == id { print $10; found = 1 } END { if (!found) print "-" }'
}

echo "# TrueNAS disks"
echo
echo "_Generated $(date '+%Y-%m-%d %H:%M %Z') on \`$(hostname)\` by [\`scripts/truenas-disk-snapshot.sh\`](../../scripts/truenas-disk-snapshot.sh)._"
echo "_Don't edit by hand. Run \`just nas-snapshot\` and commit with the reason for the change._"
echo
echo "Pool \`$POOL\`: **$(zpool list -H -o health "$POOL")**. $(zpool status "$POOL" | sed -n 's/^ *scan: */Last scan: /p')"
echo
echo "\"HBA target\" is the target from \`camcontrol devlist\`. It has matched the HBA slot in kernel logs so far."
echo
echo "| Serial | Model | Capacity | Firmware | Device | HBA target | Pool state | Errors R/W/C | SMART | Power-on h | Power cycles | Realloc (5) | Uncorr (187) | Timeouts (188) | Power-loss retracts (192) | Pending (197) | Offline unc (198) | CRC (199) |"
echo "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"

for d in $(sysctl -n kern.disks | tr ' ' '\n' | grep -E '^(a?da|nvd|nda)[0-9]+$' | sort -V); do
    # smartctl talks to NVMe drives through the controller (nvmeN), not the disk (nvdN/ndaN).
    case "$d" in
        nvd*|nda*) n="${d#nvd}"; dev="/dev/nvme${n#nda}" ;;
        *) dev="/dev/$d" ;;
    esac
    info=$(smartctl -i "$dev")
    attrs=$(smartctl -A "$dev")

    serial=$(printf '%s\n' "$info" | sed -n 's/^Serial [Nn]umber: *//p')
    model=$(printf '%s\n' "$info" | sed -n -e 's/^Device Model: *//p' -e 's/^Product: *//p' -e 's/^Model Number: *//p')
    capacity=$(printf '%s\n' "$info" | sed -n -e 's/^User Capacity:.*\[\(.*\)\].*/\1/p' -e 's/^Total NVM Capacity:.*\[\(.*\)\].*/\1/p')
    firmware=$(printf '%s\n' "$info" | sed -n -e 's/^Firmware Version: *//p' -e 's/^Revision: *//p')
    health=$(smartctl -H "$dev" | sed -n -e 's/.*result: *//p' -e 's/^SMART Health Status: *//p')
    target=$(printf '%s\n' "$devlist" | awk -v d="$d" '$0 ~ "[(,]" d "[),]" { for (i = 1; i < NF; i++) if ($i == "target") print $(i + 1) }')

    gptid=$(printf '%s\n' "$glabels" | awk -v p="${d}p" 'index($2, p) == 1 { print $1; exit }')
    pool_line=$(printf '%s\n' "$zstat" | awk -v g="$gptid" 'g != "" && $1 == g')
    if [ -n "$pool_line" ]; then
        state=$(echo "$pool_line" | awk '{ print $2 }')
        errors=$(echo "$pool_line" | awk '{ print $3 "/" $4 "/" $5 }')
    else
        state="not in $POOL"
        errors="-"
    fi

    echo "| $serial | $model | $capacity | $firmware | $d | $target | $state | $errors | $health | $(attr "$attrs" 9) | $(attr "$attrs" 12) | $(attr "$attrs" 5) | $(attr "$attrs" 187) | $(attr "$attrs" 188) | $(attr "$attrs" 192) | $(attr "$attrs" 197) | $(attr "$attrs" 198) | $(attr "$attrs" 199) |"
done
