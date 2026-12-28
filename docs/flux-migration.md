# Moving from Argo CD to Flux

Both tools run in the cluster during the move. Flux manages its own controllers
in `k8s/flux/flux-system/` and every app that has a file in `k8s/flux/apps/`.
Argo CD manages every app that still has an `application.yaml`. An app must never
have both.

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

Flux fills in `${DOMAIN}` and `${EMAIL}` from the Secret `homelab-config` in
`flux-system`. Its keys are the variable names, `DOMAIN` and `EMAIL`; the Argo CD
copy uses lowercase keys.

## Move an app

In one pull request, delete the app's `application.yaml` and add
`k8s/flux/apps/<name>.yaml`. Argo CD then deletes the Application object but
leaves the workloads running, because the Application has no finalizer. Check
that first, and don't add one.

Only add `postBuild.substituteFrom` to apps that use the placeholders. Flux
replaces every `${...}` it finds, including ones meant for scripts.

To move an app back, set `suspend: true` on its Flux Kustomization, then revert
the pull request.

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
