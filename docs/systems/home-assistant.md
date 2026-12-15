# Home Assistant and Z-Wave

Reference facts for Home Assistant (HA) and zwave-js-ui on the
[Kubernetes cluster](./kubernetes.md), and how to move the Z-Wave stick.

* **What:** two Argo CD apps in namespace `home-assistant`:
  [apps/home-assistant](../../apps/home-assistant/) (HA plus a cloudflared
  sidecar) and [apps/zwave-js](../../apps/zwave-js/).
* **URLs:**
  * HA on the LAN: <https://homeassistant.proxy2.lan.qidux.com>. Outside the
    LAN, the Cloudflare tunnel serves the external URL.
  * zwave-js-ui: <https://zwave.proxy2.lan.qidux.com>. It has its own login.
    The session secret is generated and kept in the store
    (`.session-secret`), so a new store logs everyone out.
* **Images,** pinned by digest:

  | Container | Image |
  |-----------|-------|
  | HA | `home-assistant:2026.12.1` |
  | cloudflared | `cloudflared:2026.12.0` |
  | zwave-js | `zwave-js-ui:11.27.3` |

  Upgrade zwave-js-ui first: HA's Z-Wave JS integration
  requires a minimum zwave-js-server version, and the HA release notes list
  the zwave-js-ui version that meets it.
* **Pinned node:** `k8s-agent-1`. This is the cluster's only deliberate pin.
  See [Pinning](#pinning).

## Home Assistant

| Piece | Where |
|-------|-------|
| `configuration.yaml` | [In git](../../apps/home-assistant/configuration.yaml), a kustomize ConfigMap mounted over `/config/configuration.yaml`. Its name has a content hash, so a change rolls the pod. |
| Everything else in `/config` | `proxmox` PVC `home-assistant-data` (2 Gi). It holds the `.storage` state, the `home-assistant_v2.db` recorder database (SQLite) and the UI-written `automations.yaml`, `scripts.yaml` and `scenes.yaml`. |
| `/config/backups` | NFS `/mnt/Primary/backups/home-assistant`, which reaches B2 with the rest of `/mnt/Primary`. HA's automatic backups write here. |
| Tunnel token | SealedSecret `cloudflared-token` (`TUNNEL_TOKEN`) |

* **Config split** ([ADR 0005](../decisions/0005-home-assistant-config.md)):
  * In YAML: only `default_config`, the editor includes, the REST `switch`
    and `rest_command`.
  * In the UI: location, units, time zone, currency and the
    internal/external URLs (Settings → System → General and Network), and
    the HTTP settings, including the proxies below.
  * Check YAML changes before pushing with `just ha-check-config`. It runs
    the deployed HA version in a throwaway pod.
* **Network:** pod network, no `hostNetwork`. Integrations that need mDNS or
  multicast discovery (Cast, HomeKit and similar) don't discover devices. None
  are in use.
* **Proxies:** `use_x_forwarded_for` is on, and `trusted_proxies` lists
  `10.0.0.0/8` (Cilium's pod CIDR, where Traefik comes from) and localhost
  (cloudflared). They're stored in `.storage/http` on the config volume, not
  in git, so a fresh config volume rejects proxied requests until they're set
  again. An `untrusted proxy` line in the HA log means that range has
  changed.
* **Tunnel:** cloudflared runs in the HA pod. The tunnel's origin,
  `http://localhost:8123`, is set in the Cloudflare dashboard, not in this
  repo.
* **Z-Wave JS integration** URL: `ws://zwave-js.home-assistant.svc.cluster.local:3000`.
* **mm-controller:** the bedroom mirror `switch` and `rest_command` call
  `http://bedmirror.lan.qidux.com:8080` directly, over plain HTTP. The
  controller runs on the mirror Pi
  ([magic-mirror.yml](../../provisioning/magic-mirror.yml)).

## zwave-js

| Piece | Where |
|-------|-------|
| Store (`/usr/src/app/store`) | `proxmox` PVC `zwave-js-data` (1 Gi). It holds settings, node names and caches. |
| Network security keys | SealedSecret `zwave-js-keys`, as env vars `KEY_S0_Legacy`, `KEY_S2_*` and `KEY_LR_S2_*`. These override the store. |
| The Z-Wave network itself | The stick's own memory (NVM) |

Losing the store costs names and cached interviews, not the network: the keys
are in the SealedSecret and the network is on the stick. Still, copy the store
when moving it.

## USB passthrough

The stick is a Silicon Labs CP2102N (`10c4:ea60`) on the
[Proxmox host](./proxmox.md#hardware).

* **Mapping:** [metal/main.tf](../../metal/main.tf) defines a Proxmox USB
  resource mapping, `zwave-<instance>`, by vendor and product ID, on the
  instance that has the stick. The VM gets it through the `usb` block in
  [metal/vms.tf](../../metal/vms.tf). The cluster from before instances has
  its own mapping, `zwave`, on `k8s-agent-1`, made by its Terraform Cloud
  state.
* **Which VM:** `zwave_agent` in `metal/<instance>.tfvars`: the agent's
  number, or 0 for none. Only the live instance sets it
  ([Instances](./kubernetes.md#instances)).
* **Privileges:** the `terraform@pve` token needs `Mapping.Audit`,
  `Mapping.Modify` and `Mapping.Use` ([metal/README](../../metal/README.md#proxmox-authentication)).
  Passing a raw host ID instead of a mapping needs `root@pam`.
* **Check it on the node:** `just ssh k8s-agent-1`, then
  `ls -l /dev/serial/by-id/`. Look for
  `usb-Silicon_Labs_CP2102N_…-if00-port0`. The name comes from the stick's
  serial number, so it's the same on any VM.
* **One VM at a time:** a VM that isn't managed by Terraform (for example one
  restored from a backup) must not also have the stick. Check with
  `qm config <id> | grep usb`.

## Pinning

* **Label:** `home-network/zwave-stick=true`, set by
  [platform/zwave.tf](../../platform/zwave.tf) on the node metal gives the
  stick (its `zwave_node` output).
* **Pod:** the zwave-js Deployment has a `nodeSelector` on that label.
* **Device:** a `hostPath` volume (`type: CharDevice`) at the stick's
  `/dev/serial/by-id/` path, mounted at `/dev/zwave`, which `settings.json`
  uses. The container runs `privileged`, because the container runtime blocks
  host devices otherwise.

If the stick's node is drained or down, zwave-js stays `Pending`. That is
expected. HA isn't pinned: its volume moves with its pod.

## Move the Z-Wave stick to another node

Use this when retiring or rebuilding the stick's VM, or when another
instance goes live. `NEW` is the new node's name, for example
`otter-agent-2`. Run `kubectl` with the instance's `KUBECONFIG` and
`TF_WORKSPACE`. There is about 15 minutes of Z-Wave downtime. Devices keep
their own state, but HA can't control them.

1. **Stop Argo from undoing the steps.** Otherwise self-heal scales zwave-js
   back up:

   ```sh
   argocd app set zwave-js --sync-policy none
   kubectl -n home-assistant scale deploy/zwave-js --replicas=0
   ```

2. **Move the passthrough and the label.** Set `zwave_agent` in
   `metal/<instance>.tfvars` to `NEW`'s number. Then run
   `just metal-provision` and `just platform`. In the metal plan, only the
   `usb` blocks of the old and new VMs should change. The Proxmox provider
   reboots each VM whose `usb` block changes, although the plan doesn't say
   so, so drain both first (`kubectl drain NEW --ignore-daemonsets --delete-emptydir-data`)
   and uncordon them after. `qm set <id> --delete usb0` by hand doesn't
   reboot.

   **To another instance:** scale zwave-js to 0 on the old instance as in
   step 1, and take the stick off it first: `zwave_agent = 0` and
   `just metal-provision` there. On the cluster from before instances, which
   has no state to apply, remove it by hand:
   `ssh root@pve.lan.qidux.com qm set <id> --delete usb0` for `k8s-agent-1`
   (`just pve-vm k8s-agent-1` shows the ID). Then set `zwave_agent` on the
   new instance and run both recipes there.

3. **Check the device:** `just ssh NEW`, then `ls -l /dev/serial/by-id/`.

4. **Turn Argo back on:**

   ```sh
   kubectl -n argocd patch application zwave-js --type merge \
     -p '{"spec":{"syncPolicy":{"automated":{"prune":true,"selfHeal":true}}}}'
   ```

   Argo then scales zwave-js back to its replica count in git. The
   pod starts on `NEW`, and the CSI plugin moves the store's disk there.

5. **Check:** zwave-js-ui shows the controller and every node, HA's Z-Wave JS
   integration is connected, and toggling a device works. Commit the
   `zwave_agent` change and update the pinned node on this page, the [Kubernetes page](./kubernetes.md) and the
   [Proxmox page](./proxmox.md#guests).

If the store is lost, start zwave-js with an empty one. The keys come from the
SealedSecret, and zwave-js reads the network from the stick. Then rename the
nodes in the UI. It re-interviews them, which can take a while for
battery-powered ones.
