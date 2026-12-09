# Home Assistant and Z-Wave

Reference facts for Home Assistant (HA) and zwave-js-ui on the
[Kubernetes cluster](./kubernetes.md), and how to move the Z-Wave stick. They
moved from Nomad in #32.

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

  Upgraded in #44. Upgrade zwave-js-ui first: HA's Z-Wave JS integration
  requires a minimum zwave-js-server version, and the HA release notes list
  the zwave-js-ui version that meets it.
* **Pinned node:** `k8s-agent-1`. This is the cluster's only deliberate pin.
  See [Pinning](#pinning).

## Home Assistant

| Piece | Where |
|-------|-------|
| `configuration.yaml` | [In git](../../apps/home-assistant/configuration.yaml), a kustomize ConfigMap mounted over `/config/configuration.yaml`. Its name has a content hash, so a change rolls the pod. |
| Everything else in `/config` | `local-path` PVC `home-assistant-config` (2 Gi). It's on `k8s-agent-1`, the node of its first pod. It holds the `.storage` state, the `home-assistant_v2.db` recorder database (SQLite) and the UI-written `automations.yaml`, `scripts.yaml` and `scenes.yaml`. |
| `/config/backups` | NFS `/mnt/Primary/backups/home-assistant`, which reaches B2 with the rest of `/mnt/Primary`. HA's automatic backups write here. |
| Tunnel token | SealedSecret `cloudflared-token` (`TUNNEL_TOKEN`) |

* **Config split** ([ADR 0005](../decisions/0005-home-assistant-config.md)):
  * In YAML: only `default_config`, the editor includes, the REST `switch`
    and `rest_command`.
  * In the UI: location, units, time zone, currency and the
    internal/external URLs (Settings → System → General and Network), and
    the HTTP settings, including the proxies below. HA moved `http` out of
    YAML on its first start on 2026.12 (#44).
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
| Store (`/usr/src/app/store`) | `local-path` PVC `zwave-js-store` (1 Gi) on the stick's node. It holds settings, node names and caches. |
| Network security keys | SealedSecret `zwave-js-keys`, as env vars `KEY_S0_Legacy`, `KEY_S2_*` and `KEY_LR_S2_*`. These override the store. |
| The Z-Wave network itself | The stick's own memory (NVM) |

Losing the store costs names and cached interviews, not the network: the keys
are in the SealedSecret and the network is on the stick. Still, copy the store
when moving it.

## USB passthrough

The stick is a Silicon Labs CP2102N (`10c4:ea60`) on the
[Proxmox host](./proxmox.md#hardware).

* **Mapping:** [metal/main.tf](../../metal/main.tf) defines a Proxmox USB
  resource mapping, `zwave`, by vendor and product ID. The VM gets it through
  the `usb_mappings` input of the
  [`debian-vm` module](../../metal/modules/debian-vm/vm.tf).
* **Which VM:** `zwave_vm` in [metal/vars.tf](../../metal/vars.tf). Only that
  VM gets the mapping.
* **Privileges:** the `terraform@pve` token needs `Mapping.Audit`,
  `Mapping.Modify` and `Mapping.Use` ([metal/README](../../metal/README.md#proxmox-authentication)).
  Passing a raw host ID instead of a mapping needs `root@pam`.
* **Check it on the node:** `just ssh k8s-agent-1`, then
  `ls -l /dev/serial/by-id/`. Look for
  `usb-Silicon_Labs_CP2102N_…-if00-port0`. The name comes from the stick's
  serial number, so it's the same on any VM.
* **One VM at a time:** a VM that isn't managed by Terraform (for example a
  rebuilt VM 109) must not also have the stick. Check with
  `qm config <id> | grep usb`.

## Pinning

* **Label:** `home-network/zwave-stick=true`, set on node `zwave_node` by
  [platform/zwave.tf](../../platform/zwave.tf).
* **Pod:** the zwave-js Deployment has a `nodeSelector` on that label.
* **Device:** a `hostPath` volume (`type: CharDevice`) at the stick's
  `/dev/serial/by-id/` path, mounted at `/dev/zwave`, which `settings.json`
  uses. The container runs `privileged`, because the container runtime blocks
  host devices otherwise.

If the stick's node is drained or down, zwave-js stays `Pending`. That is
expected. HA itself isn't pinned by a selector, but its `local-path` volume
keeps it on `k8s-agent-1` until #18 moves the volume to CSI.

## Move the Z-Wave stick to another node

Use this when retiring or rebuilding the stick's VM, or at the green-cluster
cutover. `NEW` is the new node's name, for example `k8s-agent-2`. Run
`kubectl` with `KUBECONFIG=platform/.kubeconfig`. There is about 15 minutes
of Z-Wave downtime. Devices keep their own state, but HA can't control them.

1. **Stop Argo from undoing the steps.** Otherwise self-heal scales zwave-js
   back up and recreates its volume:

   ```sh
   argocd app set zwave-js --sync-policy none
   kubectl -n home-assistant scale deploy/zwave-js --replicas=0
   ```

2. **Copy the store off the old node.** Skip this once #18 has moved the
   store to a CSI volume: then the volume follows the pod. The PV's node
   affinity puts this pod on the old node:

   ```sh
   kubectl -n home-assistant run store-copy --restart=Never --image=busybox \
     --overrides='{"spec":{"volumes":[{"name":"s","persistentVolumeClaim":{"claimName":"zwave-js-store"}}],"containers":[{"name":"store-copy","image":"busybox","command":["sleep","3600"],"volumeMounts":[{"name":"s","mountPath":"/store"}]}]}}'
   kubectl -n home-assistant wait --for=condition=Ready pod/store-copy
   kubectl -n home-assistant exec store-copy -- tar -C /store -cf - . > zwave-store.tar
   kubectl -n home-assistant delete pod store-copy
   ```

   The tar file has the network keys in it. Keep it out of the repo, and
   delete it at the end.

3. **Move the passthrough and the label.** Set `zwave_vm` in
   [metal/vars.tf](../../metal/vars.tf) and `zwave_node` in
   [platform/zwave.tf](../../platform/zwave.tf) to `NEW`. Then run
   `just metal-provision` and `just platform`. In the metal plan, only the
   `usb` blocks of the old and new VMs should change. If the plan says either
   VM will reboot, drain it first.

4. **Check the device:** `just ssh NEW`, then `ls -l /dev/serial/by-id/`.

5. **Recreate the store on the new node.** The restore pod's `nodeSelector`
   puts it, and so the new volume, on `NEW`:

   ```sh
   kubectl -n home-assistant delete pvc zwave-js-store
   kubectl apply -f apps/zwave-js/pvc.yaml
   kubectl -n home-assistant run store-copy --restart=Never --image=busybox \
     --overrides='{"spec":{"nodeSelector":{"home-network/zwave-stick":"true"},"volumes":[{"name":"s","persistentVolumeClaim":{"claimName":"zwave-js-store"}}],"containers":[{"name":"store-copy","image":"busybox","command":["sleep","3600"],"volumeMounts":[{"name":"s","mountPath":"/store"}]}]}}'
   kubectl -n home-assistant wait --for=condition=Ready pod/store-copy
   kubectl -n home-assistant exec -i store-copy -- tar -C /store -xf - < zwave-store.tar
   kubectl -n home-assistant delete pod store-copy
   ```

6. **Turn Argo back on.** Running `just apps` restores the sync policy from
   Terraform. Argo then scales zwave-js back to its replica count in git.

7. **Check:** zwave-js-ui shows the controller and every node, HA's Z-Wave JS
   integration is connected, and toggling a device works. Delete
   `zwave-store.tar`. Commit the `zwave_vm`/`zwave_node` change and update the
   pinned node on this page, the [Kubernetes page](./kubernetes.md) and the
   [Proxmox page](./proxmox.md#guests).

If the store is lost, start zwave-js with an empty one. The keys come from the
SealedSecret, and zwave-js reads the network from the stick. Then rename the
nodes in the UI. It re-interviews them, which can take a while for
battery-powered ones.
