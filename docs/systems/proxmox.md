# Proxmox

Reference facts for the Proxmox host, and what has to exist before the code in
[`metal/`](../../metal/) can take over. Commands live in the READMEs next to the
code; this page links to them.

* **Host:** `pve.lan.qidux.com` (192.168.1.63, static), node name `pve`
* **OS:** Proxmox VE 8.3 (kernel 6.8)
* **UI/API:** <https://pve.lan.qidux.com:8006>. SSH as `root`.
* **Diagnostics:** `just pve-report` collects everything on this page in one
  read-only run ([script](../../scripts/proxmox-host-report.sh)). The output
  has serials and MACs, so don't commit it. `just pve-vm <name>` shows one
  VM's or template's ID, tags and disks.
* **Physical:** Sliger case in the office. It is the only Proxmox node: no
  cluster, no HA.

## Hardware

| Part | What | Notes |
|------|------|-------|
| Board | Gigabyte Z170XP-SLI | 4 DDR4 slots, 64 GB max |
| CPU | Intel i7-6700K, 4 cores / 8 threads | VT-x, VT-d, AES-NI, SSE4.2 (needed for the `x86-64-v2-AES` CPU type) |
| RAM | 32 GB: 2 × 16 GB DDR4-3600, in `ChannelA-DIMM1` and `ChannelB-DIMM1` | Two slots free. Nearly all allocated, see [capacity](#capacity). |
| Disk | One Samsung 970 EVO 500 GB NVMe | Holds the OS and every guest disk. **No redundancy.** |
| NIC | Onboard Intel (`enp0s31f6`) | Only bridge port of `vmbr0` |
| GPU | Intel HD 530 (onboard) | Used by the host console |
| GPU | NVIDIA GTX 980 Ti (`01:00`) | Passed through to the Plex VM |
| USB | Silicon Labs CP210x (`10c4:ea60`), the Z-Wave stick | Resource mapping `zwave`, passed through to `k8s-agent-1` by Terraform ([how](./home-assistant.md#usb-passthrough)) |

## Requirements for a rebuild

The code assumes all of these. Changing one means changing the linked code.

| Requirement | Assumed by |
|-------------|------------|
| Node name `pve`, DNS name `pve.lan.qidux.com`, API on port 8006 | [metal/main.tf](../../metal/main.tf), [vms.tf](../../metal/vms.tf), Packer [variables](../../metal/packer/debian.variables.pkr.hcl) |
| A TLS certificate that clients trust. Packer and Terraform verify it. | Packer [source](../../metal/packer/debian.source.pkr.hcl) (`insecure_skip_tls_verify = false`) |
| Storage IDs `local` (ISOs, CT templates) and `local-lvm` (guest disks). The installer creates both on an ext4/LVM install. A ZFS install names it `local-zfs` instead. | Packer source |
| Bridge `vmbr0` on 192.168.1.0/24, gateway 192.168.1.1 | vms.tf, Packer source |
| The router's DHCP range is .32–.250. Below it, two IP blocks for [cluster instances](./kubernetes.md#instances), kept free: A (.16–.23) and B (.24–.31). .63 for the host, which is inside the DHCP range (#61). The cluster from before instances uses .5–.8 until it's replaced (#27). Static elsewhere: .1 (router), .2 and .3 (DNS Pis). | [metal/vars.tf](../../metal/vars.tf) (`first_ip`'s validation), [scripts/new-instance.py](../../scripts/new-instance.py), `metal/<instance>.tfvars` |
| CPU supports `x86-64-v2-AES` | vms.tf, Packer source |
| Root SSH from the workstation, key in the SSH agent | [metal/main.tf](../../metal/main.tf) (provider `ssh` block) |
| `terraform@pve` user, `Terraform` role (including `Mapping.*` for the Z-Wave stick, and `Realm.AllocateUser` and `Permissions.Modify` for the CSI user) and API token | [metal/README.md](../../metal/README.md#proxmox-authentication) |
| `kubernetes-csi-<instance>@pve` user, `CSI-<instance>` role and token `csi-<instance>`, one set per cluster instance. OpenTofu makes them; nothing to do by hand. | [metal/csi.tf](../../metal/csi.tf), read by [platform/storage.tf](../../platform/storage.tf) |
| The build VM can reach the workstation on TCP 8100 (Packer's HTTP server serves the preseed) | Packer source, [packer README](../../metal/packer/README.md#packer-http-server-connection) |
| B2 bucket `cdriehuys-homelab-tofu-state`, with its key and the state passphrase in `.env` ([Backblaze B2](./backblaze-b2.md#opentofu-state-bucket)). `metal/` state holds the VM provisioning key. The current production cluster's state is in Terraform Cloud org `cdriehuys-lan` (workspace tagged `homelab`), and stays there until that cluster is replaced ([ADR 0011](../decisions/0011-replace-dont-migrate-cluster.md)). | [metal/main.tf](../../metal/main.tf) (`backend "s3"`) |
| The template named by `vm_template` exists before `tofu apply` | [metal/vars.tf](../../metal/vars.tf), `metal/<instance>.tfvars`. vms.tf fails with a message listing the templates that exist. |

## Bootstrap from bare metal

The order to rebuild the host after a disk failure. Steps 1–8 are manual;
step 9 is where the code takes over.

1. **BIOS:** enable VT-x and VT-d. TODO: record any other settings (boot
   order, power-on after power loss, CSM vs UEFI).
2. **Install PVE** on the NVMe with ext4 (LVM-thin), hostname
   `pve.lan.qidux.com`, IP 192.168.1.63/24, gateway 192.168.1.1. The installer
   creates `vmbr0`, `local` and `local-lvm`.
3. **Network:** keep 192.168.1.16–.31 (both IP blocks) and the host's IP out of the DHCP range, and make
   `pve.lan.qidux.com` resolve to .63.
4. **TLS:** Datacenter → ACME. Add a Let's Encrypt account
   (`default-production`) and a Cloudflare DNS plugin with an API token, then
   add domain `pve.lan.qidux.com` to the node and order the certificate. It
   renews itself.
5. **GPU passthrough for Plex:** copy the kernel command line below into
   `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub`, add `vfio`,
   `vfio_iommu_type1` and `vfio_pci` to `/etc/modules`, then run
   `update-grub` and reboot.

   ```text
   quiet intel_iommu=on pcie_acs_override=downstream,multifunction video=efifb:off video=vesa:off vfio-pci.ids=10de:17c8,10de:0fb0 vfio_iommu_type1.allow_unsafe_interrupts=1 kvm.ignore_msrs=1 modprobe.blacklist=radeon,nouveau,nvidia,nvidiafb,nvidia-gpu
   ```

6. **Backups:** add NFS storage `nas` (`freenas.lan.qidux.com:/mnt/Primary/backups/proxmox`),
   then the backup job described in [Backups](#backups). Restore guests from
   it now if this is a rebuild.
7. **SSH:** add the workstation's public key to `/root/.ssh/authorized_keys`.
8. **API users:**
   * `terraform@pve` and its token: [metal/README.md](../../metal/README.md#proxmox-authentication)
     (#2 will automate this). The token goes in `.env` as
     `TF_VAR_proxmox_api_token`. OpenTofu and Packer both use it.
9. **Hand off to code:** build a template
    ([runbook](../runbooks/proxmox-build-vm-template.md)), then follow the
    [Kubernetes bootstrap](./kubernetes.md#bootstrap-from-zero).

## Storage

| ID | Type | Holds | Size |
|----|------|-------|------|
| `local` | dir, `/var/lib/vz` on the 96 GB root LV | ISOs, CT templates | 10% used |
| `local-lvm` | LVM-thin pool `pve/data` | All guest disks, and k8s volumes (`vm-9999-pvc-*`, [Proxmox CSI](./kubernetes.md#proxmox-csi)) | 338 GB, 59% used |
| `nas` | NFS, `freenas.lan.qidux.com:/mnt/Primary/backups/proxmox` | Backups | Pool `Primary`, see [TrueNAS](./truenas.md) |

The `pve` volume group has 16 GB unallocated. Swap is an 8 GB LV.

## Guests

| ID | Name | Kind | vCPU | RAM | Disk | Made by | Notes |
|----|------|------|------|-----|------|---------|-------|
| 107 | `debian-13.8.0-amd64-netinst-2026-12-12T18-27-23` | VM template | 2 | 2 GB | 10 GB | Packer | The `vm_template` default, which `just new-instance` writes into new instances. |
| 100, 104–106, 112 | `debian-12.7.0-…`, `debian-13.8.0-…` | VM template | 2 | 2 GB | 10 GB | Packer | No instance names them; 112 is what the live k3s VMs were cloned from. Deleting unused templates is #56. |
| 101 | Plex | VM | 4 | 4 GB | 32 GB | Hand (2023, Debian 11 ISO) | GTX 980 Ti passthrough. Ansible adoption is #1. |
| 113 | k8s-agent-1 | VM | 2 | 4 GB | 30 GB | Terraform | .6. Z-Wave stick passthrough, through the `zwave` mapping made by its Terraform Cloud state. |
| 114 | k8s-server | VM | 2 | 4 GB | 40 GB | Terraform | .5. Needs 4 GB ([why](./kubernetes.md#quirks)). |
| 115 | k8s-agent-3 | VM | 2 | 4 GB | 30 GB | Terraform | .8 |
| 116 | k8s-agent-2 | VM | 2 | 4 GB | 30 GB | Terraform | .7 |

All guests start on boot. `nas` also holds backups, from 2026-12-08, of IDs
102–111, guests that don't exist on the host. The backup job doesn't prune
them; delete them by hand when they aren't wanted.

### Capacity

| | vCPU | RAM | Disk (provisioned) |
|---|---|---|---|
| Host | 8 threads | 32 GB | 338 GB thin pool |
| Allocated now (2026-12-08) | 12 | 20 GB | 182 GB, 37% of the pool used |
| One more k3s cluster (#19) | +8 | +14 GB | +130 GB |

**RAM is the limit.** On 2026-12-08 the host had 11 GB available and 2.3 GB
of swap in use. With the green cluster added, 34 GB is allocated on a 32 GB host (Plex
included). Both clusters can run side by side only briefly, until the cutover
deletes the old one (#27).
If more room is needed later, the board has 4 DDR4 slots. vCPU overcommit is
fine at this load.

## How VMs are built

1. [Packer](../../metal/packer/README.md) boots the Debian 13 netinst ISO on
   the host, serves [preseed.cfg](../../metal/packer/http/preseed.cfg) from the
   workstation, runs the [Ansible baseline](../../metal/packer/ansible/debian_config.yml),
   adds its cloud-init settings to `/etc/cloud/cloud.cfg.d/`, and saves a
   template tagged `debian_13;template`.
2. OpenTofu ([metal/vms.tf](../../metal/vms.tf)) clones the template named
   by `vm_template` (default in [metal/vars.tf](../../metal/vars.tf),
   per instance in `metal/<instance>.tfvars`). Existing VMs ignore a change
   to `vm_template`: it reaches only new VMs and ones replaced on purpose.
   Cloud-init sets the static IP and creates the `provisioning` user with a
   key that OpenTofu generates. A clone keeps the template's disk settings,
   so vms.tf declares the same values (`iothread` on, `replicate` off).
   Change them in both places together.
3. [Ansible](../../metal/site.yml) waits for SSH, then installs k3s. The
   inventory comes from Terraform's `vms` output
   ([inventory script](../../metal/inventory)).

Run it with `just create-vm-template`, set `vm_template` to the new
template's name, then `just metal`. To move existing
agents to a new template, set `vm_template` to its name, then replace them
one at a time ([Kubernetes: replace an agent](../runbooks/k8s-replace-agent.md)).
Keep a template on the host while any instance names it: the plan fails
without it.

## Backups

* **Job:** every guest, nightly at 02:14, snapshot mode, zstd, to storage
  `nas`. Keeps 7 daily and 3 monthly. Email to `root@pam` on every run.
* **Runtime:** about 17 minutes. The last 10 runs (2026-11-28 to 2026-12-07)
  all finished OK.
* **Off-site:** the NAS copies `/mnt/Primary/backups/proxmox` to Backblaze B2
  with its other backups ([TrueNAS](./truenas.md#pool-primary)).
* **Restores:** one app volume was restored on 2026-12-10
  ([runbook](../runbooks/k8s-restore-volume-from-backup.md)). Restoring a
  k8s node's archive (11 GB, about 37 GB of disks) to a spare VM ID took 2
  minutes.

## Quirks

* **One disk.** If the NVMe fails, everything on the host is gone. Recovery is
  [Bootstrap from bare metal](#bootstrap-from-bare-metal) plus restores from
  `nas`.
* **Ballooning does nothing.** vms.tf sets `floating` equal to `dedicated`, so
  the balloon minimum is the full amount and the host never reclaims memory.
* **Packer's HTTP server:** the build VM must reach port 8100 on the
  machine running Packer. The devcontainer runs on the host network
  (`--network=host` in [devcontainer.json](../../.devcontainer/devcontainer.json))
  for this; another container would need the port published.
* **`pcie_acs_override` and `allow_unsafe_interrupts`** in the kernel command
  line weaken isolation between PCI devices. They're there for the GPU
  passthrough.
* **`vfio_virqfd` in `/etc/modules`** no longer exists in kernel 6.8 (it was
  merged into `vfio`). Harmless; leave it out on a rebuild.
* **Self-signed `pve-ssl.pem`** has CN `pve.qidux.com`, an older hostname.
  Only the ACME certificate (`pveproxy-ssl.pem`) is served.
* **PVE 8 is the old release.** PVE 9 is current. TODO: check the PVE 8 end of
  life date and plan the upgrade.
