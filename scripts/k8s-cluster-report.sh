#!/bin/sh
# Collect the facts behind docs/systems/kubernetes.md from the k3s cluster.
# Read-only: only `get`/`list` calls and TLS handshakes, changes nothing.
# Lists secret names but never their contents. Runs on the workstation with
# kubectl, helm and openssl. The datastore's facts need the server's disk:
# scripts/k3s-datastore-report.sh.
#
# Usage: `just k8s-report`, or from the repo:
#   KUBECONFIG=platform/.kubeconfig.<instance> sh scripts/k8s-cluster-report.sh > report.txt

: "${KUBECONFIG:?Set KUBECONFIG to platform/.kubeconfig.<instance>}"
export KUBECONFIG

section() { printf '\n===== %s =====\n' "$1"; }

section "Cluster"
date
kubectl version 2>&1
kubectl cluster-info 2>&1 | head -n 2

section "Nodes"
kubectl get nodes -o wide

# Client and serving certificates last a year; k3s renews them only when it
# starts (docs/runbooks/k8s-unauthorized.md).
section "Certificates (notAfter)"
enddate() { openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2; }
printf 'kubeconfig client: %s\n' "$(kubectl config view --raw --minify \
    -o jsonpath='{.users[0].user.client-certificate-data}' | base64 -d | enddate)"
api="$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}' | sed 's|^https://||')"
printf 'API server (%s): %s\n' "${api}" \
    "$(openssl s_client -connect "${api}" </dev/null 2>/dev/null | enddate)"
kubectl get nodes --no-headers \
    -o custom-columns='NAME:.metadata.name,IP:.status.addresses[?(@.type=="InternalIP")].address' |
while read -r name ip; do
    printf 'kubelet %s (%s:10250): %s\n' "${name}" "${ip}" \
        "$(openssl s_client -connect "${ip}:10250" </dev/null 2>/dev/null | enddate)"
done

section "Helm releases"
helm list -A 2>&1 || echo "no helm"

section "Namespaces"
kubectl get namespaces

section "Storage classes"
kubectl get storageclass

section "Persistent volumes"
kubectl get pv -o custom-columns='NAME:.metadata.name,CAPACITY:.spec.capacity.storage,CLASS:.spec.storageClassName,STATUS:.status.phase,CLAIM:.spec.claimRef.namespace,CLAIMNAME:.spec.claimRef.name,NFS:.spec.nfs.path,NODE:.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0]'

section "Persistent volume claims"
kubectl get pvc -A

section "Ingress classes"
kubectl get ingressclass

section "Ingresses"
kubectl get ingress -A

section "LoadBalancer services"
kubectl get svc -A --field-selector spec.type=LoadBalancer -o wide

section "Argo CD applications"
kubectl get applications.argoproj.io -n argocd 2>&1

section "Cert-manager issuers and certificates"
kubectl get clusterissuer 2>&1
kubectl get certificate -A 2>&1

section "Sealed secrets"
kubectl get sealedsecrets.bitnami.com -A 2>&1
echo "Controller keys (names only):"
kubectl get secret -n kube-system -l sealedsecrets.bitnami.com/sealed-secrets-key \
    -o custom-columns='NAME:.metadata.name,CREATED:.metadata.creationTimestamp' 2>&1

section "Pods not Running or Completed"
kubectl get pods -A -o wide | awk 'NR == 1 || ($4 != "Running" && $4 != "Completed")'

section "Pods per node"
kubectl get pods -A -o custom-columns='NODE:.spec.nodeName' --no-headers | sort | uniq -c

section "Recent warning events"
kubectl get events -A --field-selector type=Warning --sort-by=.lastTimestamp 2>&1 | tail -n 30
