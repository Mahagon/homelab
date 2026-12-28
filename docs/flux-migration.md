# Moving from Argo CD to Flux

Both tools run in the cluster during the move. Flux manages its own controllers
in `k8s/flux/flux-system/` and every app that has a file in `k8s/flux/apps/`.
Argo CD manages every app that still has an `application.yaml`. An app must never
have both.

## Install Flux

Flux reads this public repository over HTTPS and needs no credentials. A private
fork needs a `secretRef` on the GitRepository.

```bash
kubectl apply --server-side -f k8s/flux/flux-system/components.yaml
# Create the homelab-config Secret here, see below.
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

If someone once ran `kubectl rollout restart` on a plain-manifest workload, Flux
removes the `restartedAt` annotation on the first apply and the pods restart
once. Helm charts are not affected.

To move an app back, run `flux suspend kustomization <name>`, revert the pull
request, and delete the suspended Kustomization. Pruning is off, so deleting it
leaves the workloads running.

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
