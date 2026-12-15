#!/usr/bin/env bash
# Find VM templates on the Proxmox host that no cluster instance uses, and
# optionally delete them. How and when to run it:
# docs/runbooks/proxmox-prune-vm-templates.md.
#
# A template is in use if any of these names it:
#   * the `vm_template` output in any metal/ workspace's state;
#   * the default in metal/vars.tf;
#   * any metal/*.tfvars (values not applied yet).
# Every other template on the host is listed.
#
# Without --delete it only lists, and changes nothing. With --delete it asks
# before each deletion (qm destroy). VMs are full clones, so VMs cloned from
# a deleted template keep running.
#
# Usage: `just pve-prune-templates [--delete]`, or from the repo, with .env
# loaded: bash scripts/prune-vm-templates.sh [--delete]

set -euo pipefail

PVE="${PVE:-root@pve.lan.qidux.com}"
METAL="$(cd "$(dirname "$0")/../metal" && pwd)"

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

# "<template name>\t<where it's named>", one line per reference.
refs=""
add_ref() { refs+="$1"$'\t'"$2"$'\n'; }

# Applied: every workspace's state. A workspace with no outputs has nothing
# deployed. One with outputs but no vm_template can't be checked, so stop.
workspaces="$(env -u TF_WORKSPACE tofu -chdir="$METAL" workspace list | sed 's/^[* ]*//; /^$/d')"
while read -r ws; do
  outputs="$(TF_WORKSPACE="$ws" tofu -chdir="$METAL" output -json)"
  [[ "$(jq 'length' <<<"$outputs")" == 0 ]] && continue
  name="$(jq -r '.vm_template.value // empty' <<<"$outputs")"
  if [[ -z "$name" ]]; then
    echo "Workspace $ws has no vm_template output, so its template is unknown." >&2
    echo "Apply it once (just metal-provision with TF_WORKSPACE=$ws), then run this again." >&2
    exit 1
  fi
  add_ref "$name" "workspace $ws"
done <<<"$workspaces"

# Not applied yet: the default and every tfvars file.
default="$(awk '/^variable "vm_template"/ {v = 1} v && /default *=/ {
  match($0, /"[^"]+"/); print substr($0, RSTART + 1, RLENGTH - 2); exit }' "$METAL/vars.tf")"
if [[ -z "$default" ]]; then
  echo "Couldn't find vm_template's default in metal/vars.tf." >&2
  exit 1
fi
add_ref "$default" "default in vars.tf"
for f in "$METAL"/*.tfvars; do
  [[ -e "$f" ]] || continue
  name="$(sed -nE 's/^[[:space:]]*vm_template[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$f")"
  [[ -n "$name" ]] && add_ref "$name" "$(basename "$f")"
done

# Templates on the host: vmid, name, tags.
templates="$(ssh -n -o BatchMode=yes "$PVE" pvesh get /cluster/resources --type vm --output-format json \
  | jq -r '.[] | select(.template == 1) | [.vmid, .name, (.tags // "")] | @tsv' | sort -n)"

is_named() { cut -f1 <<<"$refs" | grep -qxF "$1"; }
named_by() { awk -F'\t' -v n="$1" '$1 == n {print $2}' <<<"$refs" | sort -u | paste -sd, - | sed 's/,/, /g'; }

echo "Templates in use:"
unused=()
while IFS=$'\t' read -r id name tags; do
  [[ -z "$id" ]] && continue
  if is_named "$name"; then
    printf '  %s  %s  (%s)\n' "$id" "$name" "$(named_by "$name")"
  else
    unused+=("$id"$'\t'"$name"$'\t'"$tags")
  fi
done <<<"$templates"

# A name with no template means that instance's next plan fails.
host_names="$(cut -f2 <<<"$templates")"
while read -r name; do
  [[ -z "$name" ]] && continue
  grep -qxF "$name" <<<"$host_names" && continue
  echo "warning: no template named $name on the host, named by: $(named_by "$name")" >&2
done < <(cut -f1 <<<"$refs" | sort -u)

echo "Templates no instance uses: ${#unused[@]}"
for row in "${unused[@]}"; do
  IFS=$'\t' read -r id name tags <<<"$row"
  printf '  %s  %s  %s\n' "$id" "$name" "$tags"
done

if ! $delete; then
  [[ ${#unused[@]} -gt 0 ]] && echo "Run with --delete to remove them, one prompt each."
  exit 0
fi

for row in "${unused[@]}"; do
  IFS=$'\t' read -r id name tags <<<"$row"
  if confirm "Delete template $id ($name)?"; then
    ssh -n -o BatchMode=yes "$PVE" "qm destroy '$id'"
  fi
done
