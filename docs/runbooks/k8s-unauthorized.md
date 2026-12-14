# Kubernetes: kubectl gets Unauthorized

**Alert:** `kubectl` (or `just platform`, `just k8s-*`) fails with
`error: You must be logged in to the server (Unauthorized)`.

## Impact

Only clients of the Kubernetes API fail: `kubectl`, `just platform` and the
`k8s-*` recipes. Apps keep serving, and Argo CD keeps syncing. Not urgent
unless you need to change the cluster.

There are two causes:

* **Stale kubeconfig:** the server renewed its certificates, and the
  workstation's kubeconfig still has the old client certificate, which has now
  expired.
* **Expired certificates:** the server's own client certificates expired.
  They last a year, and k3s renews them only when it starts. A weekly timer
  restarts k3s before then ([ADR 0015](../decisions/0015-renew-k3s-certificates-by-restart.md)),
  so this means the timer didn't run or failed.

## Triage

Run these with the instance's `TF_WORKSPACE` and `KUBECONFIG` set, as in the
[throwaway instance runbook](./k8s-throwaway-instance.md).

1. When the workstation's client certificate expires:
   `kubectl config view --raw --minify -o jsonpath='{.users[0].user.client-certificate-data}' | base64 -d | openssl x509 -noout -enddate`
2. On the server, when its client certificate expires. Use
   `just ssh <prefix>-server`, or, without the VMs' SSH key,
   `ssh root@pve.lan.qidux.com qm guest exec <server VM ID> -- …` (the ID is in
   `qm list`):
   `sudo openssl x509 -noout -enddate -in /var/lib/rancher/k3s/server/tls/client-admin.crt`
3. Compare:
   * Step 2's date is in the future and later than step 1's → **stale
     kubeconfig**.
   * Step 2's date is in the past → **expired certificates**. Check why the
     timer didn't renew them: `systemctl list-timers k3s-cert-renew.timer` and
     `journalctl -u k3s-cert-renew` on the server and each agent.

## Fix

**Stale kubeconfig:**

1. `just metal-fetch-kubeconfig`. It fetches again when the kubeconfig
   doesn't work or its certificate expires within 60 days.

**Expired certificates:**

1. On the server: `sudo systemctl restart k3s`, then follow
   `sudo journalctl -u k3s -f` until the API answers
   (`sudo k3s kubectl get nodes`). With a large datastore k3s compacts it
   before the API comes up, which has taken an hour
   ([quirks](../systems/kubernetes.md#quirks)). Don't interrupt it.
2. On each agent, one at a time: `sudo systemctl restart k3s-agent`. Wait
   for the node to be `Ready` (`sudo k3s kubectl get nodes` on the server)
   before the next.
3. On the workstation: `just metal-fetch-kubeconfig`.
4. Fix whatever stopped the timer, then run `just metal-configure` so every
   node has it.

## Verify

* `kubectl get nodes`: every node `Ready`.
* `just k8s-report`: the "Certificates" section shows dates about a year
  away, and the datastore section shows the server's.

## Escalate

* **A certificate still isn't renewed after a restart:** stop k3s and rotate
  them by hand with `k3s certificate rotate`, as in the
  [k3s docs](https://docs.k3s.io/cli/certificate), then start it.
* **k3s doesn't start, or the datastore is huge:** look at the datastore
  section of `just k8s-report` and `journalctl -u k3s`. For a server that
  can't be fixed, restore its VM from the nightly backup in the Proxmox UI.
