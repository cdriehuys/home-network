#!/bin/sh
# Collect the facts behind docs/systems/nomad.md from Nomad, Consul and Vault.
# Read-only: only status, list and inspect calls, changes nothing. Never reads
# secret values. Runs on the workstation with the nomad, consul, vault, jq and
# dig CLIs (the devcontainer has them).
#
# The Vault KV section runs only when VAULT_TOKEN is set, and lists key names
# only.
#
# Usage: `just nomad-report`, or from the repo:
#   sh scripts/nomad-report.sh > report.txt

: "${NOMAD_ADDR:=http://nomad1.lan.qidux.com:4646}"
: "${CONSUL_HTTP_ADDR:=http://consul1.lan.qidux.com:8500}"
: "${VAULT_ADDR:=http://vault1.lan.qidux.com:8200}"
: "${VAULT_HOSTS:=vault1.lan.qidux.com vault2.lan.qidux.com}"
: "${DNS_SERVERS:=192.168.1.2 192.168.1.3}"
export NOMAD_ADDR CONSUL_HTTP_ADDR VAULT_ADDR

section() { printf '\n===== %s =====\n' "$1"; }

section "Report"
date
echo "NOMAD_ADDR=${NOMAD_ADDR}"
echo "CONSUL_HTTP_ADDR=${CONSUL_HTTP_ADDR}"
echo "VAULT_ADDR=${VAULT_ADDR}"

section "Nomad servers"
nomad server members 2>&1

section "Nomad clients"
nomad node status -verbose 2>&1

section "Nomad client details (meta, host volumes, drivers)"
for id in $(nomad node status -quiet 2>/dev/null); do
    nomad node status -json "${id}" 2>/dev/null | jq -r '
        "--- \(.Name) (\(.ID[0:8]))",
        "  status: \(.Status), address: \(.HTTPAddr), nomad: \(.Attributes["nomad.version"])",
        "  os: \(.Attributes["os.name"]) \(.Attributes["os.version"]), arch: \(.Attributes["cpu.arch"])",
        "  meta: \(.Meta | to_entries | map("\(.key)=\(.value)") | join(", "))",
        "  drivers: \(.Drivers | to_entries | map(select(.value.Detected)) | map(.key) | join(", "))",
        "  host volumes:",
        (.HostVolumes // {} | to_entries[] | "    \(.key) -> \(.value.Path)")'
done

section "Nomad jobs"
nomad job status 2>&1

section "Nomad job details (placement and images)"
for job in $(nomad job status -short 2>/dev/null | awk 'NR > 1 { print $1 }'); do
    echo "--- ${job}"
    nomad job inspect -json "${job}" 2>/dev/null | jq -r '
        (.Job // .) as $j |
        "  type: \($j.Type), version: \($j.Version), submitted: \($j.SubmitTime / 1e9 | floor | todate)",
        "  constraints: \([$j.Constraints[]?, ($j.TaskGroups[].Constraints[]?)] | map("\(.LTarget) \(.Operand) \(.RTarget)") | join("; "))",
        ($j.TaskGroups[] | .Name as $g | .Tasks[] |
            "  task \($g)/\(.Name): driver=\(.Driver) image=\(.Config.image // .Config.command // "-")",
            (.Templates[]? | "    template -> \(.DestPath)"),
            (.VolumeMounts[]? | "    volume \(.Volume) -> \(.Destination)"))'
    echo "  allocations:"
    nomad job allocs -json "${job}" 2>/dev/null | jq -r '
        .[] | select(.ClientStatus == "running") |
        "    \(.NodeName) \(.TaskGroup) \(.ClientStatus)"'
done

section "Consul members"
consul members 2>&1

section "Consul services"
consul catalog services -tags 2>&1

section "Consul service addresses"
for svc in traefik vault magic-mirror-controller; do
    echo "--- ${svc}"
    consul catalog nodes -service="${svc}" 2>&1
done

section "DNS answer for proxy.lan.qidux.com (unbound-consul on the Pis)"
for ns in ${DNS_SERVERS}; do
    printf '%s: ' "${ns}"
    dig +short "@${ns}" proxy.lan.qidux.com A 2>&1 | tr '\n' ' '
    echo
done

section "Vault health and seal status (no token needed)"
for host in ${VAULT_HOSTS}; do
    echo "--- ${host}"
    curl -s -m 5 "http://${host}:8200/v1/sys/seal-status" | jq -c '{type, sealed, t, n, version, storage_type}' 2>&1
    curl -s -m 5 "http://${host}:8200/v1/sys/leader" | jq -c '{ha_enabled, is_self, leader_address, active_time}' 2>&1
done

section "Vault mounts and KV key names"
if [ -z "${VAULT_TOKEN}" ]; then
    echo "VAULT_TOKEN not set: skipped. Run 'vault login' and export VAULT_TOKEN to include it."
else
    vault secrets list 2>&1
    echo
    echo "Keys under secrets/ (names only):"
    list_kv() {
        for key in $(vault kv list -format=json "secrets/$1" 2>/dev/null | jq -r '.[]'); do
            case "${key}" in
                */) list_kv "$1${key}" ;;
                *) echo "  secrets/$1${key}" ;;
            esac
        done
    }
    list_kv ""
    echo
    echo "Policies:"
    vault policy list 2>&1
    echo
    echo "Token roles:"
    vault list auth/token/roles 2>&1
fi
