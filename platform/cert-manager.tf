variable "email" {
  type        = string
  description = "Email address used for Let's Encrypt notifications"
}

variable "cloudflare_api_token" {
  type        = string
  description = "Cloudflare API token used to solve DNS challenges"
}

variable "cert_issuer" {
  type        = string
  description = "ClusterIssuer for the wildcard certificate. letsencrypt-staging has no useful rate limits but isn't trusted; use it only while debugging issuance."
  default     = "letsencrypt-production"
}

locals {
  cert_manager_namespace       = "cert-manager"
  cloudflare_token_secret_name = "cloudflare-api-token-secret"
}

resource "helm_release" "cert_manager" {
  depends_on = [helm_release.cilium]

  name       = "cert-manager"
  repository = "https://charts.jetstack.io"
  chart      = "cert-manager"
  version    = "v1.21.3"

  namespace        = local.cert_manager_namespace
  create_namespace = true

  set {
    name  = "crds.enabled"
    value = "true"
  }
}

resource "kubernetes_secret" "cloudflare_api_token" {
  # The cert-manager release creates the namespace.
  depends_on = [helm_release.cert_manager]

  metadata {
    name      = local.cloudflare_token_secret_name
    namespace = local.cert_manager_namespace
  }

  type = "Opaque"

  data = {
    "api-token" = var.cloudflare_api_token
  }
}

# The ClusterIssuers and the wildcard Certificate. A Helm chart, not
# kubernetes_manifest: Helm renders it at apply time, after cert-manager has
# installed its CRDs, so plan works against an empty cluster.
resource "helm_release" "certificates" {
  depends_on = [helm_release.cert_manager]

  name      = "certificates"
  chart     = "./charts/certificates"
  namespace = local.cert_manager_namespace

  values = [yamlencode({
    email      = var.email
    domains    = [var.apps_domain, local.instance_domain]
    certIssuer = var.cert_issuer
  })]
}

# Production's state still has these from before the chart. Drop them from
# state without deleting the objects; the chart's release adopts them. See
# #49 for the labels the objects need first.
removed {
  from = kubernetes_manifest.issuer_acme_staging
  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_manifest.issuer_acme_production
  lifecycle {
    destroy = false
  }
}

removed {
  from = kubernetes_manifest.wildcard_cert
  lifecycle {
    destroy = false
  }
}

resource "helm_release" "reflector" {
  depends_on = [helm_release.cilium]

  name       = "reflector"
  repository = "https://emberstack.github.io/helm-charts"
  chart      = "reflector"
  version    = "10.0.81"
}

