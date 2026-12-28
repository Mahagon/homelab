# Flux

Flux deploys everything in this repository from `main`. It fetches the public
repository over HTTPS and needs no credentials; a private fork needs a
`secretRef` on the GitRepository.

- `k8s/flux/flux-system/` holds the Flux controllers and the sync configuration.
- `k8s/flux/apps/` holds one Flux Kustomization per app, which points at the
  manifests in `k8s/apps/<name>/`.

`k8s/bootstrap/bootstrap.sh` installs Flux on a new cluster. After that, Flux
updates itself from `main`.

```bash
kubectl -n flux-system get kustomizations
kubectl get helmreleases -A
```

## Add an app

Put the manifests in `k8s/apps/<name>/manifests/` and add
`k8s/flux/apps/<name>.yaml`; an existing app is the easiest template. Charts go
in a `helmrelease.yaml` with their HelmRepository in the same file, because CI
reads both to scan the images.

If a chart installs CRDs that the app's other manifests use, put the chart in
`release/` with its own Kustomization, as vpa and cert-manager do. Otherwise a
fresh install gets stuck on the missing CRDs.

## Placeholders

Flux fills in `${DOMAIN}` and `${EMAIL}` from the Secret `homelab-config` in
`flux-system`. Only add `postBuild.substituteFrom` to apps that use the
placeholders. Flux replaces every `${...}` it finds, including ones meant for
scripts.

## Update Flux

Change `FLUX_VERSION` in `k8s/flux/scripts/render_components.py`, or start from
the Renovate pull request, then run the script and commit the new
`components.yaml`. The script needs the `flux` CLI.

## Data protection

PVCs, generated Secrets and Namespaces carry
`kustomize.toolkit.fluxcd.io/prune: disabled`. The policy check in CI rejects
new ones without it.
