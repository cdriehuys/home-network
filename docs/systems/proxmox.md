# Proxmox

Reference facts for the Proxmox host, and what has to exist before the code in
[`metal/`](../../metal/) can take over. Commands live in the READMEs next to the
code; this page links to them.

* **Host:** `pve.lan.qidux.com` (192.168.1.63, static), node name `pve`
* **OS:** Proxmox VE 8.3 (kernel 6.8), upgraded in place from PVE 7
* **UI/API:** <https://pve.lan.qidux.com:8006>. SSH as `root`.
* **Diagnostics:** `just pve-report` collects everything on this page in one
  read-only run ([script](../../scripts/proxmox-host-report.sh)). The output
  has serials and MACs, so don't commit it.
* **Physical:** Sliger case in the office. It is the only Proxmox node: no
  cluster, no HA.

## Hardware

| Part | What | Notes |
|------|------|-------|
| Board | Gigabyte Z170XP-SLI | 4 DDR4 slots |
| CPU | Intel i7-6700K, 4 cores / 8 threads | VT-x, VT-d, AES-NI, SSE4.2 (needed for the `x86-64-v2-AES` CPU type) |
| RAM | 32 GB | Nearly all allocated, see [capacity](#capacity) |
| Disk | One Samsung 970 EVO 500 GB NVMe | Holds the OS and every guest disk. **No redundancy.** |
| NIC | Onboard Intel (`enp0s31f6`) | Only bridge port of `vmbr0` |
| GPU | Intel HD 530 (onboard) | Used by the host console |
| GPU | NVIDIA GTX 980 Ti (`01:00`) | Passed through to the Plex VM |
| USB | Silicon Labs CP210x (`10c4:ea60`), the Z-Wave stick | Resource mapping `zwave`, passed through to `k8s-agent-1` by Terraform ([how](./home-assistant.md#usb-passthrough)) |

## Requirements for a rebuild

The code assumes all of these. Changing one means changing the linked code.

| Requirement | Assumed by |
|-------------|------------|
| Node name `pve`, DNS name `pve.lan.qidux.com`, API on port 8006 | [metal/main.tf](../../metal/main.tf), [debian-vm/vm.tf](../../metal/modules/debian-vm/vm.tf), Packer [variables](../../metal/packer/debian-12-bookworm.variables.pkr.hcl), [provisioning/vault.yml](../../provisioning/vault.yml) |
| A TLS certificate that clients trust. Packer and Terraform verify it. | Packer [source](../../metal/packer/debian-12-bookworm.source.pkr.hcl) (`insecure_skip_tls_verify = false`) |
| Storage IDs `local` (ISOs, CT templates) and `local-lvm` (guest disks). The installer creates both on an ext4/LVM install. A ZFS install names it `local-zfs` instead. | Packer source, [lxc.yml](../../provisioning/roles/proxmox-instance/tasks/lxc.yml) |
| Bridge `vmbr0` on 192.168.1.0/24, gateway 192.168.1.1 | vm.tf, Packer source, lxc.yml |
| 192.168.1.5–.8 free and outside the DHCP range (k3s VMs). .63 for the host. | [metal/main.tf](../../metal/main.tf) (`cidrhost`) |
| CPU supports `x86-64-v2-AES` | vm.tf, Packer source |
| Root SSH from the workstation, key in the SSH agent | [metal/main.tf](../../metal/main.tf) (provider `ssh` block) |
| `terraform@pve` user, `Terraform` role (including `Mapping.*` for the Z-Wave stick) and API token | [metal/README.md](../../metal/README.md#proxmox-authentication) |
| A user and password Packer can log in with | [metal/packer/README.md](../../metal/packer/README.md#configuration) |
| The build VM can reach the workstation on TCP 8100 (Packer's HTTP server serves the preseed) | Packer source, [packer README](../../metal/packer/README.md#packer-http-server-connection) |
| Terraform Cloud org `cdriehuys-lan`, workspace tagged `homelab`. Its state holds the VM provisioning key. | [metal/main.tf](../../metal/main.tf) |
| At least one template tagged `debian_12;template` before `terraform apply` | vm.tf (fails with an index error otherwise, #24) |
| CT template `local:vztmpl/debian-11-with-ssh_11.6-1_amd64.tar.zst`, made by hand | [provisioning/vault.yml](../../provisioning/vault.yml) and the other LXC playbooks |
| `ansible@pve` user with a password in Ansible Vault (`proxmox_user`, `proxmox_password`) | [proxmox-instance role](../../provisioning/roles/proxmox-instance/tasks/main.yml) |

## Bootstrap from bare metal

The order to rebuild the host after a disk failure. Steps 1–9 are manual;
step 10 is where the code takes over.

1. **BIOS:** enable VT-x and VT-d. TODO: record any other settings (boot
   order, power-on after power loss, CSM vs UEFI).
2. **Install PVE** on the NVMe with ext4 (LVM-thin), hostname
   `pve.lan.qidux.com`, IP 192.168.1.63/24, gateway 192.168.1.1. The installer
   creates `vmbr0`, `local` and `local-lvm`.
3. **Network:** keep 192.168.1.5–.8 and .63 out of the DHCP range, and make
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
     (#2 will automate this). The token goes in `metal/local.auto.tfvars`.
   * `ansible@pve` with a password that matches Ansible Vault. TODO: record its
     role. It has no ACL today (see [Quirks](#quirks)).
   * Packer credentials go in `metal/packer/local.auto.pkrvars.hcl`.
9. **CT template:** upload `debian-11-with-ssh_11.6-1_amd64.tar.zst` to
   `local`. TODO: record how it was made (probably `debian-11-standard` with
   `openssh-server` and root login allowed). Only the Nomad/Consul/Vault LXCs
   use it, and they are being retired (#28).
10. **Hand off to code:** `just create-vm-template`, then follow the
    [Kubernetes bootstrap](./kubernetes.md#bootstrap-from-zero).

## Storage

| ID | Type | Holds | Size |
|----|------|-------|------|
| `local` | dir, `/var/lib/vz` on the 96 GB root LV | ISOs, CT templates | 10% used |
| `local-lvm` | LVM-thin pool `pve/data` | All guest disks | 338 GB, 59% used |
| `nas` | NFS, `freenas.lan.qidux.com:/mnt/Primary/backups/proxmox` | Backups | Pool `Primary`, see [TrueNAS](./truenas.md) |

The `pve` volume group has 16 GB unallocated. Swap is an 8 GB LV.

## Guests

| ID | Name | Kind | vCPU | RAM | Disk | Made by | Notes |
|----|------|------|------|-----|------|---------|-------|
| 100, 112 | `debian-12.7.0-…-2025-10-28T…` | VM template | 2 | 2 GB | 10 GB | Packer | Terraform clones the newest by name (112). 100 is stale. |
| 101 | Plex | VM | 4 | 4 GB | 32 GB | Hand (2023, Debian 11 ISO) | GTX 980 Ti passthrough. Ansible adoption is #1. |
| 102–104 | consul1–3 | LXC | 1 | 512 MB | 8 GB | [Ansible](../../provisioning/consul.yml) | [Consul](./nomad.md). Retiring (#28) |
| 105–107 | nomad1–3 | LXC | 1 | 512 MB | 8 GB | [Ansible](../../provisioning/nomad.yml) | [Nomad](./nomad.md). Retiring (#28) |
| 108 | nomad-compute-2 | VM | 2 | 4 GB | 32 GB | Hand (2023) | [Nomad](./nomad.md) client. Retiring (#28). Also runs jobs not in this repo. |
| 109 | nomad-compute-1 | VM | 2 | 4 GB | 32 GB | Hand (2023) | [Nomad](./nomad.md) client. Retiring (#28). Also runs jobs not in this repo. The Z-Wave stick moved to 113 in #32. |
| 110–111 | vault1–2 | LXC | 1 | 512 MB | 8 GB | [Ansible](../../provisioning/vault.yml) | [Vault](./nomad.md#vault). Retiring (#28) |
| 113 | k8s-agent-1 | VM | 2 | 4 GB | 30 GB | Terraform | .6. Z-Wave stick passthrough (`zwave_vm` in [metal/vars.tf](../../metal/vars.tf)). |
| 114 | k8s-server | VM | 2 | 4 GB | 40 GB | Terraform | .5. Was 2 GB until 2026-12-07 ([why](./kubernetes.md#quirks)). |
| 115 | k8s-agent-3 | VM | 2 | 4 GB | 30 GB | Terraform | .8 |
| 116 | k8s-agent-2 | VM | 2 | 4 GB | 30 GB | Terraform | .7 |

All guests start on boot. The LXCs are unprivileged with nesting on.

### Capacity

| | vCPU | RAM | Disk (provisioned) |
|---|---|---|---|
| Host | 8 threads | 32 GB | 338 GB thin pool |
| Allocated now | 24 | 32 GB (+4 GB LXC swap) | 310 GB |
| One more k3s cluster (#19) | +8 | +16 GB | +130 GB |

**RAM is the limit.** On 2026-12-07 the host was using 5 GB of swap, so it
can't hold a second cluster as well. Nomad is retired first (#28), which frees
12 GB (the nomad-compute VMs plus the LXCs), and the green cluster is built
after that ([ADR 0004](../decisions/0004-retire-nomad-before-green-cluster.md)).
If more room is needed later, the board has 4 DDR4 slots. vCPU overcommit is
fine at this load.

## How VMs are built

1. [Packer](../../metal/packer/README.md) boots the Debian 12 netinst ISO on
   the host, serves [preseed.cfg](../../metal/packer/http/preseed.cfg) from the
   workstation, runs the [Ansible baseline](../../metal/packer/ansible/debian_config.yml),
   copies the cloud-init config, and saves a template tagged
   `debian_12;template`.
2. [Terraform](../../metal/main.tf) clones the newest template through the
   [`debian-vm` module](../../metal/modules/debian-vm/vm.tf). Cloud-init sets
   the static IP and creates the `provisioning` user with a key that Terraform
   generates.
3. [Ansible](../../metal/site.yml) installs k3s. The inventory comes from
   Terraform's `vms` output ([inventory script](../../metal/inventory)).

Run it with `just create-vm-template`, then `just metal`.

## Backups

* **Job:** every guest, nightly at 02:14, snapshot mode, zstd, to storage
  `nas`. Keeps 7 daily and 3 monthly. Email to `root@pam` on every run.
* **Runtime:** about 17 minutes. The last 10 runs (2026-11-28 to 2026-12-07)
  all finished OK.
* **Off-site:** the NAS copies `/mnt/Primary/backups/proxmox` to Backblaze B2
  with its other backups ([TrueNAS](./truenas.md#pool-primary)).
* **Restores:** never tested. #17 tests one.

## Quirks

* **One disk.** If the NVMe fails, everything on the host is gone. Recovery is
  [Bootstrap from bare metal](#bootstrap-from-bare-metal) plus restores from
  `nas`.
* **Ballooning does nothing.** vm.tf sets `floating` equal to `dedicated`, so
  the balloon minimum is the full amount and the host never reclaims memory.
* **No template means an index error** in vm.tf instead of a clear message
  (#24).
* **Packer from the devcontainer:** the build VM must reach port 8100 on the
  machine running Packer. Inside a container this needs a published port.
* **`ansible@pve` has no ACL** and isn't in the `admin` group, so the LXC
  playbooks probably fail on permissions. Untested.
* **`pcie_acs_override` and `allow_unsafe_interrupts`** in the kernel command
  line weaken isolation between PCI devices. They're there for the GPU
  passthrough.
* **`vfio_virqfd` in `/etc/modules`** no longer exists in kernel 6.8 (it was
  merged into `vfio`). Harmless; leave it out on a rebuild.
* **Self-signed `pve-ssl.pem`** has CN `pve.qidux.com`, an older hostname.
  Only the ACME certificate (`pveproxy-ssl.pem`) is served.
* **PVE 8 is the old release.** PVE 9 is current. TODO: check the PVE 8 end of
  life date and plan the upgrade.
* The LXC playbooks set a throwaway root password (`abcde`). It's only used to
  bootstrap the `ansible` user, and SSH password login is then turned off.
