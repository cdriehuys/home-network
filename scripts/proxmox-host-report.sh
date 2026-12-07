#!/bin/sh
# Collect the facts behind docs/systems/proxmox.md from the Proxmox host.
# Read-only: changes nothing on the system. Prints no secrets, but the output
# has serials and MACs: scrub them before copying anything into the docs.
#
# Usage: `just pve-report`, or from the repo:
#   ssh root@pve.lan.qidux.com 'sh -s' < scripts/proxmox-host-report.sh > report.txt

NODE="$(hostname -s)"

section() { printf '\n===== %s =====\n' "$1"; }

section "Host"
hostname -f
date
uptime
pveversion -v

section "Hardware"
dmidecode -t system -t baseboard 2>/dev/null | grep -E 'Manufacturer|Product Name|Version' || echo "no dmidecode"
lscpu | grep -E 'Model name|^CPU\(s\)|Thread|Core|Socket|Virtualization'
printf 'aes: %s, sse4_2: %s\n' \
    "$(grep -qw aes /proc/cpuinfo && echo yes || echo NO)" \
    "$(grep -qw sse4_2 /proc/cpuinfo && echo yes || echo NO)"
free -h

section "Disks"
lsblk -o NAME,SIZE,MODEL,TYPE,FSTYPE,MOUNTPOINT
pvs 2>/dev/null
vgs 2>/dev/null
lvs 2>/dev/null
command -v zpool >/dev/null && zpool status 2>/dev/null

section "Storage (storage.cfg)"
cat /etc/pve/storage.cfg

section "Storage status"
pvesm status

section "Network"
cat /etc/network/interfaces
ip -br addr

section "VMs"
qm list

section "Containers"
pct list

for id in $(qm list | awk 'NR > 1 { print $1 }'); do
    section "VM $id config"
    qm config "$id" | grep -vE '^(sshkeys|cipassword|smbios1|vmgenid):'
done

for id in $(pct list | awk 'NR > 1 { print $1 }'); do
    section "Container $id config"
    pct config "$id"
done

section "Guests (cluster resources)"
pvesh get /cluster/resources --type vm --output-format json-pretty

section "Backup jobs (jobs.cfg)"
cat /etc/pve/jobs.cfg 2>/dev/null || echo "no jobs.cfg"

section "Recent backup tasks"
pvesh get "/nodes/${NODE}/tasks" --typefilter vzdump --limit 10 --output-format json-pretty

section "TLS / ACME"
pvenode acme account list 2>/dev/null
pvenode config get 2>/dev/null
for pem in /etc/pve/local/pveproxy-ssl.pem /etc/pve/local/pve-ssl.pem; do
    if [ -f "$pem" ]; then
        echo "$pem"
        openssl x509 -in "$pem" -noout -subject -issuer -enddate
    fi
done

section "Users, tokens and ACLs (no secrets)"
pveum user list
pveum user token list terraform@pve 2>/dev/null || echo "no terraform@pve tokens"
pveum acl list

section "Templates on local"
pveam list local

section "PCI passthrough (IOMMU, vfio)"
cat /proc/cmdline
cat /etc/kernel/cmdline 2>/dev/null
grep -E '^GRUB_CMDLINE_LINUX' /etc/default/grub 2>/dev/null
grep -vE '^\s*(#|$)' /etc/modules 2>/dev/null
grep -rhvE '^\s*(#|$)' /etc/modprobe.d/ 2>/dev/null
dmesg 2>/dev/null | grep -iE 'DMAR: IOMMU enabled|IOMMU.*enabled|remapping' | head -5
lspci -nnk 2>/dev/null | grep -A3 -E 'VGA|3D|Display'

section "USB devices"
lsusb 2>/dev/null || echo "no lsusb"
