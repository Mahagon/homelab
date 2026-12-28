# Moving from Argo CD to Flux

Both tools run in the cluster during the move. Argo CD still deploys every app;
Flux manages only its own controllers in `k8s/flux/flux-system/`. An app must
never be managed by both.

## Install Flux

Flux reads this repository with its own read-only deploy key, stored in the
Secret `homelab-git` in the `flux-system` namespace. The Secret has three keys:
`identity`, `identity.pub` and `known_hosts`. Take the host keys from
`https://api.github.com/meta`, not from an unverified `ssh-keyscan`.

```bash
kubectl apply --server-side -f k8s/flux/flux-system/components.yaml
# Create the homelab-git Secret here.
kubectl apply --server-side -f k8s/flux/flux-system/sync.yaml
kubectl -n flux-system get gitrepositories,kustomizations
```

After that, Flux updates itself from `main`.

## Update Flux

Change `FLUX_VERSION` in `k8s/flux/scripts/render_components.py`, or start from
the Renovate pull request, then run the script and commit the new
`components.yaml`. The script needs the `flux` CLI.

## Data protection

PVCs, generated Secrets and Namespaces carry
`kustomize.toolkit.fluxcd.io/prune: disabled`, because Flux ignores the Argo CD
sync options. Pruning also stays off in every Flux Kustomization until the last
app has moved.

## Remove Flux again

While Argo CD still owns the apps, `flux uninstall` removes Flux without
touching them.
