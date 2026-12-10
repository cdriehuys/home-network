# The throwaway proof instance (#48): TF_WORKSPACE=proof just platform.

# argocd.proof.lan.qidux.com. Needs a `proof` entry in unbound_static_routes
# (provisioning/group_vars/dns/dns.yml) with the proof node IPs.
ingress_domain = "proof.lan.qidux.com"

# Production's issuer. Switch to "letsencrypt-staging" only while debugging
# failed issuance, then back.
cert_issuer = "letsencrypt-production"

# The Z-Wave stick stays with production.
zwave_node = ""

# Only homepage: no volumes or SealedSecrets, and nothing that acts on the
# outside world next to production. TF_VAR_apps_revision=<branch> tests
# Applications that aren't merged yet.
apps_include = "{homepage.yaml}"

# No private apps, even when local.auto.tfvars sets them.
private_apps_repo = ""
