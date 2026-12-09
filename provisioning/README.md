# Provisioning

This directory contains the Ansible playbooks for the Raspberry Pis. The
Kubernetes VMs are provisioned from [`metal/`](../metal/).

## Overview

* __DNS:__ Two Raspberry Pis (`ns1`, `ns2`) running `unbound` and Tailscale
  ([dns.yml](./dns.yml))
* __Magic Mirror:__ the `bedmirror` kiosk and its controller
  ([magic-mirror.yml](./magic-mirror.yml))

Both playbooks also run [tasks/remove-consul.yml](./tasks/remove-consul.yml),
a one-time cleanup of Consul files on the Pis. Delete it once no host has them.

## Run It

Open the project in the defined VS Code dev container. This ensures that the
necessary environment is set up.

```bash
# This has to be done once.
echo "$VAULT_PASSWORD" > .vault_password

# Run it!
ansible-playbook -i inventory.yml

# Run a specific playbook
ansible-playbook -i inventory.yml dns.yml

# Run multiple playbooks
ansible-playbook -i inventory.yml dns.yml magic-mirror.yml
```

## Prerequisites

The requirements that have to be met by each piece of hardware on the network
before they can be provisioned.

### Raspberry Pis

* SD card flashed with Raspberry Pi OS Lite
* SSH access enabled through the Raspberry Pi Imager software with the default
  username and password of `pi` and `raspberry`

This can be accomplished using either the advanced settings of `rpi-imager`, or
by writing some files to the `bootfs` of a formatted SD card.

```shell
cd path/to/mounted/bootfs
touch ssh
echo "pi:$(echo 'raspberry' | openssl passwd -6 -stdin)" > userconf
```

## Troubleshooting

### SSH Authentication Failed

The VS Code dev container connects to the SSH agent on the host to forward your
keys. On Windows, this will be the WSL backend that Docker is run through rather
than the SSH agent on the base Windows install. If you're seeing "Permission
denied: public key", make sure that the SSH agent is running in WSL.
