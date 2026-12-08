# Services

Every service in the homelab: where it runs, where its data lives, and whether
that data is backed up. The [systems pages](../systems/) have the details;
this page is the one table to check before moving or dropping anything.

* **Checked:** 2026-12-08, against Argo CD, `kubectl get pvc -A`,
  `nomad job status` and the TrueNAS Cloud Sync task. Re-check with
  `just k8s-report`, `just nomad-report` and `just pve-report`.
* **Included:** anything that serves people or holds state that would hurt to
  lose. Stateless platform pieces (Cilium, cert-manager, reflector, the k3s
  Traefik) are on the [Kubernetes page](../systems/kubernetes.md#platform-components).
* **Backed up** means one of:
  * **B2:** the TrueNAS "Backblaze Backup" Cloud Sync task copies it off-site
    every night at 03:38. It covers all of `/mnt/Primary` except `Media/` and
    one private path ([TrueNAS](../systems/truenas.md#pool-primary)).
  * **Proxmox nightly:** the data is on a guest disk, so it's in the nightly
    backup of the whole guest to the NAS, which then goes to B2 with the rest
    of `/mnt/Primary` ([Proxmox backups](../systems/proxmox.md#backups)).
    Restoring one app's data means restoring a whole VM. That has never been
    tested (#17).
  * **No:** nothing copies it.

## Inventory

| Service | Platform | Namespace, job or host | Data | Backed up | Status |
|---------|----------|------------------------|------|-----------|--------|
| sonarr | k8s | `media` | Config: `local-path` on `k8s-agent-1`. Media: NFS `/mnt/Primary/Media`. | Config: B2, from the app's built-in backup job; also Proxmox nightly. Media: No. | Config moves to new storage (#18) |
| radarr | k8s | `media` | Config: `local-path` on `k8s-agent-3`. Media: NFS `/mnt/Primary/Media`. | Config: B2, from the app's built-in backup job; also Proxmox nightly. Media: No. | Config moves to new storage (#18) |
| prowlarr | k8s | `media` | Config: `local-path` on `k8s-agent-2` | B2, from the app's built-in backup job; also Proxmox nightly | Config moves to new storage (#18) |
| sabnzbd | k8s | `media` | Config: `local-path` on `k8s-server`. Media: NFS `/mnt/Primary/Media`. | Config: B2, from the app's built-in backup job; also Proxmox nightly. Media: No. | Config moves to new storage (#18) |
| *arr app backups | k8s | `media` | NFS `/mnt/Primary/backups/media-downloaders`, mounted at `/backups` in sonarr, radarr, prowlarr and sabnzbd | B2 | Restore one from the app's own backup settings |
| homepage | k8s | `homepage` | None | Nothing to back up | |
| registry | k8s | `registry` | NFS `/mnt/Primary/applications/registry` | B2 | Serves only house-docs; both go in #25 |
| sealed-secrets | k8s | `kube-system` | Signing keys, in the k3s datastore on `k8s-server` | Proxmox nightly only | Key backup (#23) |
| grafana | k8s | `monitoring` | `local-path` on `k8s-agent-1` | Proxmox nightly | **Dropping** (#25) |
| prometheus | k8s | `monitoring` | `local-path` on `k8s-agent-3` | Proxmox nightly | **Dropping** (#25). Crash-looping. |
| node-exporter | k8s | `monitoring` | None | Nothing to back up | **Dropping** (#25) |
| house-docs | k8s | `house-docs` | None | Nothing to back up | **Dropping** (#25) |
| magic-mirror | k8s | `magic-mirror` | None. Config is in git, secrets are SealedSecrets. | Rebuilt from code | Moved from Nomad in #30 |
| traefik | Nomad | `traefik` | ACME certs on NFS `/mnt/Primary/nomad/traefik-certs` | B2 | Replaced (#31) |
| home-assistant | Nomad | `home-assistant` | State on NFS `/mnt/Primary/nomad/home-assistant`. Config in the `home-assistant` GitHub repo. Secrets in Vault. | State: B2. Config: GitHub. Secrets: see Vault. | Moving to k8s (#32) |
| zwave-js | Nomad | `zwave-js` | NFS `/mnt/Primary/nomad/zwave-js` | B2 | Moving to k8s (#32) |
| Two private apps | k8s | Not in this repo | Config: `local-path` on `k8s-agent-2` and `k8s-agent-3`. Other data: NFS under `/mnt/Primary/applications`. | Config: Proxmox nightly. NFS: B2. | Moved from Nomad in #36. Config moves to new storage (#18) |
| Vault | LXC 110–111 | `vault1`, `vault2` | Stored in Consul | Through Consul | **Retiring** (#34, #35) |
| Consul | LXC 102–104 | `consul1`–`consul3` | LXC disks, including all of Vault's data | Proxmox nightly | **Retiring** (#35) |
| Nomad servers | LXC 105–107 | `nomad1`–`nomad3` | LXC disks (job state) | Proxmox nightly | **Retiring** (#35) |
| DNS (unbound) | Pi | `ns1`, `ns2` | None. Config from Ansible ([dns.yml](../../provisioning/dns.yml)). | Rebuilt from code | Consul DNS part replaced (#31) |
| Tailscale | Pi | `ns1`, `ns2` | None | Rebuilt from code | Nomad leftovers removed (#33) |
| Magic Mirror kiosk and `mm-controller` | Pi | `bedmirror` | None. Config from Ansible ([magic-mirror.yml](../../provisioning/magic-mirror.yml)). | Rebuilt from code | |
| Plex | Proxmox VM 101 | `Plex` | Config on its guest disk. Media from the NAS (not checked). | Config: Proxmox nightly. Media: No. | Made by hand. Adopt with Ansible (#1). |
| Proxmox guest backups | NAS | `freenas` | NFS `/mnt/Primary/backups/proxmox` | B2 | Restores untested (#17) |

Retired: the Nomad docker-registry (#29) and magic-mirror (#30) jobs. Their
data under `/mnt/Primary/nomad/` is deleted. The Nomad prometheus job (#41) is purged;
its data is left in `/opt/prometheus` on `nomad-compute-2` until #35.

Not deployed: `apps/flight-school` and `apps/postgres` are commented out in
[apps/vars.tf](../../apps/vars.tf). Both are **being dropped** (#25).

## Gaps

* **App config on `local-path` is tied to one node.** sonarr, radarr and
  prowlarr and sabnzbd also write their own scheduled backups to NFS, so their
  config survives a lost VM. grafana and prometheus have only the whole-VM
  backup, which has never been restored (#17), and they're being dropped. #18 moves the volumes.
* **The sealed-secrets key can only come back with the `k8s-server` VM.** A
  rebuilt cluster can't decrypt old SealedSecrets without it (#23).
* **Vault's only copy is in Consul** ([hidden dependency 5](../systems/nomad.md#hidden-dependencies)).
  Moving its secrets to SealedSecrets (#34) ends that.
* **B2 is a mirror, not a history.** The task runs in `SYNC` mode, so a file
  deleted or corrupted on the NAS is deleted or overwritten in B2 at the next
  run, unless the bucket keeps old versions. TODO: check the B2 bucket's
  lifecycle settings.
* **Media isn't backed up.** This is deliberate: it can be downloaded again
  ([TrueNAS](../systems/truenas.md#pool-primary)).
