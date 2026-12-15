# Instance owl: TF_WORKSPACE=owl just platform. Written by just new-instance.
# Argo CD is at argocd.owl.lan.qidux.com, apps at <app>.apps.lan.qidux.com.

# Production's issuer. Switch to "letsencrypt-staging" only while debugging
# failed issuance, then back.
cert_issuer = "letsencrypt-production"

# owl is the live instance: every app in apps/, and the private apps from
# local.auto.tfvars.
# TF_VAR_apps_revision=<branch> tests Applications that aren't merged yet.
apps_include = "*.yaml"
