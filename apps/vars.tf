variable "argocd_server" {
  type        = string
  description = "ArgoCD endpoint"
}

variable "argocd_token" {
  type        = string
  description = "ArgoCD auth token"
}

variable "apps" {
  type = map(object({
    namespace = string
    path      = string
    revision  = optional(string, "HEAD")
  }))
  description = "Applications to deploy"

  default = {
    # "flight-school" = {
    #   namespace = "flight-school"
    #   path      = "apps/flight-school"
    # }
    "grafana" = {
      namespace = "monitoring"
      path      = "apps/grafana"
    }
    "homepage" = {
      namespace = "homepage"
      path      = "apps/homepage"
    }
    "house-docs" = {
      namespace = "house-docs"
      path = "apps/house-docs"
    }
    "magic-mirror" = {
      namespace = "magic-mirror"
      path      = "apps/magic-mirror"
    }
    "node-exporter" = {
      namespace = "monitoring"
      path      = "apps/node-exporter"
    }
    # "postgres" = {
    #   namespace = "postgres"
    #   path      = "apps/postgres"
    # }
    "prometheus" = {
      namespace = "monitoring"
      path      = "apps/prometheus"
    }
    "prowlarr" = {
      namespace = "media"
      path      = "apps/prowlarr"
    }
    "radarr" = {
      namespace = "media"
      path      = "apps/radarr"
    }
    "registry" = {
      namespace = "registry"
      path      = "apps/registry"
    }
    "sabnzbd" = {
      namespace = "media"
      path      = "apps/sabnzbd"
    }
    "sealed-secrets" = {
      namespace = "kube-system"
      path      = "apps/sealed-secrets"
    }
    "sonarr" = {
      namespace = "media"
      path      = "apps/sonarr"
    }
  }
}
