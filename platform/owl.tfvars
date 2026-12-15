# Instance owl: TF_WORKSPACE=owl just platform. Written by just new-instance.
# Argo CD is at argocd.owl.lan.qidux.com, apps at <app>.apps.lan.qidux.com.

# Production's issuer. Switch to "letsencrypt-staging" only while debugging
# failed issuance, then back.
cert_issuer = "letsencrypt-production"

# Only homepage, so nothing that acts on the outside world runs next to the
# live instance. For the instance that goes live: "*.yaml".
# TF_VAR_apps_revision=<branch> tests Applications that aren't merged yet.
apps_include = "{homepage.yaml,sealed-secrets.yaml,magic-mirror.yaml,sonarr.yaml,radarr.yaml,prowlarr.yaml,sabnzbd.yaml,home-assistant.yaml,zwave-js.yaml}"

# No private apps, even when local.auto.tfvars sets them. Remove this line on
# the instance that goes live.
private_apps_repo = ""
