# 0005: Home Assistant YAML holds only what the UI can't do

**Date:** 2026-12-08

## Context

Home Assistant's `configuration.yaml` came from a separate repo,
`cdriehuys/home-assistant`, pinned at a March 2023 commit. Settings that the
UI owns (location, units, time zone, URLs) were set in YAML, which locks them
in the UI and needed the location as a Vault secret. Some sections were
obsolete (`tts: google_translate`, `frontend` themes) or unused
(`google_assistant`). Moving HA to Kubernetes (#32) needed all of it rebuilt.

## Decision

* `configuration.yaml` holds only what the UI can't configure: `http`,
  `default_config`, the `automation`/`script`/`scene` includes, the REST
  `switch` and `rest_command`. Everything else is set in the UI and lives in
  `.storage` on the config volume.
* The file lives in this repo at
  [apps/home-assistant/configuration.yaml](../../apps/home-assistant/configuration.yaml),
  as a kustomize-generated ConfigMap. `cdriehuys/home-assistant` is archived.
* `just ha-check-config` replaces that repo's CI check.

## Consequences

* HA has no secrets of its own. The Vault paths `home/location` and
  `google/home-assistant` aren't needed (#34).
* UI-set values are backed up only with the config volume and HA's own
  backups, not in git.
* A push to `main` changes the running config, so run the check first.
