# .env holds the B2 key and the OpenTofu state passphrase (see .env.example).
set dotenv-load

# The cluster instance is the OpenTofu workspace, named after the instance:
# TF_WORKSPACE=<pet>. See docs/systems/kubernetes.md#instances.
workspace := env("TF_WORKSPACE", "")
# The instance's <workspace>.tfvars, in the stack directory.
var_file := "-var-file=" + workspace + ".tfvars"
# Written by metal-fetch-kubeconfig, read by platform/ and the k8s recipes.
# Every recipe that uses it depends on _instance, which refuses an unset
# TF_WORKSPACE.
kubeconfig := "platform/.kubeconfig." + workspace

# Show available recipes
default:
    @just --list

# Create template for Proxmox VMs using Packer
[group('metal')]
create-vm-template:
    #!/usr/bin/env bash
    set -euo pipefail
    # Packer uses OpenTofu's terraform@pve token: "<user>@<realm>!<name>=<secret>".
    token="${TF_VAR_proxmox_api_token:-}"
    if [[ "${token}" != *!*=* ]]; then
        echo "Set TF_VAR_proxmox_api_token in .env (see .env.example and docs/runbooks/proxmox-build-vm-template.md)." >&2
        exit 1
    fi
    export PKR_VAR_proxmox_username="${token%%=*}"
    export PKR_VAR_proxmox_token="${token#*=}"
    packer init ./metal/packer
    packer build ./metal/packer

# All bare metal configuration steps
[group('metal')]
metal: metal-provision metal-configure

# Provision Proxmox VMs
[group('metal')]
metal-provision: _instance
    #!/usr/bin/env bash
    set -euo pipefail
    pushd ./metal
    tofu init
    tofu apply {{ var_file }}

# Configure VMs using Ansible; extra arguments go to ansible-playbook, e.g. --tags alerting
[group('metal')]
metal-configure *args: _instance && metal-fetch-kubeconfig
    #!/usr/bin/env bash
    key_file="$(mktemp)"
    function cleanup {
        echo "Removing key file ${key_file}"
        rm "${key_file}"
    }
    trap 'cleanup' EXIT

    pushd ./metal
    tofu output -raw provisioning_key_private > "${key_file}"

    uv run ansible-playbook \
        --private-key "${key_file}" \
        --inventory ./inventory \
        site.yml {{ args }}

# Update OS packages on the k3s nodes, one at a time, rebooting if needed
[group('metal')]
metal-os-update: _instance
    #!/usr/bin/env bash
    set -euo pipefail
    key_file="$(mktemp)"
    function cleanup {
        echo "Removing key file ${key_file}"
        rm "${key_file}"
    }
    trap 'cleanup' EXIT

    pushd ./metal
    tofu output -raw provisioning_key_private > "${key_file}"

    uv run ansible-playbook \
        --private-key "${key_file}" \
        --inventory ./inventory \
        os-update.yml

# Fetch the Kubernetes config file
[group('metal')]
metal-fetch-kubeconfig: _instance
    #!/usr/bin/env bash
    set -euf

    # Fetch again when the client certificate expires within 60 days too:
    # the server's weekly timer renews its own by then (ADR 0015).
    auth_check="$(KUBECONFIG={{ kubeconfig }} kubectl auth can-i get pods 2>/dev/null || true)"
    if [[ "${auth_check}" = "yes" ]] && KUBECONFIG={{ kubeconfig }} kubectl config view --raw --minify \
            -o jsonpath='{.users[0].user.client-certificate-data}' \
            | base64 -d | openssl x509 -noout -checkend $((60 * 86400)) > /dev/null 2>&1; then
        echo "Valid Kubernetes config already present"
        exit 0
    fi

    key_file="$(mktemp)"
    function cleanup {
        echo "Removing key file ${key_file}"
        rm "${key_file}"
    }
    trap 'cleanup' EXIT

    pushd ./metal
    tofu output -raw provisioning_key_private > "${key_file}"

    uv run ansible-playbook \
        --private-key "${key_file}" \
        --inventory ./inventory \
        --extra-vars "kubeconfig_dest=../{{ kubeconfig }}" \
        download-kubeconfig.yml


# SSH into a VM by name
[group('metal')]
ssh vm:
    #!/usr/bin/env bash
    key_file="$(mktemp)"
    function cleanup {
        echo "Removing key file ${key_file}"
        rm "${key_file}"
    }
    trap 'cleanup' EXIT

    pushd ./metal
    tofu output -raw provisioning_key_private > "${key_file}"
    chmod 600 "${key_file}"

    vms="$(tofu output -json vms)"
    ip="$(echo "${vms}" | jq -r '.["{{ vm }}"]')"

    if [[ "${ip}" = "null" ]]; then
        echo "No VM named {{ vm }} in ${vms}"
        exit 1
    fi

    echo "Connecting to {{ vm }} through ${ip}"
    ssh -i "${key_file}" -o StrictHostKeyChecking=no "provisioning@${ip}"

# Show a Proxmox VM's or template's ID, tags and disks, by name (read-only)
[group('metal')]
pve-vm name:
    #!/usr/bin/env bash
    set -euo pipefail
    ssh root@pve.lan.qidux.com bash -s -- "{{ name }}" <<'EOF'
    id="$(qm list | awk -v n="$1" '$2 == n {print $1}')"
    if [[ -z "${id}" ]]; then
        echo "No VM or template named $1" >&2
        exit 1
    fi
    echo "id: ${id}"
    qm config "${id}" | grep -E '^(template|tags|(scsi|virtio|sata)[0-9]+):'
    EOF

# List VM templates no instance uses; --delete removes them, asking for each
[group('metal')]
pve-prune-templates *args:
    bash scripts/prune-vm-templates.sh {{ args }}

# Output the public key used for provisioning
[group('metal')]
give-me-the-public-key:
    #!/usr/bin/env bash
    pushd ./metal > /dev/null
    tofu output -raw provisioning_key_public

# Output the private key used for provisioning
[group('metal')]
give-me-the-private-key:
    #!/usr/bin/env bash
    pushd ./metal > /dev/null
    tofu output -raw provisioning_key_private

# Provision the platform used to run applications
[group('platform')]
platform: _instance metal-fetch-kubeconfig
    #!/usr/bin/env bash
    set -euo pipefail
    pushd ./platform
    tofu init
    tofu apply {{ var_file }}

# Reset the initial Argo CD password
[group('platform')]
reset-initial-argocd-password: _instance metal-fetch-kubeconfig
    #!/usr/bin/env bash
    set -euf

    export KUBECONFIG={{ kubeconfig }}
    export ARGOCD_SERVER="$(tofu -chdir=platform output -raw argocd_hostname):443"
    initial_password="$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d)"

    # update-password needs a session, so log in first. Keep the session in a
    # throwaway config: changing the password invalidates it anyway.
    config_dir="$(mktemp -d)"
    trap 'rm -rf "${config_dir}"' EXIT
    config="${config_dir}/config"
    argocd login "${ARGOCD_SERVER}" \
        --config "${config}" \
        --username admin \
        --password "${initial_password}" \
        --grpc-web
    argocd account update-password \
        --config "${config}" \
        --account admin \
        --current-password "${initial_password}" \
        --grpc-web

    # If the above completed successfully, we can delete the secret.
    kubectl -n argocd delete secret argocd-initial-admin-secret

# Check Home Assistant's configuration.yaml with the deployed HA version
[group('apps')]
ha-check-config: _instance
    #!/usr/bin/env bash
    set -euo pipefail
    export KUBECONFIG={{ kubeconfig }}
    image="$(grep -m1 -o 'ghcr.io/home-assistant/home-assistant:[^[:space:]]*' apps/home-assistant/deployment.yaml)"
    # A throwaway pod, so it runs wherever kubectl works. The first run pulls
    # the image (about 1.5 GB). The exit code is 0 even for a bad config, so
    # check the output instead.
    out="$(kubectl run "ha-check-config-$(date +%s)" --rm -i --quiet --restart=Never \
        --pod-running-timeout=10m --image="${image}" --command -- sh -c '
            mkdir -p /tmp/c && cat > /tmp/c/configuration.yaml &&
            cd /tmp/c && touch automations.yaml scripts.yaml scenes.yaml &&
            python -m homeassistant --script check_config -c /tmp/c' \
        < apps/home-assistant/configuration.yaml)"
    echo "${out}"
    if grep -qE 'Incorrect config|Failed config' <<< "${out}"; then
        exit 1
    fi

# Collect Kubernetes cluster and datastore facts into a report file (read-only)
[group('k8s')]
k8s-report out='k8s-report.txt': _instance
    #!/usr/bin/env bash
    set -uo pipefail
    KUBECONFIG={{ kubeconfig }} sh scripts/k8s-cluster-report.sh > {{ out }}

    # The datastore's facts need the server's disk. Proxmox runs the script
    # in the server VM through the QEMU guest agent, so no SSH key is needed.
    # k3s names each node after its VM.
    server="$(KUBECONFIG={{ kubeconfig }} kubectl get nodes -l node-role.kubernetes.io/control-plane \
        -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)"
    id=""
    if [[ -n "${server}" ]]; then
        id="$(ssh root@pve.lan.qidux.com qm list | awk -v n="${server}" '$2 == n {print $1}')"
    fi
    if [[ -n "${id}" ]]; then
        ssh root@pve.lan.qidux.com qm guest exec "${id}" --timeout 600 --pass-stdin 1 -- sh -s \
            < scripts/k3s-datastore-report.sh | jq -r '."out-data", (."err-data" // empty)' >> {{ out }}
    else
        echo "===== Datastore =====" >> {{ out }}
        echo "Skipped: no control-plane node with {{ kubeconfig }}, or no Proxmox VM named '${server}'." >> {{ out }}
    fi
    echo "Wrote {{ out }}. It has internal IPs and names: don't commit it."

# List Proxmox CSI volumes nothing uses; --delete removes them, asking for each
[group('k8s')]
k8s-prune-volumes *args: _instance
    KUBECONFIG={{ kubeconfig }} bash scripts/prune-pvc-disks.sh {{ args }}

# Stop an app and copy its volume into a new PVC on the proxmox StorageClass
[group('k8s')]
k8s-move-volume namespace deployment old new size *app: _instance
    KUBECONFIG={{ kubeconfig }} bash scripts/move-pvc.sh {{ namespace }} {{ deployment }} {{ old }} {{ new }} {{ size }} {{ app }}

# Bind a kept Proxmox CSI disk (vm-9999-pvc-*) to a PVC with a static PV
[group('k8s')]
k8s-attach-volume namespace pvc disk: _instance
    KUBECONFIG={{ kubeconfig }} bash scripts/attach-pvc-disk.sh {{ namespace }} {{ pvc }} {{ disk }}

# Collect Proxmox host facts into a report file (read-only)
[group('metal')]
pve-report out='pve-report.txt':
    ssh root@pve.lan.qidux.com 'sh -s' < scripts/proxmox-host-report.sh > {{ out }}
    @echo "Wrote {{ out }}. It has serials and MACs: don't commit it."

# Check the B2 bucket and key for OpenTofu state; --apply, --replace-key or --test-key
[group('state')]
b2-state-bucket *args:
    uv run scripts/b2-state-bucket.py {{ args }}

# Run the B2 CLI with the state key from .env, e.g. to list old state versions
# Arguments pass through as given, quotes included.
[group('state')]
[positional-arguments]
b2 *args:
    B2_APPLICATION_KEY_ID="${AWS_ACCESS_KEY_ID}" B2_APPLICATION_KEY="${AWS_SECRET_ACCESS_KEY}" uvx b2@5.0.4 "$@"

# Run tofu in a stack directory, with the B2 key and passphrase from .env
# Arguments pass through as given, so -replace='res["name"]' works.
[group('state')]
[positional-arguments]
tofu dir *args:
    #!/usr/bin/env bash
    shift
    tofu -chdir="{{ dir }}" "$@"

# Every instance is a named workspace with its own tfvars (ADR 0016), so
# nothing may run against the default workspace.
[private]
_instance:
    #!/usr/bin/env bash
    ws="${TF_WORKSPACE:-}"
    if [[ -z "${ws}" || "${ws}" = "default" ]]; then
        echo "Set TF_WORKSPACE to the instance's name (just new-instance makes one)." >&2
        exit 1
    fi
    for f in "metal/${ws}.tfvars" "platform/${ws}.tfvars"; do
        if [[ ! -f "${f}" ]]; then
            echo "No ${f}: is TF_WORKSPACE=${ws} right? just new-instance writes it." >&2
            exit 1
        fi
    done

# Pick a name and an IP block for a new cluster instance, and write its tfvars
[group('metal')]
new-instance *args:
    uv run scripts/new-instance.py {{ args }}

# Collect TrueNAS disk diagnostics into a report file (read-only)
[group('nas')]
nas-report out='nas-report.txt':
    ssh root@freenas.lan.qidux.com 'sh -s' < scripts/truenas-disk-report.sh > {{ out }}
    @echo "Wrote {{ out }}. Interpret it with docs/runbooks/truenas-disk-errors-smart-clean.md"

# Print the TrueNAS NFS shares' mapping and host settings (read-only)
[group('nas')]
nas-shares:
    #!/usr/bin/env bash
    set -euo pipefail
    ssh root@freenas.lan.qidux.com 'midclt call sharing.nfs.query' | jq -r '
      def ug(u; g): [u, g] | map(select(. != null and . != "")) | join(":");
      .[] | [((.paths // [.path]) | join(",")),
             (if .enabled then "on" else "off" end),
             (if .ro then "ro" else "rw" end),
             "maproot=\(ug(.maproot_user; .maproot_group))",
             "mapall=\(ug(.mapall_user; .mapall_group))",
             "hosts=\(((.networks // []) + (.hosts // [])) | if length == 0 then "any" else join(" ") end)"]
      | @tsv' | column -t -s $'\t'

# Regenerate the TrueNAS disk snapshot and check it against the drive inventory
[group('nas')]
nas-snapshot:
    #!/usr/bin/env bash
    set -euo pipefail
    tmp="$(mktemp)"
    trap 'rm -f "${tmp}"' EXIT
    ssh root@freenas.lan.qidux.com 'sh -s' < scripts/truenas-disk-snapshot.sh > "${tmp}"
    mv "${tmp}" docs/inventory/truenas-disks.md
    scripts/check-drive-inventory.py docs/inventory/truenas-disks.md docs/inventory/drives.csv
    git --no-pager diff --stat -- docs/inventory/
