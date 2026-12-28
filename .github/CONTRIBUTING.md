# Contributing

This repository runs one person's home lab. It is public so others can read it,
borrow ideas and fork it, and issues and pull requests are welcome. Changes
still have to fit this particular setup: a single Fedora CoreOS node with K3s,
deployed by Flux from `main`. Changes that only make sense for a different
cluster belong in your fork.

By taking part you agree to follow the [code of conduct](CODE_OF_CONDUCT.md).

## Reporting problems

- Security issues: do not open a public issue. Follow
  [SECURITY.md](SECURITY.md).
- Bugs and ideas: open an issue with one of the templates. Include the file or
  app the problem is in, and what you expected to happen.

Never paste secrets, tokens, real domain names or IP addresses into issues, pull
requests or logs.

## Pull requests

1. Fork the repository and create a branch from `main`.
2. Keep each pull request to one logical change. Small, focused commits are
   easier to review and to revert.
3. Write commit messages as
   [conventional commits](https://www.conventionalcommits.org/): `feat(scope):`,
   `fix(scope):`, `docs:`, `chore(scope):`. Keep the subject under about 50
   characters, in the imperative mood, and use the body to explain why.
4. Follow the existing conventions:
   - Manifests keep the `${DOMAIN}` and `${EMAIL}` placeholders. Never commit a
     real domain, secret, `*.tfvars`, OpenTofu state or `.ign` file.
   - New apps go in `k8s/apps/<name>/manifests/` with a Flux Kustomization in
     `k8s/flux/apps/<name>.yaml`; see [docs/flux.md](../docs/flux.md). They must
     pass the Pod Security, NetworkPolicy and service-account-token checks in
     `.github/scripts/kubernetes_policy.py`.
   - Every PVC, Secret and Namespace manifest needs the annotation
     `kustomize.toolkit.fluxcd.io/prune: disabled`, so that Flux never deletes
     data.
   - Pin images by version or digest and GitHub Actions by commit SHA.
     Renovate handles updates.
   - Operator tooling is Bash or Python using only the standard library.
5. Run the checks below and make sure they pass. CI runs them too, plus
   kubeconform, tflint, Checkov and Trivy.
6. Open the pull request and fill in the template.

## Checks

```bash
python -m unittest discover -s .github/scripts/tests -p "test_*.py" -v
python .github/scripts/kubernetes_policy.py
tofu fmt -check -recursive infrastructure/opentofu/home-assistant-alexa
tofu -chdir=infrastructure/opentofu/home-assistant-alexa/main init -backend=false -input=false
tofu -chdir=infrastructure/opentofu/home-assistant-alexa/main validate
tofu -chdir=infrastructure/opentofu/home-assistant-alexa/main test
(cd infrastructure/opentofu/home-assistant-alexa/main && python -m unittest discover -s tests -p "test_*.py" -v)
python -m unittest discover -s k8s/apps/home-assistant/scripts/tests -p "test_*.py" -v
python -m unittest discover -s k8s/apps/ip-bans/scripts/tests -p "test_*.py" -v
```

Run the `tofu` commands for `bootstrap` as well if you change that root.

## License of contributions

The repository is licensed under the
[PolyForm Noncommercial License 1.0.0](../LICENSE.md). By opening a pull
request you agree that your contribution is licensed under the same terms.
