# Nomad, Consul and Vault

Reference facts for the HashiCorp stack, and the dependencies on it that
aren't obvious from the code. All of it is being retired in favour of
[Kubernetes](./kubernetes.md) (epic #28,
[ADR 0004](../decisions/0004-retire-nomad-before-green-cluster.md)). Commands
live in the READMEs next to the code; this page links to them.

* **What:** Nomad schedules Docker jobs on two compute VMs. It runs none
  since #31. Consul does service discovery. Vault holds secrets, stored in
  Consul. Nothing reads them any more.
* **UIs:** Nomad <http://nomad1.lan.qidux.com:4646>, Consul
  <http://consul1.lan.qidux.com:8500>, Vault <http://vault1.lan.qidux.com:8200>.
  No ACLs on Nomad or Consul. Everything is plain HTTP.
* **Ingress:** none. Traefik on Nomad and `*.proxy.lan.qidux.com` were
  retired in #31. The only ingress is the Kubernetes one, `*.proxy2`.
* **Diagnostics:** `just nomad-report` collects the live facts on this page in
  one read-only run ([script](../../scripts/nomad-report.sh)). It reads Vault
  key names only if `VAULT_TOKEN` is set, and never reads values. Don't
  commit the output: it has internal IPs.
* **Code:** Ansible in [`provisioning/`](../../provisioning/README.md)
  ([consul.yml](../../provisioning/consul.yml),
  [vault.yml](../../provisioning/vault.yml),
  [nomad.yml](../../provisioning/nomad.yml),
  [dns.yml](../../provisioning/dns.yml)). The last job file was deleted in
  #31. Vault setup is in [`vault/`](../../vault/README.md).

## Topology

| Host | Proxmox | Role | IP (2026-12-08) |
|------|---------|------|-----------------|
| consul1–3 | LXC 102–104 | Consul servers | .12, .74, .158 |
| vault1–2 | LXC 110–111 | Vault servers (HA, vault1 active) and Consul agents | .23, .87 |
| nomad1–3 | LXC 105–107 | Nomad servers (nomad1 leader, UI) and Consul agents | .228, .47, .198 |
| nomadcompute1 | VM 109 (`nomad-compute-1`) | Nomad client, `meta.cluster=compute`, Docker. Z-Wave stick. | .64 |
| nomadcompute2 | VM 108 (`nomad-compute-2`) | Nomad client, `meta.cluster=compute`, Docker | .203 |
| ns1, ns2 | Raspberry Pis | DNS and Tailscale exit nodes. Consul agent and consul-template, unused since #31, until #35. No Nomad client since #33. | .2, .3 |
| bedmirror | Raspberry Pi | Magic Mirror kiosk and `mm-controller`. Consul agent, unused since #31, until #35. | .200 |

Sizes are in the [Proxmox guests table](./proxmox.md#guests). Proxmox names
the compute VMs `nomad-compute-N`; Nomad and Consul call them `nomadcomputeN`.
The LXCs get their IPs from DHCP. The compute VMs were made by hand and run
Debian 11.11. The Pis run Raspbian 11.8 (arm64).

| Software | Version | Pinned in |
|----------|---------|-----------|
| Nomad | 1.6.3 | [roles/nomad/defaults](../../provisioning/roles/nomad/defaults/main.yml) |
| Consul | 1.15.0 | [roles/consul/defaults](../../provisioning/roles/consul/defaults/main.yml) |
| Vault | 1.12.3 | [roles/vault/defaults](../../provisioning/roles/vault/defaults/main.yml) |
| consul-template | 0.30.0 | [roles/consul-template/defaults](../../provisioning/roles/consul-template/defaults/main.yml) |

All of these are years behind upstream. They won't be upgraded: they are
being retired.

## Jobs

None. The last one, traefik, was stopped and purged in #31. Which data the
old jobs left behind is in the [service inventory](../inventory/services.md).

`mm-controller` on `bedmirror` used to be behind Traefik. Home Assistant now
calls it directly at `http://bedmirror.lan.qidux.com:8080`
([Home Assistant](./home-assistant.md)).

Left for #35: the `traefik-certs-*` host volumes in
[nomad.yml](../../provisioning/nomad.yml), and Traefik's ACME certs in
`/nfs/nomad/traefik-certs`. The home-assistant and zwave-js data in
`/nfs/nomad/home-assistant` and `/nfs/nomad/zwave-js` is a pre-move copy from
#32. Their host volumes also stay defined until #35 (see [Quirks](#quirks)).

## Storage

The compute clients mount two NFS exports from
[TrueNAS](./truenas.md#pool-primary) ([nomad.yml](../../provisioning/nomad.yml)):

| Export | Mount | Holds |
|--------|-------|-------|
| `freenas.lan.qidux.com:/mnt/Primary/nomad` | `/nfs/nomad` | Most host volumes (see [Jobs](#jobs)) |
| `freenas.lan.qidux.com:/mnt/Primary/Media` | `/nfs/media` | Media |

The mounts use `nofail` and automount. If the NAS is down, jobs start with an
empty directory and don't fail. Host volumes under `/opt` are on the VM's own disk.
Only the nightly Proxmox backup of the VM covers them
([Backups](./proxmox.md#backups)).

## Vault

* **Storage:** Consul, under the `vault/` key prefix. There is no other copy
  (see [dependencies](#hidden-dependencies)).
* **Seal:** Shamir, one key share (`t=1, n=1`). The key is in the owner's
  password manager.
* **Secrets:** a KV v1 mount, `secrets/`, filled interactively by
  [provision-vault.py](../../vault/provision-vault.py). Nothing reads any of
  it since #34. Every secret still in use has a copy outside Vault:

  | Path | What | Read by |
  |------|------|---------|
  | `cloudflare` | DNS API token (ACME DNS-01) | Nothing. Traefik was retired in #31. cert-manager's copy, `cert-manager/cloudflare-api-token-secret`, comes from the `cloudflare_api_token` Terraform variable and matches |
  | `cloudflare/tunnels/home-assistant` | Tunnel token | Nothing. Same value as the SealedSecret `home-assistant/cloudflared-token` (#32) |
  | `home/location` | Elevation, latitude, longitude | Nothing. Set in the HA UI since #32 |
  | `google/home-assistant` | Google Cloud project ID and service account JSON | Nothing. Google Assistant was dropped in #32 |
  | `google/calendar/personal` | Calendar ICS URL | Nothing. Same value as `SECRET_CALENDAR_URL` in the SealedSecret `magic-mirror/magic-mirror-env` (#30) |
  | `todoist` | Access token, project ID | Nothing. The module was never deployed and was dropped in #30 |
  | `tailscale` | Auth key (30m advisory TTL) | Nothing. Stale: the Pis use a different key, `tailscale_authkey` in the Ansible vault, through the `artis3n.tailscale` role in [dns.yml](../../provisioning/dns.yml) (#33) |
  | `personal` | Email address | Nothing found in this repo |

  Checked against the live key list on 2026-12-08, by comparing hashes, not
  values. Vault also has **one key that isn't in provision-vault.py:** a
  Cloudflare tunnel token for a service outside this repo. Nothing in k8s or
  Nomad uses it. If that service is still needed, the token can be fetched
  again from the Cloudflare dashboard. `secrets/` is the only secrets mount.
  The only tokens are root and the Nomad servers' token.
* **Policies:** `nomad-server` (from [vault/policies](../../vault/policies/)),
  `default`, `root`, and `home-assistant-read`. That last one isn't in this
  repo, and no job asks for it (tasks set no `vault` block), so it looks
  unused.
* **Nomad integration:** Nomad servers hold a periodic token (72h) with the
  [`nomad-server` policy](../../vault/policies/nomad-server.hcl), and create
  task tokens from the [`nomad-cluster` role](../../vault/nomad-cluster-role.json)
  ([nomad.hcl](../../provisioning/roles/nomad/templates/nomad.hcl)). That policy
  lets every task read all of `secrets/*`.

## Hidden dependencies

Things that break somewhere else when this stack changes. #31 removed the
Consul-fed DNS for `*.proxy.lan.qidux.com` and Traefik's need for Vault
tokens and the Cloudflare token. What's left:

1. **Vault is sealed after every restart,** including a Proxmox host reboot.
   The owner unseals both vault1 and vault2 by hand with the key from their
   password manager. Nothing reads secrets any more (#34), so a sealed Vault
   breaks nothing.
2. **Vault's data lives in Consul.** Losing the three Consul LXCs loses every
   secret. They are covered only by the nightly Proxmox backup.
3. **The devcontainer and unbound still resolve `*.service.consul`.** The Pis
   forward the `consul` zone to their local agent
   ([unbound.conf](../../provisioning/roles/unbound/templates/unbound.conf)),
   and the devcontainer points the Nomad, Consul and Vault CLIs at
   `*.service.consul`. #35 removes both.

## Quirks

* **nomadcompute1 has no address in `nomad node status`.** Its HTTP address is
  `:4646` with no IP. Consul shows it at .64, and jobs on it work. Probably
  Nomad didn't detect an interface on that hand-built VM. Not investigated.
* **`traefik-certs-staging` points at the production path**
  ([nomad.yml](../../provisioning/nomad.yml)). Unused by any job.
* **Old host volumes** for prowlarr, radarr, sabnzbd and sonarr (`/opt/*`)
  are still defined on both compute nodes. Those apps run on Kubernetes now.
  So are `docker-registry` and `magic-mirror-{config,css}`, whose jobs were
  retired in #29 and #30. Their NFS directories were deleted, then recreated
  empty on 2026-12-08 (see the next quirk).
  [nomad.yml](../../provisioning/nomad.yml) still lists them; #35 removes the
  role. `prometheus` (`/opt/prometheus`) is defined on both
  nodes by hand, not in nomad.yml. Its job was purged in #41, and its 88 MB of
  data is left on nomadcompute2's disk for #35 to delete.
* **A Nomad client won't start if a host volume's path is missing.** It
  checks every `host_volume` path only at startup, so a deleted directory goes
  unnoticed until the agent restarts. Then it fails with `failed to validate
  volume` and systemd retries every 2 seconds. Running containers keep going,
  but the node goes `down`. On 2026-12-08 this hit nomadcompute2 after #36. The
  fix was recreating the three directories above, empty. Before deleting a
  volume's data, remove its `host_volume` first.
* **`cloudflared:latest`** isn't pinned, so a restart can change its version.
* **Throwaway LXC root password** (`abcde`) in the playbooks. It's only used to
  bootstrap the `ansible` user; `ssh-harden` then turns off password login.
