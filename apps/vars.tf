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
    "home-assistant" = {
      namespace = "home-assistant"
      path      = "apps/home-assistant"
    }
    "homepage" = {
      namespace = "homepage"
      path      = "apps/homepage"
    }
    "magic-mirror" = {
      namespace = "magic-mirror"
      path      = "apps/magic-mirror"
    }
    "prowlarr" = {
      namespace = "media"
      path      = "apps/prowlarr"
    }
    "radarr" = {
      namespace = "media"
      path      = "apps/radarr"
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
    "zwave-js" = {
      namespace = "home-assistant"
      path      = "apps/zwave-js"
    }
  }
}
