#!/bin/sh
# Collect everything needed to diagnose TrueNAS (CORE / FreeBSD) disk errors.
# Read-only: changes nothing on the system.
#
# Usage: `just nas-report`, or from the repo:
#   ssh root@freenas.lan.qidux.com 'sh -s' < scripts/truenas-disk-report.sh > report.txt
#   ssh root@freenas.lan.qidux.com 'sh -s -- OtherPool' < scripts/truenas-disk-report.sh
#
# What to do with the output: docs/runbooks/truenas-disk-errors-smart-clean.md

POOL="${1:-Primary}"
SMART_IDS='^(5|9|12|187|188|192|197|198|199)$'
LOG_PATTERN='Command timeout|Invalidating pack|UNIT ATTENTION|Medium Error|Unrecovered|ioc terminated|Retries exhausted|GEOM_MIRROR'

section() { printf '\n===== %s =====\n' "$1"; }

all_logs() {
    # Oldest rotated logs first, then the current one.
    for f in $(ls -r /var/log/messages.*.bz2 2>/dev/null); do bzcat "$f"; done
    cat /var/log/messages
}

section "Host"
hostname
date
uptime

section "Pool status ($POOL)"
zpool status -v "$POOL"

section "Recent resilver/scrub/clear history"
zpool history -i "$POOL" | grep -iE 'resilver|scrub|clear|replace|online|offline' | tail -15

section "gptid -> disk mapping"
glabel status | grep gptid

section "HBA"
sas3flash -listall 2>/dev/null | grep -E '^[0-9]|Adapter' || sas2flash -listall 2>/dev/null | grep -E '^[0-9]|Adapter' || echo "no sas2flash/sas3flash"

section "Disks on controllers"
camcontrol devlist -v

disks=$(sysctl -n kern.disks | tr ' ' '\n' | grep -E '^a?da[0-9]+$' | sort -V)

section "Per-disk SMART (5 realloc, 9 hours, 12 power cycles, 187/188 uncorrectable/timeouts, 192 power-loss retracts, 197/198 pending/offline, 199 CRC)"
for d in $disks; do
    echo "--- $d"
    smartctl -i "/dev/$d" | grep -E 'Device Model|Serial Number|Firmware Version'
    smartctl -H "/dev/$d" | grep -iE 'overall-health|result'
    smartctl -A "/dev/$d" | awk -v ids="$SMART_IDS" '$1 ~ ids { printf "  %-4s %-26s %s\n", $1, $2, $10 }'
    echo "  sataphy (nonzero only):"
    smartctl -l sataphy "/dev/$d" | awk '/^0x/ && $3 != 0 { printf "    %s\n", $0 }'
done

section "Log hits per disk (all retained logs)"
all_logs | grep -E "$LOG_PATTERN" > /tmp/disk-report-log.$$
for d in $disks; do
    printf '%-6s timeouts=%-4s medium_errors=%-4s dropped=%s\n' "$d" \
        "$(grep -c "[(]$d:.*Command timeout" /tmp/disk-report-log.$$)" \
        "$(grep -ciE "[(]$d:.*(Medium Error|Unrecovered)" /tmp/disk-report-log.$$)" \
        "$(grep -c "[(]$d:.*Invalidating pack" /tmp/disk-report-log.$$)"
done
echo "Oldest retained log line: $(all_logs | head -1 | cut -c1-15)"

section "Last 40 matching log lines"
tail -40 /tmp/disk-report-log.$$
rm -f /tmp/disk-report-log.$$
