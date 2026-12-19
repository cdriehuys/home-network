#!/usr/bin/env bash
# Copy an app's volume into a new PVC on the `proxmox` StorageClass, with the
# app stopped. How and when to run it, and what to do after:
# docs/runbooks/k8s-move-volume-to-proxmox.md.
#
# Before anything else, it checks that a manifest under apps/ already has
# `claimName: <new-pvc>`, so a mistyped name stops here instead of copying the
# data into a PVC the app never mounts. For apps kept in another repository,
# set APPS_DIR to that repository's manifests.
#
# Steps, each shown before it runs:
#   1. Turn off the Argo CD app's auto-sync, so it doesn't restart the app.
#   2. Scale the Deployment to 0 and wait for its pods to stop.
#   3. Set the old PV to Retain, so pruning the old PVC later keeps the data.
#   4. Create the new PVC on `proxmox`, if it doesn't exist.
#   5. Run a pod that copies the old volume into the new one, then compares
#      sizes and file counts.
# It doesn't change git, turn auto-sync back on or start the app: the runbook
# does.
#
# Usage: `just k8s-move-volume <namespace> <deployment> <old-pvc> <new-pvc> <size> [argo-app]`
# The Argo CD app defaults to the Deployment's name.

set -euo pipefail

: "${KUBECONFIG:?Set KUBECONFIG to platform/.kubeconfig.<instance>}"
export KUBECONFIG
COPY_IMAGE="busybox:1.37@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028"

if [[ $# -lt 5 || $# -gt 6 ]]; then
  echo "usage: $0 <namespace> <deployment> <old-pvc> <new-pvc> <size> [argo-app]" >&2
  exit 2
fi
ns="$1" deploy="$2" old="$3" new="$4" size="$5" app="${6:-$2}"
pod="move-pvc-${new}"
apps_dir="${APPS_DIR:-$(dirname "$0")/../apps}"

if [[ "$new" == "$old" ]]; then
  echo "The new PVC needs a name other than $old: a PVC's StorageClass can't change." >&2
  exit 2
fi
# A Deployment mounting the new PVC. Quotes are optional.
if ! grep -rqE "claimName: *[\"']?${new}[\"']? *\$" "$apps_dir"; then
  echo "No manifest in $apps_dir has 'claimName: $new'." >&2
  echo "Point the app's manifests at $new first (runbook step 1), or check the spelling." >&2
  exit 2
fi

confirm() {
  local answer
  read -r -p "$1 [y/N] " answer || answer=""
  [[ "$answer" == "y" || "$answer" == "Y" ]] || { echo "Stopped." >&2; exit 1; }
}

k() { kubectl -n "$ns" "$@"; }

old_pv="$(k get pvc "$old" -o jsonpath='{.spec.volumeName}')"
old_sc="$(k get pvc "$old" -o jsonpath='{.spec.storageClassName}')"
selector="$(k get deploy "$deploy" -o json \
  | jq -r '.spec.selector.matchLabels | to_entries | map("\(.key)=\(.value)") | join(",")')"
# Without the right app, auto-sync stays on and self-heal restarts the app
# during the copy.
if ! automated="$(kubectl -n argocd get application "$app" -o jsonpath='{.spec.syncPolicy.automated}')"; then
  echo "No Argo CD app $app. Pass the app that deploys $deploy as the last argument." >&2
  exit 2
fi
echo "Old: $ns/$old ($old_sc, PV $old_pv). New: $ns/$new (proxmox, $size)."
echo "App: Deployment $deploy (pods $selector), Argo CD app $app."
confirm "Stop $deploy and copy its volume?"

# 1. Auto-sync off. The runbook turns it back on.
if [[ -n "$automated" ]]; then
  echo "Turning off auto-sync for Argo CD app $app"
  kubectl -n argocd patch application "$app" --type json \
    -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]'
fi

# 2. Stop the app.
echo "Scaling $deploy to 0"
k scale deploy "$deploy" --replicas=0
if [[ -n "$(k get pod -l "$selector" -o name)" ]]; then
  k wait --for=delete pod -l "$selector" --timeout=5m
fi

# 3. Keep the old data when its PVC is pruned.
echo "Setting PV $old_pv to Retain"
kubectl patch pv "$old_pv" -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'

# 4. The new PVC. Same spec as the manifest in git, so Argo CD adopts it.
if ! k get pvc "$new" >/dev/null 2>&1; then
  echo "Creating PVC $new"
  k apply -f - <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: $new
  namespace: $ns
spec:
  accessModes:
    - ReadWriteOnce
  storageClassName: proxmox
  resources:
    requests:
      storage: $size
EOF
fi

# 5. Copy. The old PV's node affinity puts the pod on the old volume's node,
# and the plugin attaches the new disk there.
echo "Copying in pod $pod"
k delete pod "$pod" --ignore-not-found >/dev/null
k apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: $pod
  namespace: $ns
spec:
  restartPolicy: Never
  containers:
    - name: copy
      image: $COPY_IMAGE
      command:
        - sh
        - -euc
        - |
          rm -rf /new/lost+found
          if [ -n "\$(ls -A /new)" ]; then
            echo "/new isn't empty. Delete PVC $new and run again." >&2
            exit 1
          fi
          cp -a /old/. /new/
          sync
          echo "old: \$(du -sk /old | cut -f1) KiB, \$(find /old | wc -l) entries"
          echo "new: \$(du -sk /new | cut -f1) KiB, \$(find /new | wc -l) entries"
      volumeMounts:
        - name: old
          mountPath: /old
          readOnly: true
        - name: new
          mountPath: /new
  volumes:
    - name: old
      persistentVolumeClaim:
        claimName: $old
        readOnly: true
    - name: new
      persistentVolumeClaim:
        claimName: $new
EOF

# The workstation's kubectl (v1.20) has no `wait --for=jsonpath`, so poll.
phase=""
for _ in $(seq 1 120); do
  phase="$(k get pod "$pod" -o jsonpath='{.status.phase}')"
  [[ "$phase" == "Succeeded" || "$phase" == "Failed" ]] && break
  sleep 5
done
k logs "$pod" || true
if [[ "$phase" != "Succeeded" ]]; then
  echo "Copy pod is '$phase'. Left it for 'kubectl -n $ns describe pod $pod'." >&2
  echo "The app is still at 0 replicas and auto-sync is off." >&2
  exit 1
fi
k delete pod "$pod" >/dev/null

cat <<EOF

Copied. The sizes above may differ a little (filesystem blocks); the entry
counts should match. $deploy is at 0 replicas and $app's auto-sync is off.
Next, from the runbook: commit and push the manifest change. Then turn
auto-sync back on and start the app:

  kubectl -n argocd patch application $app --type merge \\
    -p '{"spec":{"syncPolicy":{"automated":{"prune":true,"selfHeal":true}}}}'
  kubectl -n $ns scale deploy $deploy --replicas=1
EOF
