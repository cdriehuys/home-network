# Plex

Reference facts for the Plex VM: what a replacement has to match so the
libraries, hardware transcoding and remote access keep working.

* **VM:** Proxmox VM 101, `Plex`, made by hand in 2023 from the Debian 11.6
  netinst ISO. Now Debian 11.11, kernel 5.10. 4 vCPU, 4 GB RAM, one 32 GB disk
  ([guests](./proxmox.md#guests)).
* **Address:** `plex.lan.qidux.com`, 192.168.1.124, from DHCP. MAC
  `52:D8:0A:D4:00:B0`.
* **Version:** Plex Media Server 1.43.3.10896.
* **Access:** SSH is refused and there is no guest agent. Read the files from the Proxmox host without
  touching the guest. See [How these facts were collected](#how-these-facts-were-collected).

## Media

| What | Value |
|------|-------|
| Share | `freenas.lan.qidux.com:/mnt/Primary/Media` ([TrueNAS](./truenas.md)) |
| Mount point | `/nfs/media` |
| Mounted by | `/etc/fstab`. No hand-written systemd unit. `x-systemd.automount` makes systemd mount it on first access. |
| Options | `auto,nofail,noatime,nolock,intr,tcp,actimeo=1800,x-systemd.automount` |

The fstab line:

```text
freenas.lan.qidux.com:/mnt/Primary/Media	/nfs/media	nfs	auto,nofail,noatime,nolock,intr,tcp,actimeo=1800,x-systemd.automount	0	0
```

### Libraries

The share has a `media/` folder inside it, so the paths have `media` twice.
**A new VM must mount the share at `/nfs/media`**, or the libraries break.

| Library | Type | Path in Plex | Path on the NAS |
|---------|------|--------------|-----------------|
| Movies | movie | `/nfs/media/media/Movies` | `/mnt/Primary/Media/media/Movies` |
| TV Shows | show | `/nfs/media/media/TV` | `/mnt/Primary/Media/media/TV` |

### NFS allowlist

The share allows any host (`hosts=any`), read-write, `maproot=root`, no
`mapall` (`just nas-shares`). The NFSv4 ACL on `media/` gives `everyone@`
read and write, so Plex reads it as its own user (`plex`, uid 998) with no
uid mapping. A new VM needs no change on the NAS, and OpenTofu doesn't need to pin the MAC for
NFS.

## Install

| What | Value |
|------|-------|
| Plex source | apt repo, `/etc/apt/sources.list.d/plex.list`: `deb [signed-by=/usr/share/keyrings/plexmediaserver.v2.gpg] https://repo.plex.tv/deb/ public main` |
| Plex user | `plex` (uid/gid 998), home `/var/lib/plexmediaserver`, in groups `video` and `render` |
| NVIDIA driver | Debian's `nvidia-driver` 470.256.02, from `non-free`, built with `nvidia-kernel-dkms` |
| Other NVIDIA packages | `libnvidia-encode1` and `libcuda1` (470.256.02, used for transcoding), `nvidia-smi`, `firmware-misc-nonfree` |

`/var/log/nvidia-installer.log` (2023) and `nvidia-uninstall.log` (2024) are left over from NVIDIA's
`.run` installer. Nothing from it is installed now.

## Hardware transcoding

On. The NVIDIA GTX 980 Ti is passed through from the host
([Proxmox hardware](./proxmox.md#hardware)) as `hostpci1: 0000:01:00,pcie=1` on
machine type `q35`.

| Plex setting | Value | Meaning |
|--------------|-------|---------|
| `HardwareAcceleratedCodecs` | `1` | Use hardware acceleration when available |
| `HardwareAcceleratedEncoders` | `1` | Use hardware-accelerated video encoding |
| `HardwareDevicePath` | `10de:17c8:1458:36b6@0000:02:00.0` | The GPU, pinned by its PCI address **in the guest** |
| `TranscoderHEVCEncoding` | `0` | HEVC encoding off |
| `TranscoderToneMapping` | `1` | HDR tone mapping on |

If the GPU gets a different guest PCI address in a new VM, the pinned device
no longer matches. Set the transcoder device again in Settings → Transcoder after the move.

## Data

Config and the database live in
`/var/lib/plexmediaserver/Library/Application Support/Plex Media Server/`.
On 2026-12-15 the directory held 3.3 GiB, **3.3 GiB without `Cache/`**
(apparent file sizes):

| Folder | Size | Files |
|--------|------|-------|
| `Metadata/` | 1.70 GiB | 3,106 |
| `Plug-in Support/` (the database and its backups) | 0.75 GiB | 87 |
| `Media/` | 0.67 GiB | 12,600 |
| `Scanners/`, `Logs/`, `Codecs/` | 0.24 GiB | 164 |
| `Cache/` | 0.05 GiB | 770 |

Plex's scheduled tasks run 02:00–05:00 and back up the database into
`Plug-in Support/Databases/`, on the same disk. The VM's root filesystem uses
10.2 GiB of 31 GiB. Its nightly Proxmox backup is about 27 GB compressed,
much more than is in use. The disk doesn't have `discard` set, so the thin
volume still holds blocks that were deleted inside the guest.

## Network settings

| Setting | Value |
|---------|-------|
| `allowedNetworks` | `192.168.1.1/24`. Clients on the LAN reach the API without signing in. |
| Remote access | Published to plex.tv, manual port mapping, public port 32399 |
| DLNA | Off |

The port forward to 32399 points at the VM's IP. TODO: check whether the
router reserves 192.168.1.124 for this MAC, and whether a new VM needs the
forward or the reservation changed.

## How these facts were collected

None of this changes the VM:

* **Plex settings and libraries:** `GET http://plex.lan.qidux.com:32400/:/prefs`
  and `/library/sections`, from the LAN.
* **Files:** from the Proxmox host, with `debugfs`, which opens the disk
  read-only unless given `-w`. The root partition starts at 1 MiB:

  ```sh
  debugfs -R 'cat /etc/fstab' '/dev/pve/vm-101-disk-0?offset=1048576'
  ```

  The guest is running, so recent writes may not be on disk yet. That doesn't matter for config files.
