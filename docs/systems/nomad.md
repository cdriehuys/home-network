# Nomad, Consul and Vault

Reference facts for the HashiCorp stack, and the dependencies on it that
aren't obvious from the code. All of it is being retired in favour of
[Kubernetes](./kubernetes.md) (epic #28,
[ADR 0004](../decisions/0004-retire-nomad-before-green-cluster.md)). Commands
live in the READMEs next to the code; this page links to them.

* **What:** Nomad schedules Docker jobs on two compute VMs. Consul does service
  discovery and feeds Traefik and the DNS Pis. Vault holds the secrets the jobs
  read, and stores them in Consul.
* **UIs:** Nomad <http://nomad1.lan.qidux.com:4646>, Consul
  <http://consul1.lan.qidux.com:8500>, Vault <http://vault1.lan.qidux.com:8200>.
  No ACLs on Nomad or Consul. Everything is plain HTTP.
* **Ingress:** `*.proxy.lan.qidux.com`, Traefik on Nomad. The Kubernetes
  ingress is `*.proxy2`.
* **Diagnostics:** `just nomad-report` collects the live facts on this page in
  one read-only run ([script](../../scripts/nomad-report.sh)). It reads Vault
  key names only if `VAULT_TOKEN` is set, and never reads values. The output
  names the private jobs, so don't commit it.
* **Code:** Ansible in [`provisioning/`](../../provisioning/README.md)
  ([consul.yml](../../provisioning/consul.yml),
  [vault.yml](../../provisioning/vault.yml),
  [nomad.yml](../../provisioning/nomad.yml),
  [dns.yml](../../provisioning/dns.yml)). Jobs are in
  [provisioning/files/nomad/](../../provisioning/files/nomad/) and are
  submitted by hand (`nomad job run`). Vault setup is in [`vault/`](../../vault/README.md).

## Topology

| Host | Proxmox | Role | IP (2026-12-08) |
|------|---------|------|-----------------|
| consul1–3 | LXC 102–104 | Consul servers | .12, .74, .158 |
| vault1–2 | LXC 110–111 | Vault servers (HA, vault1 active) and Consul agents | .23, .87 |
| nomad1–3 | LXC 105–107 | Nomad servers (nomad1 leader, UI) and Consul agents | .228, .47, .198 |
| nomadcompute1 | VM 109 (`nomad-compute-1`) | Nomad client, `meta.cluster=compute`, Docker. Z-Wave stick. | .64 |
| nomadcompute2 | VM 108 (`nomad-compute-2`) | Nomad client, `meta.cluster=compute`, Docker | .203 |
| ns1, ns2 | Raspberry Pis | DNS and Tailscale exit nodes. Consul agent (until #31). No Nomad client since #33. | .2, .3 |
| bedmirror | Raspberry Pi | Magic Mirror kiosk. Consul agent only. | .200 |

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

Live on 2026-12-08. All are `service` jobs with Docker, constrained to
`meta.cluster=compute`. Every hostname is under `proxy.lan.qidux.com`. Which
data is backed up is in the [service inventory](../inventory/services.md).

| Job | Runs (live image) | Placed on | Hostname | Vault paths | Data | Retired by |
|-----|-------------------|-----------|----------|-------------|------|------------|
| traefik | `traefik:v2.11.18` | nomadcompute1 (any compute node can run it) | ports 80, 443, 8080 on the host | `cloudflare` | `/nfs/nomad/traefik-certs/production` (ACME certs) | #31 |
| home-assistant | `home-assistant:2025.10.3` and `cloudflared:latest` | nomadcompute1 | `homeassistant`, host port 8123, plus a Cloudflare tunnel | `home/location`, `google/home-assistant`, `cloudflare/tunnels/home-assistant` | `/nfs/nomad/home-assistant` | #32 |
| zwave-js | `zwave-js-ui:11.5.2` | nomadcompute1 only (`meta.zwave_device`) | `zwave`, `ws.zwave` | none | `/nfs/nomad/zwave-js/store` | #32 |
| magic-mirror | `registry.proxy2…/magic-mirror:v2.23.0` (see [image](#magic-mirror-image)) | nomadcompute2 (any compute node) | `magic-mirror` | `home/location`, `google/calendar/personal` | `/nfs/nomad/magic-mirror/{config,css}` | #30 |
| prometheus | `prom/prometheus:v2.54.1` | nomadcompute2 only (pinned by name) | `prometheus` | none | `/opt/prometheus` on nomadcompute2's local disk | Dropped (#41). **Not in this repo.** |
| Two private jobs | Not in this repo | One per compute node, pinned by name | Under `proxy` | none | Local disk and NFS | #36 |

`magic-mirror-controller` (`mm-controller`) is also behind Traefik, but it runs
on `bedmirror` itself. Ansible registers it in Consul
([magic-mirror.yml](../../provisioning/magic-mirror.yml)).

**The repo's job files aren't what's running.** Check against
`just nomad-report` before relying on them:

* home-assistant runs `2025.10.3`; [the file](../../provisioning/files/nomad/home-assistant.hcl) says `2024.12.5`.
* zwave-js runs `11.5.2`; [the file](../../provisioning/files/nomad/zwave-js.hcl) says `9.29.0`.
* magic-mirror was last submitted in 2023-12. The file adds a Todoist module
  (`secrets/todoist`) that isn't deployed.

## Storage

The compute clients mount two NFS exports from
[TrueNAS](./truenas.md#pool-primary) ([nomad.yml](../../provisioning/nomad.yml)):

| Export | Mount | Holds |
|--------|-------|-------|
| `freenas.lan.qidux.com:/mnt/Primary/nomad` | `/nfs/nomad` | Most host volumes (see the Data column above) |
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
  [provision-vault.py](../../vault/provision-vault.py). It holds both tokens
  and Home Assistant config:

  | Path | What | Read by |
  |------|------|---------|
  | `cloudflare` | DNS API token (ACME DNS-01) | traefik |
  | `cloudflare/tunnels/home-assistant` | Tunnel token | home-assistant (cloudflared) |
  | `home/location` | Elevation, latitude, longitude | home-assistant, magic-mirror |
  | `google/home-assistant` | Google Cloud project ID and service account JSON | home-assistant |
  | `google/calendar/personal` | Calendar ICS URL | magic-mirror |
  | `todoist` | Access token, project ID | Nothing deployed (see drift above) |
  | `tailscale` | Auth key (30m advisory TTL) | Nothing. The Pis get Tailscale from the `artis3n.tailscale` role in [dns.yml](../../provisioning/dns.yml) (#33) |
  | `personal` | Email address | Nothing found in this repo |

  Checked against the live key list on 2026-12-08. Vault also has **one key
  that isn't in provision-vault.py,** and no job reads it: a Cloudflare tunnel
  token for a service outside this repo. #34 decides whether it's still needed.
  `secrets/` is the only secrets mount.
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

Things that break somewhere else when this stack changes. #31–#36 remove each
one.

1. **DNS for `*.proxy.lan.qidux.com` comes from Consul.** On the DNS Pis,
   consul-template ([`unbound-consul`](../../provisioning/roles/unbound-consul/templates/unbound-consul.hcl))
   writes the IPs of Consul's `traefik` service into unbound as a `redirect`
   zone for `proxy.lan.qidux.com`. Today that answer is only nomadcompute1
   (.64). If Consul is down, the record goes stale. If Traefik is stopped, the
   zone has no answers. If Traefik moves to the other node, the IP changes. #31
   replaces it.
2. **zwave-js needs the USB stick on nomadcompute1.** The job only places on a
   node with `meta.zwave_device`, set in
   [host_vars](../../provisioning/host_vars/nomadcompute1.lan.qidux.com.yml) to
   the stick's `/dev/serial/by-id/` path. The stick reaches the VM through
   Proxmox USB passthrough to VM 109 ([hardware](./proxmox.md#hardware)). It
   can't move to another node without moving the passthrough (#32).
3. **Home Assistant needs a Vault token that expires.** The Nomad servers'
   token is periodic with a 72h period. Nomad renews it while it can reach
   Vault. If Vault is unreachable or sealed for more than 72h, the token
   expires and can't be renewed. Running tasks keep going, but any job that
   reads secrets (home-assistant, traefik, magic-mirror) fails to start or
   restart. To fix it, follow
   [Renewing the Nomad token](../../vault/README.md#renewing-the-nomad-token).
4. **Vault is sealed after every restart,** including a Proxmox host reboot.
   The owner unseals both vault1 and vault2 by hand with the key from their
   password manager. Until then, no job can read secrets, and the 72h clock in
   3 is running.
5. **Vault's data lives in Consul.** Losing the three Consul LXCs loses every
   secret. They are covered only by the nightly Proxmox backup.
6. **Home Assistant config is split three ways.** The YAML comes from
   `github.com/cdriehuys/home-assistant` at a pinned ref (`2b1f4a7`, the job's
   `artifact` block). Location and Google credentials come from Vault. State
   is on NFS. Moving HA (#32) needs all three, and the Vault values have to
   become SealedSecrets (#34).
7. **magic-mirror pulls from the Kubernetes registry.** Its image is in
   [apps/registry](../../apps/registry/) at `registry.proxy2.lan.qidux.com`
   (servicelb on .5–.8). If that registry or its DNS is down, the job's next
   pull fails. The Nomad docker-registry job was retired in #29. The
   `bedmirror` kiosk loads `https://magic-mirror.proxy.lan.qidux.com`
   through Nomad's Traefik (#31).
8. **Every Traefik certificate needs the Cloudflare token in Vault.** ACME
   DNS-01 runs inside the traefik job. The certs persist on NFS, so this only
   matters when a renewal is due or the volume is lost.

## Quirks

* **nomadcompute1 has no address in `nomad node status`.** Its HTTP address is
  `:4646` with no IP. Consul shows it at .64, and jobs on it work. Probably
  Nomad didn't detect an interface on that hand-built VM. Not investigated.
* **`traefik-certs-staging` points at the production path**
  ([nomad.yml](../../provisioning/nomad.yml)). Unused by any job.
* **Old host volumes** for prowlarr, radarr, sabnzbd and sonarr (`/opt/*`)
  are still defined on both compute nodes. Those apps run on Kubernetes now.
  So is `docker-registry` (`/nfs/nomad/docker-registry`), whose job was
  retired in #29. [nomad.yml](../../provisioning/nomad.yml) still lists it;
  #35 removes the role.
* **Traefik's dashboard is open** on port 8080 of nomadcompute1
  (`api.insecure: true`).
* **`cloudflared:latest`** isn't pinned, so a restart can change its version.
* **Throwaway LXC root password** (`abcde`) in the playbooks. It's only used to
  bootstrap the `ansible` user; `ssh-harden` then turns off password login.
* **Jobs aren't deployed by any automation.** Ansible provisions the hosts,
  but someone ran `nomad job run` by hand, so the files drift (see
  [Jobs](#jobs)).

## magic-mirror image

Built by hand on 2023-04-17. Its Dockerfile isn't in any repo, so this is
reconstructed from the image history. #30 rebuilds it from a Dockerfile.

* Base `node:18.16.0-alpine`, amd64 only, `NODE_ENV=production`.
* MagicMirror `v2.23.0`, cloned from `github.com/MichMich/MagicMirror` into
  `/opt/magic_mirror`, then `npm run install-mm`.
* `MMM-Todoist` cloned from `github.com/cbrooker/MMM-Todoist` (`master`) into
  `modules/`, then `npm install`.
* Entrypoint `npm run server`. No config in the image: the job mounts
  `config.js` and `css/`.
* Tags `latest` and `v2.23.0`, same manifest digest
  `sha256:da48436dd76e461490883392d46db0707a81922cdc4016e0869280a02f309580`.
  Copied byte for byte from the old Nomad registry in #29.
