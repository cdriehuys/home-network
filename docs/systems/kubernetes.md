# Kubernetes

Reference facts for the k3s cluster, and the full order to build it from an
empty Proxmox host. Commands live in the [`justfile`](../../justfile) and the
READMEs next to the code; this page links to them.

* **What:** k3s on four VMs on the [Proxmox host](./proxmox.md). It runs the
  apps in [`apps/`](../../apps/) through Argo CD.
* **API:** `https://192.168.1.5:6443` (the server VM). Kubeconfig:
  `platform/.kubeconfig`, see [Kubeconfig](#kubeconfig).
* **Ingress:** `*.proxy2.lan.qidux.com`, TLS from one wildcard certificate.
  Argo CD is at <https://argocd.proxy2.lan.qidux.com>. Apps also answer on
  `<app>.apps.lan.qidux.com`, the name every [instance](#instances) uses,
  but this cluster's certificate doesn't cover it.
* **Diagnostics:** `just k8s-report` collects the live facts on this page in
  one read-only run ([script](../../scripts/k8s-cluster-report.sh)), including
  certificate expiry, and the server's datastore size and compaction lag,
  which it reads in the server VM through the Proxmox guest agent
  ([script](../../scripts/k3s-datastore-report.sh)). It lists
  secret names but not their contents. Don't commit the output.
* **Code:** three layers. `metal/` and `platform/` are OpenTofu stacks with
  state in B2 ([ADR 0010](../decisions/0010-opentofu-state-in-b2.md)), one
  workspace per cluster instance ([Instances](#instances)). `apps/` is plain
  manifests that Argo CD syncs from git; `platform/` installs the root
  Application that points at it
  ([ADR 0012](../decisions/0012-argocd-app-of-apps.md)).

| Layer | Directory | Makes | State |
|-------|-----------|-------|-------|
| Metal | [`metal/`](../../metal/) | VMs (OpenTofu), k3s (Ansible) | B2 `metal/terraform.tfstate` |
| Platform | [`platform/`](../../platform/) | Cilium, Argo CD and its root Application, cert-manager, reflector, Proxmox CSI, SMB CSI driver, NFS volumes | B2 `platform/terraform.tfstate` |
| Apps | [`apps/`](../../apps/) | One Argo CD Application per app (`apps/<name>.yaml`) and the app's manifests (`apps/<name>/`) | git, synced by Argo CD |

The cluster on this page (`k8s-*`, .5–.8, `proxy2`) predates
[instances](#instances). Its `metal`, `platform` and Argo CD Application
state is in Terraform Cloud, and nothing runs against it: it's replaced by
an instance, not moved ([ADR 0011](../decisions/0011-replace-dont-migrate-cluster.md), #27).
It has no root Application: its Applications were made by an `apps/`
Terraform stack, and each one syncs `apps/<name>/` from `HEAD`. So a change
inside an app's directory reaches it, and new or changed `apps/<name>.yaml`
files don't. Recipes run with `TF_WORKSPACE` unset use its kubeconfig,
`platform/.kubeconfig`; `just metal` and `just platform` refuse to.

## Instances

One code base makes more than one cluster. Each instance has a pet name, one
short lowercase word such as `otter`, and is the OpenTofu workspace of that
name in `metal/` and `platform/`, picked with `TF_WORKSPACE`
([ADR 0016](../decisions/0016-pet-named-instances-stable-apps-domain.md)).
Its settings are in `metal/<pet>.tfvars` and `platform/<pet>.tfvars`, which
the `justfile` passes. `just new-instance` picks a free name and IP block and
writes both ([script](../../scripts/new-instance.py)). The `default`
workspaces aren't used: the `justfile` and both stacks refuse them.

Instances share the Proxmox host, the LAN and the DNS Pis, so these differ
per instance:

| What | Value for instance `otter` | Set by |
|------|----------------------------|--------|
| VM names | `otter-server`, `otter-agent-N` | the workspace name |
| IPs | block A (.16–.23) or B (.24–.31): the server first, agents after it | `first_ip` (16 or 24), `agent_count` (1–7) |
| Proxmox CSI role, user, token | `CSI-otter`, `kubernetes-csi-otter@pve`, `csi-otter` | the workspace name ([csi.tf](../../metal/csi.tf)) |
| Z-Wave USB mapping | `zwave-otter`, on `otter-agent-<zwave_agent>`, live instance only | `zwave_agent` (0 for none) |
| Own domain | `otter.lan.qidux.com`; Argo CD at `argocd.otter.lan.qidux.com` | the workspace name |
| Kubeconfig | `platform/.kubeconfig.otter` | the workspace name |
| State | `env:/otter/<stack>/terraform.tfstate` | the workspace name |

And these mark the live instance:

| What | Live instance | Others (`just new-instance` default) | Set by |
|------|---------------|--------------------------------------|--------|
| Apps the root Application syncs | all `apps/*.yaml` | `homepage.yaml` | `apps_include` |
| Private apps | yes | none | `private_apps_repo` |
| Z-Wave stick | `zwave_agent = 1` | `0` | `zwave_agent` |
| `apps.lan.qidux.com` in DNS | points at its node IPs | no | [dns.yml](../../provisioning/group_vars/dns/dns.yml) |

* Every instance serves apps at `<app>.apps.lan.qidux.com`. Its wildcard
  certificate covers `apps.lan.qidux.com` and its own domain, each with
  `*.`. Each instance's set of names differs, so rebuilding one doesn't
  count against another's Let's Encrypt duplicate-certificate limit (5 per
  week). `cert_issuer` is `letsencrypt-production` by default.
* `platform/` reads metal's outputs from the same workspace, including the
  Z-Wave node, so the two stacks can't disagree on it.
* A domain resolves only once it has an `unbound_static_routes` entry with
  the instance's node IPs
  ([dns.yml](../../provisioning/group_vars/dns/dns.yml)). A redirect zone
  hides any LAN host with the same name, so check that no LAN host has the
  pet's name (`just new-instance` prints the check and the entry).
* `metal-configure` limits Ansible to the instance's VMs.
* `just tofu` doesn't pass the instance's tfvars. Give
  `-var-file=<pet>.tfvars` to every `plan`, `apply` and `destroy`, and again
  when applying a saved plan: tofu still loads `local.auto.tfvars`, whose
  `private_apps_repo` differs from the plan's on any instance that isn't
  live, and the apply stops with `Value saved in the plan file for variable
  "private_apps_repo" is different from the one given to the current command`.

### Make an instance live

DNS decides which instance users reach. To switch, while the other instance
still runs:

1. On the new instance, add apps to `apps_include` as they move, as a brace
   glob such as `"{homepage.yaml,sealed-secrets.yaml,magic-mirror.yaml}"`,
   until it's `"*.yaml"`, and apply `platform` each time. Restore the
   [sealing keys](#restore) first, and include `sealed-secrets.yaml` before
   any app that has a SealedSecret: without the controller, Argo CD can't
   sync those apps (`failed to discover server resources for group version
   bitnami.com/v1alpha1`). Remove the `private_apps_repo = ""` line when the
   private apps move. Move app data and the Z-Wave stick as in #27. The
   private apps' NFS share,
   `/mnt/Primary/applications`, allows only listed hosts: add the new
   instance's IP block on the NAS first ([TrueNAS](./truenas.md)).
2. Point the `apps` entry in `unbound_static_routes` at the new instance's
   node IPs and run [dns.yml](../../provisioning/dns.yml). Clients cache the
   answer for 30 seconds.

## Topology

| VM | IP | vCPU | RAM | Disk | Role |
|----|----|------|-----|------|------|
| `k8s-server` | 192.168.1.5 | 2 | 4 GB | 40 GB | k3s server (control plane, SQLite datastore). Also runs pods: it has no taint. |
| `k8s-agent-1` | 192.168.1.6 | 2 | 4 GB | 30 GB | k3s agent. Has the Z-Wave stick: the one deliberately pinned node ([Home Assistant](./home-assistant.md#pinning)). |
| `k8s-agent-2` | 192.168.1.7 | 2 | 4 GB | 30 GB | k3s agent |
| `k8s-agent-3` | 192.168.1.8 | 2 | 4 GB | 30 GB | k3s agent |

Sizes are in [metal/vars.tf](../../metal/vars.tf). Proxmox IDs are in the
[guests table](./proxmox.md#guests). All four are on the one Proxmox host, so
there is no HA: one control-plane node, one disk.

The code builds the server with a taint, so it runs only the control plane
([ADR 0013](../decisions/0013-k3s-server-sqlite-control-plane-only.md)).
It still gets 4 GB (`server_memory`): with 2 GB and no app pods, `k3s-server`
on `owl` used about 1.5 GB after an agent rebooted, the kernel killed
processes for memory and the API stopped answering. Changing
`server_memory` reboots the server.
The live `k8s-server` was built before that and differs until the cutover
(#27).

* **k3s:** `v1.36.7+k3s1`, pinned in
  [group_vars/all/k3s.yml](../../metal/group_vars/all/k3s.yml). Installed by
  the `k3s.orchestration` collection ([k3s-ansible](https://github.com/k3s-io/k3s-ansible))
  1.3.0, pinned in [requirements.yml](../../requirements.yml). The live
  cluster runs `v1.32.1+k3s1` until the cutover (#27).
* **Certificate renewal:** a weekly timer on each node restarts k3s when any
  of its certificates (CAs aside) expires within 60 days, so k3s renews them
  ([ADR 0015](../decisions/0015-renew-k3s-certificates-by-restart.md),
  [role](../../metal/roles/k3s-cert-renew/)). The live cluster doesn't have
  it until the cutover (#27).
* **Server args:** `--flannel-backend=none --disable-network-policy`, so Cilium
  can be the CNI. Until `just platform` installs Cilium, nodes stay `NotReady`.
  `--disable=local-storage` turns off k3s's `local-path` StorageClass, so
  `proxmox` is the only default ([Storage](#storage)).
  `--node-taint=CriticalAddonsOnly=true:NoExecute` keeps app pods on the
  agents. The live server doesn't have it yet.
* **OS:** Debian 13 from the Packer template ([how VMs are built](./proxmox.md#how-vms-are-built)),
  kept up to date as in [OS updates](#os-updates). Ansible also installs
  `nfs-common` and node_exporter ([site.yml](../../metal/site.yml)). No
  Docker: k3s runs its own containerd. The live nodes were built from the
  older Debian 12 template and stay on it until the cutover (#27).
* **No swap:** the template has no swap partition. kubelet expects swap
  off, and without it a node under memory pressure evicts pods instead of
  slowing down. Each VM's RAM is set in [metal/vars.tf](../../metal/vars.tf).
* **Live (2026-12-08):** all four nodes `Ready` on `v1.32.1+k3s1`, kernel
  6.1.0-40, containerd 1.7.23-k3s2. Built 2025-10-28.

## OS updates

* **Security updates:** unattended-upgrades installs Debian security
  updates on every node daily. The Packer template installs it, and
  [site.yml](../../metal/site.yml) turns it on
  (`/etc/apt/apt.conf.d/20auto-upgrades`). It never reboots a node: Debian's
  default `Automatic-Reboot` is `false`.
* **Everything else, and reboots:** `just metal-os-update`
  ([playbook](../../metal/os-update.yml)), monthly. It updates the agents,
  then the server, one at a time: drain, `apt dist-upgrade`, reboot only if
  `/var/run/reboot-required` exists, wait for `Ready`, uncordon. See
  [Kubernetes: OS updates](../runbooks/k8s-os-update.md).
* **A new template:** replace agents one at a time
  ([Kubernetes: replace an agent](../runbooks/k8s-replace-agent.md)).
  A new template for the server means a new cluster
  ([ADR 0011](../decisions/0011-replace-dont-migrate-cluster.md)).
* **k3s itself** isn't an apt package, so neither path touches it. Its
  version is `k3s_version`.
* **Live (2026-12-12):** the live nodes were built before site.yml turned
  unattended-upgrades on. Their last package upgrade was at build time,
  2025-10-28 (checked on `k8s-agent-3`).

## Platform components

| Component | Version | Installed by | Notes |
|-----------|---------|--------------|-------|
| Cilium | chart 1.20.5 | [platform/main.tf](../../platform/main.tf) | CNI. Namespace `cilium`, 1 operator replica, Prometheus metrics on. |
| Argo CD | chart `argo-cd` 10.20.9 (v3.6.6) | [platform/main.tf](../../platform/main.tf) | Namespace `argocd`. Server runs `--insecure`; TLS ends at the ingress. The chart adds NetworkPolicies for Argo CD's pods, which Cilium enforces; `argocd-server` accepts traffic from anywhere. The root Application `root` comes from chart `argocd-apps` 2.0.10 ([platform/apps.tf](../../platform/apps.tf)); see [Apps](#apps). |
| cert-manager | v1.21.3 | [platform/cert-manager.tf](../../platform/cert-manager.tf) | ClusterIssuers `letsencrypt-production` and `letsencrypt-staging`, Cloudflare DNS-01. They and the wildcard Certificate come from the local chart [platform/charts/certificates](../../platform/charts/certificates/) (release `certificates` in `cert-manager`). Issues `lan-wildcard-tls` in `default` for `proxy2.lan.qidux.com` and `*.proxy2.lan.qidux.com`. |
| reflector | 10.0.81 | [platform/cert-manager.tf](../../platform/cert-manager.tf) | Copies `default/lan-wildcard-tls` into other namespaces, using annotations the Certificate's `secretTemplate` ([wildcard-certificate.yaml](../../platform/charts/certificates/templates/wildcard-certificate.yaml)) puts on the source. It creates the `argocd` copy itself (auto-reflection) whenever the source appears or changes. App namespaces ask for their copies in their manifests; `reflection-allowed` permits that. A namespace without a filled copy gets Traefik's self-signed default certificate. |
| sealed-secrets | chart 2.17.0 | Argo CD app [apps/sealed-secrets](../../apps/sealed-secrets/) | Controller `sealed-secrets` in `kube-system`, not the chart's usual `sealed-secrets-controller`, so `kubeseal` needs `--controller-name sealed-secrets`. Chart repo is `https://bitnami.github.io/sealed-secrets`. Key renewal is off; the keys are backed up ([Sealing keys](#sealing-keys)). |
| Traefik | 3.7.19 (chart 40.1.8+up40.1.0), chosen by k3s | k3s built-in, values in [metal/manifests/traefik-config.yaml](../../metal/manifests/traefik-config.yaml) | The only IngressClass. servicelb exposes ports 80 and 443 on all four node IPs (.5–.8). Port 80 redirects every request to HTTPS (301 for GET, 308 for other methods). See [Traefik settings](#traefik-settings). |
| csi-driver-smb | chart 1.20.4 | [platform/storage.tf](../../platform/storage.tf) | Namespace `kube-system`: one controller, plus a node pod on every node. Static PVs only, no StorageClass. See [SMB shares](#smb-shares). |
| Proxmox CSI | chart `proxmox-csi-plugin` 0.5.17 (v0.23.0) | [platform/storage.tf](../../platform/storage.tf) | Namespace `csi-proxmox`: one controller, plus a node pod on every node. Makes the default StorageClass `proxmox`. Its Proxmox token comes from metal/ ([Proxmox CSI](#proxmox-csi)). |

The live cluster runs older releases until the cutover (#27): Cilium 1.17.0,
`argo-cd` 7.6.9 (v2.12.4), cert-manager v1.17.2, reflector v9.1.37 and
Traefik 2.11.18 (chart 27.0.201+up27.0.2). csi-driver-smb was installed on
2026-12-08; the others on 2025-10-28.

### Traefik settings

k3s installs Traefik itself. Its chart values are overridden by the
`HelmChartConfig` `kube-system/traefik`, kept in
[metal/manifests/traefik-config.yaml](../../metal/manifests/traefik-config.yaml).

* **Deployed by:** [site.yml](../../metal/site.yml), which copies the file to
  `/var/lib/rancher/k3s/server/manifests/` on the server. k3s applies that
  directory on its own and redeploys Traefik when the file changes.
* **Without Ansible** (it reads the SSH key from `metal/` outputs):
  `kubectl apply -f metal/manifests/traefik-config.yaml` gives the same
  result. Run `just metal-configure` later so the file is also on the server.
  Not on the live cluster: its Traefik v2 chart uses `ports.web.redirectTo`
  and ignores the v3 keys in the file, so the redirect would stop.
* **Check:** `curl -sI http://argocd.proxy2.lan.qidux.com` returns `308` (a HEAD request) with
  an `https://` `Location`. Every Ingress needs a `tls:` block, because port 80
  only redirects.
* **On a k3s update:** the new k3s may bring a new Traefik chart. Check the
  file against that chart's `values.yaml` in the same change, and run the
  check above ([ADR 0014](../decisions/0014-keep-k3s-bundled-traefik.md)).

## Apps

Each app is an Argo CD Application in `apps/<name>.yaml` that syncs
`apps/<name>/` from `HEAD` of this repo, with auto-sync, prune, self-heal and
`CreateNamespace=true`
([ADR 0012](../decisions/0012-argocd-app-of-apps.md)).

* **Root Application:** `root`, installed by
  [platform/apps.tf](../../platform/apps.tf). It syncs the top-level
  `apps/*.yaml` files (`apps_include`), never the app directories, with
  auto-sync, prune and self-heal.
* **Add an app:** its manifests or chart in `apps/<name>/`, and an
  Application in `apps/<name>.yaml` copied from another one.
* **Remove an app:** delete `apps/<name>.yaml`. Its finalizer makes Argo CD
  delete the app's workloads too. `proxmox` disks stay (`Retain`): see
  [Removed volumes](#removed-volumes).
* **Turn auto-sync off for one app:**
  `kubectl -n argocd patch application <app> --type json -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]'`.
  The root ignores each app's `syncPolicy`, so it doesn't undo this. Turn it
  back on with
  `kubectl -n argocd patch application <app> --type merge -p '{"spec":{"syncPolicy":{"automated":{"prune":true,"selfHeal":true}}}}'`.
  For the same reason, a `syncPolicy` change in `apps/<name>.yaml` reaches
  only Applications created after it; patch existing ones by hand.

This table is only where each app runs. What each one holds and
how it's backed up is in the [service inventory](../inventory/services.md).

| App | Namespace | Volumes | Notes |
|-----|-----------|---------|-------|
| homepage | `homepage` | none | Helm chart wrapper. At `proxy2.lan.qidux.com`. |
| sonarr, radarr | `media` | `proxmox` config, NFS media and backups | |
| prowlarr | `media` | `proxmox` config, NFS backups | |
| sabnzbd | `media` | `proxmox` config, NFS media and backups | |
| magic-mirror | `magic-mirror` | none | Community image `karsten13/magicmirror`, pinned by digest. `config.js` is a ConfigMap; secrets come from a SealedSecret as env vars (`SECRET_*` ones stay server-side). A ConfigMap change needs `kubectl -n magic-mirror rollout restart deploy/magic-mirror`: it's mounted with `subPath`, so the pod never sees updates. The `bedmirror` kiosk loads it. |
| sealed-secrets | `kube-system` | none | See above |
| home-assistant | `home-assistant` | `proxmox` config, NFS backups | HA plus a cloudflared sidecar. See [Home Assistant](./home-assistant.md). |
| zwave-js | `home-assistant` | `proxmox` store, the USB stick | Pinned to the node labelled `home-network/zwave-stick=true`. See [Home Assistant](./home-assistant.md#pinning). |

`apps/whoami` has manifests but no Application.

Argo CD also has the Application `private`, which isn't in `apps/`. It
deploys two private apps from `k8s/` in a private repository, which has its
own README. [platform/apps.tf](../../platform/apps.tf) installs it next to the
root, with the repository credential, when `private_apps_repo` and
`private_apps_ssh_key` are set. They go in `platform/local.auto.tfvars`, so
this repository never names the private one. The root doesn't prune it,
since the root didn't create it. Their storage is in the tables below,
without names. Their SMB share follows [SMB shares](#smb-shares).

## Storage

| StorageClass | Backed by | Used by | Defined in |
|--------------|-----------|---------|------------|
| `proxmox` (default) | A disk on the Proxmox host's `local-lvm`, attached to the VM that runs the pod. `Retain`, and in the nightly backup. | App config (the *arrs, sabnzbd, Home Assistant, zwave-js, the private apps) | [platform/storage.tf](../../platform/storage.tf) |
| `nfs-shared` | Static PVs on TrueNAS `freenas.lan.qidux.com`. No provisioner: each PV is written by hand. | Media and backups (`media` namespace), the private apps | [platform/storage.tf](../../platform/storage.tf) |

NFS exports used: `/mnt/Primary/Media`, `/mnt/Primary/backups/media-downloaders`,
and the private apps' data under `/mnt/Primary/applications` (pool details on the
[TrueNAS page](./truenas.md)). The PVs claim `1Gi` but NFS doesn't enforce it.
Apps that run as root need the share settings in
[NFS shares](./truenas.md#nfs-shares). Without them, writes fail and reads
still work.

App volumes won't move to NFS: sqlite apps broke on it. To move a volume
from another StorageClass onto `proxmox`, follow
[Kubernetes: move a volume to proxmox](../runbooks/k8s-move-volume-to-proxmox.md).

### Proxmox CSI

[ADR 0007](../decisions/0007-block-storage-csi.md) explains the choice.

* Each PV is a disk named `vm-9999-pvc-<uid>` on `local-lvm`. The plugin
  hot-plugs it into the VM that runs the pod (`scsi1` and up in `qm config`)
  and moves it when the pod moves. The `9999` keeps Proxmox from deleting it
  with a VM.
* Disks have `backup=1`, so they're in the nightly backup of whichever VM has
  them at 02:14. To restore one, don't restore the VM: follow
  [Kubernetes: restore a volume from backup](../runbooks/k8s-restore-volume-from-backup.md).
* Another cluster on the host can use a kept disk through a hand-written PV:
  [Kubernetes: attach a kept volume](../runbooks/k8s-attach-kept-volume.md).
* `reclaimPolicy: Retain`: removing an app (or its PVC) leaves the PV
  `Released` and the disk on the host, detached. A detached disk isn't in any
  backup. See [Removed volumes](#removed-volumes).
* Every node has `topology.kubernetes.io/region=homelab` and
  `topology.kubernetes.io/zone=pve`, set by platform/. Without the zone, new
  volumes fail.
* The API user `kubernetes-csi@pve`, role `CSI` and token `csi` are made by
  [metal/csi.tf](../../metal/csi.tf). platform/ reads the token from the
  `homelab` workspace's state.

#### Removed volumes

A Released PV keeps its disk until someone deletes both. Pruning them, getting
one back, and removing an app together with its data are in the runbook
[Kubernetes: prune unused volumes](../runbooks/k8s-prune-unused-volumes.md)
(`just k8s-prune-volumes`, [script](../../scripts/prune-pvc-disks.sh)).

### SMB shares

Use these for NAS shares that need a username and password. csi-driver-smb
mounts an existing share as a static PV. The PV, the PVC and the credentials
go in the app's directory under `apps/`, not in `platform/`:

- A SealedSecret with `username` and `password` keys, named in the PV's
  `csi.nodeStageSecretRef`.
- A PV with `csi.driver: smb.csi.k8s.io`,
  `volumeAttributes.source: //freenas.lan.qidux.com/<share>`, and a
  `volumeHandle` that no other PV uses (for example
  `freenas.lan.qidux.com/<share>##`). Set `storageClassName: ""` and the
  `mountOptions` the app needs (for example `dir_mode`, `file_mode`, `uid`,
  `gid`, `vers=3.0`).
- A PVC that binds to it with `volumeName`.

The share's name must not match the SMB username. The NAS has a `[homes]`
share, so a share named after the user who connects resolves to that user's
home directory instead, and the mount fails with `mount error(2): No such
file or directory`.

The nodes don't need `cifs-utils`: the driver's node pod runs `mount.cifs`
itself, and the Debian 13 kernel has the `cifs` module.

Live (2026-12-08): a test pod mounted a temporary credentialed share, wrote
and read a file, then read it again after moving from `k8s-agent-3` to
`k8s-server`.

## Bootstrap from zero

The order to build the cluster on an empty Proxmox host. Steps in **bold**
are manual. Epic #19 removes them; each one links its issue.

1. **Proxmox ready:** steps 1–8 of the
   [Proxmox bootstrap](./proxmox.md#bootstrap-from-bare-metal).
2. **Workstation:**
   * `uv sync` for Ansible ([`pyproject.toml`](../../pyproject.toml)), then
     `ansible-galaxy install -r requirements.yml`. The devcontainer runs both
     when it's created and puts `.venv/bin` on `PATH`.
   * `provisioning/.vault_password`, for the k3s join token
     ([Join token](#join-token)). The devcontainer points Ansible at it.
   * `.env` for OpenTofu and Packer: copy [`.env.example`](../../.env.example)
     and fill in the B2 state key ("Homelab OpenTofu state B2 key") and the
     state passphrase ("Homelab OpenTofu state passphrase") from the password
     manager, and the `terraform@pve` token
     ([metal/README.md](../../metal/README.md#proxmox-authentication)). `just` loads it; it's gitignored. See
     [Backblaze B2](./backblaze-b2.md#opentofu-state-bucket).
   * `argocd`, `kubectl`, `helm`, `just`, `jq`, `tofu` (the devcontainer has them)
   * Variables: `email`, `cloudflare_api_token`, `private_apps_repo` and
     `private_apps_ssh_key` ([Apps](#apps)) go in `platform/local.auto.tfvars`.
     The deploy key is a read-only deploy key on the private repository.
     The file is gitignored. State backends hold no variables. Without
     it, OpenTofu prompts for each value. On 2026-12-08 the platform
     file wasn't on the workstation. The live `cloudflare_api_token` is in
     the cluster, in secret `cloudflare-api-token-secret` in `cert-manager`.
   * `.env` comes first: the kubeconfig fetch and `just ssh` read
     `metal/` outputs from B2.
3. **Instance:** `just new-instance` picks a name and IP block and writes
   the tfvars ([Instances](#instances)). For the instance that goes live,
   edit them as its comments say. Then `export TF_WORKSPACE=<pet>` for every
   step below.
4. If the template `vm_template` names isn't on the host, build one and set
   `vm_template` to its name
   ([runbook](../runbooks/proxmox-build-vm-template.md)). Without it,
   step 5's plan fails and lists the templates that exist.
5. `just metal`: `metal-provision` (OpenTofu makes the VMs), then
   `metal-configure` (Ansible installs k3s), then `metal-fetch-kubeconfig`.
   The first `tofu init` in a new workspace may ask to create it. If it fails
   because the workspace doesn't exist, run
   `env -u TF_WORKSPACE just tofu metal workspace new <pet>` (and the same for
   `platform` before step 9), then run again.
6. **Kubeconfig handoff:** step 5 writes `platform/.kubeconfig.<pet>` and
   points it at the server IP. `platform/` reads that file directly.
   Everything else uses your default kubeconfig, so for `kubectl` and the
   steps below run `export KUBECONFIG=$PWD/platform/.kubeconfig.<pet>`. Check
   the fetch really ran (see [Quirks](#quirks)).
7. **Sealing keys:** restore them now, before step 9 starts the controller,
   so it uses the old keys and existing SealedSecrets decrypt. See
   [Sealing keys](#sealing-keys).
8. **App data:** give each app its kept disk now, before step 9 lets Argo CD
   create the PVCs, with
   [Kubernetes: attach a kept volume](../runbooks/k8s-attach-kept-volume.md).
   Each PV then waits for its PVC. A PVC that Argo CD creates first gets a
   new empty disk. When the host's disks are lost too, restore them from the
   nightly backup first
   ([restore a volume](../runbooks/k8s-restore-volume-from-backup.md)).
9. **`just platform`** (one pass; #26 confirms it). Its last
   step installs the root Application and the private apps' Application, and
   Argo CD then syncs every app. Wait for `kubectl get certificate -n default lan-wildcard` to
   show `Ready`, and for `kubectl -n argocd get applications` to show every
   app `Synced` and `Healthy`.
10. **DNS:** make `<pet>.lan.qidux.com` and `*.<pet>.lan.qidux.com` resolve
    to every node IP of the instance; servicelb answers on each. For the live
    instance, point `apps` at the same IPs ([Make an instance live](#make-an-instance-live)).
    The records are `unbound_static_routes` in
    [provisioning/group_vars/dns/dns.yml](../../provisioning/group_vars/dns/dns.yml),
    which the [unbound role](../../provisioning/roles/unbound/tasks/main.yml)
    writes into unbound on the Pis. Run [dns.yml](../../provisioning/dns.yml)
    after editing it.
11. **`just reset-initial-argocd-password`:** asks for a new admin password,
    then deletes the initial secret. Needs DNS from step 10.

## Sealing keys

* The controller's keys are `kubernetes.io/tls` secrets in `kube-system`
  labelled `sealedsecrets.bitnami.com/sealed-secrets-key`. There are 14.
  Renewal is off (`keyrenewperiod: "0"` in
  [values.yaml](../../apps/sealed-secrets/values.yaml)), so no new ones appear.
* **Backup:** all 14 in one file, `sealed-secrets-keys.json`, attached to the
  "Homelab sealed-secrets keys" entry in the owner's password manager. Never in
  the repo.

### Back up

Only needed if a new key appears, that is, if renewal is turned back on or a
key is added by hand. Check the count first: `kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key`.

```shell
kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o json \
  | jq '{apiVersion:"v1", kind:"List", items:[.items[] | {apiVersion:"v1", kind:"Secret", type, data,
        metadata:{name:.metadata.name, namespace:.metadata.namespace, labels:.metadata.labels}}]}' \
  > sealed-secrets-keys.json
```

The `jq` drops `uid` and `resourceVersion`, which would stop `kubectl apply`
on a new cluster. Check the file works before storing it: seal a test secret
with `kubeseal --controller-name sealed-secrets --controller-namespace kube-system`,
then `kubeseal --recovery-unseal --recovery-private-key sealed-secrets-keys.json`
should print it back. Then delete the local file.

### Restore

On a new cluster, before `just platform` lets Argo CD install the controller:

```shell
kubectl apply -f sealed-secrets-keys.json
```

If the controller is already running, also run
`kubectl -n kube-system rollout restart deploy/sealed-secrets`: it reads keys
only at startup. It seals new secrets with the newest key.

## Kubeconfig

* `platform/.kubeconfig.<pet>` for each [instance](#instances), and
  `platform/.kubeconfig` for the cluster from before them, is the k3s admin config (`/etc/rancher/k3s/k3s.yaml`)
  with `127.0.0.1` replaced by the server IP
  ([download-kubeconfig.yml](../../metal/download-kubeconfig.yml)). It's in
  `.gitignore`.
* It is cluster-admin. A rebuilt cluster makes a new one, and the old file
  gets `Unauthorized`.
* Its client certificate lasts one year. See the certificate quirk below.
* The fetch writes it world-readable even though the playbook asks for
  `600`, so run `chmod 600` on it after fetching.

## Join token

* The k3s token is `k3s_token` in
  [metal/group_vars/all/vault.yml](../../metal/group_vars/all/vault.yml),
  encrypted with Ansible Vault. It uses the same password as `provisioning/`.
  Read it with `ansible-vault view metal/group_vars/all/vault.yml`.
* Ansible writes it as `token:` in `/etc/rancher/k3s/config.yaml` on the
  server (mode `600`, `k3s_server_config_mode`), and as `K3S_TOKEN` in
  `/etc/systemd/system/k3s-agent.service.env` on agents. Agents use it every
  time they start, not only to join. The live cluster's server has it in
  `/etc/systemd/system/k3s.service.env` instead, until the cutover (#27).
* Make a new one with `openssl rand -hex 32`.
* Rotated on 2026-12-08. A backup of `k8s-server` from before then needs the
  old token, `change-me-later`, to start. It's in git history.

### Rotate it

The server's data is encrypted with the token, so do these in order. If you
restart the server with the new token before step 2, it won't start.

1. Make sure the Proxmox backup of `k8s-server` is recent.
2. On the server: `sudo k3s token rotate --token <old> --new-token <new>`.
3. Put the new token in the vault: `ansible-vault edit metal/group_vars/all/vault.yml`.
4. Write it to the nodes. From `metal/`, with the key from
   `tofu output -raw provisioning_key_private` (as `just metal-configure`
   does). Don't run all of `site.yml`: it also upgrades every package.

   ```shell
   ansible k8s_server -i inventory --private-key "$key" -b -m lineinfile \
     -a 'path=/etc/rancher/k3s/config.yaml regexp=^token: line="token: {{ k3s_token }}"'
   ansible k8s_agents -i inventory --private-key "$key" -b -m lineinfile \
     -a 'path=/etc/systemd/system/k3s-agent.service.env regexp=^K3S_TOKEN= line=K3S_TOKEN={{ k3s_token }}'
   ```

5. `sudo systemctl restart k3s` on the server. Wait for `kubectl get nodes`
   to answer. This can take an hour if the datastore needs compacting (see
   [Quirks](#quirks)).
6. `sudo systemctl restart k3s-agent` on each agent, one at a time. Wait for
   it to be `Ready` before the next.
7. Check: rerun step 4 with `--check`. Every host should say `SUCCESS`, not
   `CHANGED`. `site.yml --check` doesn't work: the k3s role fails in check
   mode. The old token should now get a 401:
   `curl -sk -o /dev/null -w '%{http_code}' -u node:<old> https://192.168.1.5:6443/v1-k3s/config`.

## Quirks

* **`metal-fetch-kubeconfig` skips the fetch if the instance's kubeconfig
  works.** It checks `kubectl auth can-i get pods` with that file. To fetch
  again anyway, delete the file first.
* **A template change in a local chart needs a version bump.** The helm
  provider plans no change when only a template in
  [platform/charts/](../../platform/charts/) changes. Bump `version` in its
  `Chart.yaml` with every template change. Value changes are noticed.
* **A copy made before its source stays empty.** reflector fills a copy
  that asks for `default/lan-wildcard-tls` (the `reflects` annotation) when
  the copy changes or reflector starts, not when the source appears later.
  On a new cluster, an app's copy can be created before the certificate is
  issued. Fix: `kubectl -n default rollout restart deploy/reflector`.
* **A push to `main` deploys.** Apps track `HEAD` with auto-sync and prune,
  so deleting a directory under `apps/` deletes the workload.
* **Node labels from platform/ each have their own field manager.** Two
  `kubernetes_labels` on one node with the same manager remove each other's
  labels on apply. Give a new one its own `field_manager`.
* **`letsencrypt-staging` is for debugging issuance.** It has no useful
  rate limits, but browsers and the `argocd` CLI don't trust it. Set
  `cert_issuer` to it only while issuance fails.
* **zwave-js is pinned to the Z-Wave stick's node.** Draining `k8s-agent-1`
  leaves it `Pending`. To move the stick, follow
  [Move the Z-Wave stick](./home-assistant.md#move-the-z-wave-stick-to-another-node).
* **Client certificates expire after a year,** and k3s renews them only
  when it starts: within 120 days of expiry (90 on the live `v1.32.1`). Nothing
  restarted k3s between 2025-10-28 and 2026-10-28, so every client
  certificate expired and the kubeconfig got `Unauthorized`. Apps kept
  serving. The fix is in
  [Kubernetes: kubectl gets Unauthorized](../runbooks/k8s-unauthorized.md).
  The live certificates expire 2027-12-07. On clusters built from `metal/`,
  a weekly timer renews them ([Topology](#topology)).
* **kine's compaction can stop without an error.** k3s keeps its state in
  `/var/lib/rancher/k3s/server/db/state.db`. Healthy, kine compacts every 5
  minutes, logs a `COMPACT` line for each pass (`journalctl -u k3s`), and
  stays about 1,000 revisions behind, which it keeps on purpose. On the live
  cluster it stopped for about 76 days before 2026-12-07: no `COMPACT` lines,
  a lag of 5.6 million revisions, a 15.7 GB file and slow queries. Why it
  stopped is unknown; the journal from then is gone. A restart starts it
  again, but first works through the backlog, which took an hour. `just
  k8s-report` shows the lag.
* **The datastore file doesn't shrink by itself.** Compaction frees pages
  inside `state.db`, and only a `VACUUM` with k3s stopped gives them back.
  It takes under a second, because it copies only the live rows (about
  2,000, 14 MB):
  [Kubernetes: shrink the datastore](../runbooks/k8s-vacuum-datastore.md).
* **The server runs workloads.** That's why it has 4 GB of RAM: with 2 GB,
  k3s ran out of memory on restart.
* **cilium-operator has restarted about 6,500 times,** likely from losing its
  leader lease while the API was slow. It was stable after the restart.
* **Use `kubectl-1.32` against the live cluster.** The devcontainer's
  `kubectl` follows `k3s_version` and is more than one minor version ahead of
  the live cluster's v1.32. The devcontainer also has `kubectl-1.32` for it,
  until the cutover (#27).
* **Harmless warnings:** `InvalidDiskCapacity` and
  `PossibleMemoryBackedVolumesOnDisk` on every node, and image GC on
  `k8s-server` failing to free space. The wildcard certificate and both
  ClusterIssuers are `Ready`.
