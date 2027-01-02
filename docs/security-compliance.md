# Security baseline and CIS evidence

This project uses CIS benchmarks as control catalogs, not as a certification
claim. The selected profile is cost-aware and covers the repository's AWS,
Kubernetes, Cloudflare Tunnel, and OpenTofu resources.

- AWS reference: [CIS AWS Foundations Benchmark v5.0.0](https://docs.aws.amazon.com/securityhub/latest/userguide/cis-aws-foundations-benchmark.html)
- K3s reference: [CIS Kubernetes Benchmark v1.12 self-assessment for K3s v1.32-v1.36](https://docs.k3s.io/security/self-assessment-1.12)
- K3s server observed during implementation: `v1.36.3+k3s1`

## AWS cost-aware baseline

| Control area                               | Status               | Evidence or action                                                                                                          |
| ------------------------------------------ | -------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| Root MFA and no root access key            | Manual               | Required during account bootstrap and reviewed annually.                                                                    |
| Security/billing/operations contacts       | Manual               | Required during account bootstrap.                                                                                          |
| Human access                               | Manual               | IAM Identity Center/SSO; no project IAM user or permanent key.                                                              |
| Workload deployment identity               | Implemented          | GitHub OIDC trust fixes audience, repository, and protected environment. Sessions last at most one hour.                    |
| Least privilege                            | Implemented          | Deployment policy is scoped to state, the named Lambda/log group/role, and budget APIs; Lambda can only write its own logs. |
| S3 account public access block             | Implemented          | All four account-level and bucket-level block settings are enabled.                                                         |
| State confidentiality/integrity            | Implemented          | TLS-only policy, SSE-S3, ownership enforcement, native lockfile, and sensitive outputs.                                     |
| State recovery                             | Implemented          | Versioning, 90-day noncurrent retention, no force destroy, and lifecycle `prevent_destroy`.                                 |
| Cost visibility                            | Implemented          | Monthly USD 1 budget notifying at one percent actual spend. This is an alert, not a service control.                        |
| CloudTrail management event history        | Partial              | AWS-provided 90-day event history remains available; no separate paid storage trail is created.                             |
| Multi-Region CloudTrail and log validation | Deferred due to cost | Required for broader CIS coverage; add when ongoing S3/logging cost is accepted.                                            |
| AWS Config                                 | Deferred due to cost | Required by Security Hub continuous checks and billed per configuration item/evaluation.                                    |
| Security Hub CIS v5 standard               | Deferred due to cost | Static IaC checks and this evidence matrix are used instead.                                                                |
| Customer-managed KMS keys                  | Deferred due to cost | AWS-managed/SSE-S3 encryption is used; customer keys have a recurring charge.                                               |
| GuardDuty and X-Ray                        | Deferred due to cost | No paid continuous threat detection or tracing in the cost-aware profile.                                                   |

Because the deferred controls are material, documentation and CI must say
“CIS-aligned cost-aware baseline,” never “CIS compliant.”

## K3s CIS v1.12 workload baseline

| Workload control             | Status                              | Implementation                                                                                                                                                                                                                                                                                      |
| ---------------------------- | ----------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Namespace boundaries         | Implemented                         | Applications use dedicated namespaces; cluster controllers remain in `kube-system` or their chart namespace.                                                                                                                                                                                        |
| Pod Security Admission       | Implemented                         | Compatible application namespaces enforce `baseline` and audit/warn `restricted`; elevated namespaces audit/warn `restricted`. Cloudflared, Vaultwarden, and Forgejo enforce `restricted`; Forgejo is LAN-only (no tunnel route) with default-deny ingress admitting only Traefik.                  |
| Service-account minimization | Implemented with exceptions         | Repo-owned application Pods disable token automount. Controllers that call the Kubernetes API use dedicated service accounts and scoped RBAC.                                                                                                                                                       |
| Privilege escalation         | Implemented with exception          | Disabled on owned workloads except the documented privileged Jellyfin container.                                                                                                                                                                                                                    |
| Linux capabilities           | Implemented with exceptions         | Owned workloads drop `ALL` before narrow additions: Restic backup containers add `DAC_READ_SEARCH`, Home Assistant adds `NET_ADMIN` and `NET_RAW`, and Jellyfin retains its privileged GPU exception.                                                                                               |
| Root execution               | Partial                             | Cloudflared is fixed to UID/GID 65532. Workloads whose upstream initialization or host-volume access requires root have time-bounded exceptions.                                                                                                                                                    |
| Seccomp                      | Implemented with exception          | Owned workloads use `RuntimeDefault`; Jellyfin has a time-bounded hardware-access exception.                                                                                                                                                                                                        |
| Root filesystem              | Partial                             | Controllers and simple workloads use read-only roots where safe; stateful applications have explicit, reviewed exceptions.                                                                                                                                                                          |
| Host namespaces              | Implemented with exception          | Home Assistant retains `hostNetwork` for local-device discovery; owned workloads do not use host PID or IPC.                                                                                                                                                                                        |
| Resource governance          | Implemented                         | CPU/memory requests and limits, fixed replica count, and no autoscaler.                                                                                                                                                                                                                             |
| Network segmentation         | Implemented                         | Cloudflared namespace default-deny with separate DNS, tunnel 7844, and Home Assistant 8123 egress policies; Jellyfin, Vaultwarden, Forgejo, and Paperless namespaces default-deny ingress admitting only Traefik (Paperless also Alloy); PostgreSQL and Redis default-deny ingress admitting only their client apps and, for PostgreSQL, backups; K3s must run without `--disable-network-policy true`.                                                  |
| Secret handling              | Partial                             | Token is a read-only Secret mount and never stored in Git; K3s secrets-at-rest encryption is outside this scope.                                                                                                                                                                                    |
| Image provenance             | Partial                             | Explicit workload images use readable tags plus immutable digests and Renovate tracking; rendered Helm images are inventoried and scanned, but admission-time signature verification is not enabled.                                                                                                |
| Availability                 | Implemented                         | Two connectors, readiness/liveness probes, rolling update, and PDB. Both replicas share one physical node.                                                                                                                                                                                          |

The K3s network-policy controller is enabled because otherwise the new policies
have no effect. Namespaces not listed above have no default-deny policy.

### Explicit existing exceptions

- Home Assistant uses `hostNetwork` and `NET_ADMIN`/`NET_RAW` for local-device
  discovery. It cannot enter a `restricted` namespace without redesigning that
  discovery path.
- Jellyfin currently runs privileged for its hardware/media requirements. It
  is LAN-only (no tunnel route).
- Backup jobs retain `DAC_READ_SEARCH` for read-only traversal of service-owned
  volumes and require writable Restic/PostgreSQL client state. The local-path
  provisioner and helper require API or host-volume access.
- Grafana Alloy requires host log mounts. Its RBAC covers pods, logs, events,
  and node metrics, plus its own credentials Secret. Helm controllers that call the
  Kubernetes API retain their chart-managed service-account tokens and RBAC.
- The Flux kustomize-controller and helm-controller are bound to `cluster-admin`,
  because they deploy every resource type in this repository. Anyone who can
  merge to `main` therefore controls the cluster. As a compensating control, a
  repository ruleset without bypass requires pull requests, passing checks, and
  signed commits; it does not require a review. Flux has no web interface and
  reads the public repository without credentials.
- Cluster-wide secrets encryption, audit logging, EventRateLimit, and a complete
  CIS node self-assessment are not changed by this project.

Owned-workload exceptions are recorded in
`.github/security/kubernetes-exceptions.yaml`. CI rejects expired, stale, or
unused entries. Do not add broad scanner ignores that make the whole repository
appear compliant.

## Cloud and application threat controls

| Threat                                      | Control                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| ------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Internet scanning of the home network       | Tunnel is outbound-only; no Home Assistant WAN NAT/port forward. Home Assistant's UI is not published at all.                                                                                                                                                                                                                                                                                                                                                                                                                  |
| Bypass of public authentication             | Home Assistant's UI, API, and login flow are LAN-only (ExternalDNS); the tunnel publishes it only as `alexa.<domain>`, which admits nothing but Amazon's ASNs on the Alexa directive and token endpoints, and those still require a valid Home Assistant token. Vaultwarden is LAN-only (no tunnel route; ExternalDNS publishes the node's private address), has signups disabled, and relies on its own authentication and two-step login. Jellyfin is LAN-only (no tunnel route) and relies on its own password login.                                                                                                                                                                         |
| Stolen Alexa OAuth token                    | Lambda neither stores nor logs tokens and forwards them only to the fixed HTTPS Home Assistant endpoint.                                                                                                                                                                                                                                                                                                                                                                                                                       |
| Arbitrary Lambda invocation                 | Resource permission requires the Alexa Smart Home service principal and exact Skill ID.                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| Lambda cost amplification                   | Eight-second timeout, 256 MB memory, and the AWS account-level concurrency quota.                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| Tunnel compromise                           | Connector token is a sensitive state output and Kubernetes Secret; the pod cannot modify remote routing. Rotate after suspected disclosure. Connector egress is restricted to TCP/UDP 7844. Tunnel creation or deletion in the account triggers an email alert.                                                                                                                                                                                                                                                                |
| DNS takeover or drift                       | Dedicated Cloudflare API token, OpenTofu-managed proxied CNAME, ExternalDNS exclusion, and post-apply empty plan.                                                                                                                                                                                                                                                                                                                                                                                                              |
| Forged DNS responses                        | Cloudflare signs the zone with DNSSEC; the generated DS record must also be published at the registrar and verified externally.                                                                                                                                                                                                                                                                                                                                                                                                |
| Web exploit and reconnaissance traffic      | OpenTofu-managed deployment of Cloudflare's Free Managed Ruleset plus hostname-scoped custom WAF blocks non-HTTPS ports, unsafe methods, and common secret-file, PHP, CMS, and Actuator probes on the tunnel hostname. Probe sources are banned for 24 hours and German AbuseIPDB entries are blocked through an edge IP list kept outside git and OpenTofu state. The Alexa hostname admits only Amazon's ASNs on the Alexa directive and token endpoints.                                                                    |
| Authentication request flooding             | No login page is reachable through the tunnel; the Amazon-only rule blocks everyone else, so no rate-limit rule is deployed.                                                                                                                                                                                                                                                                                                                                                                                                   |
| Sensitive response caching                  | Hostname-scoped Cache Rules make every Home Assistant (alexa hostname) response ineligible for Cloudflare edge caching.                                                                                                                                                                                                                                                                                                                                                                                                        |
| TLS downgrade and browser content confusion | The zone requires TLS 1.3; Home Assistant (alexa hostname) responses receive a one-year HSTS policy and `nosniff` without affecting sibling subdomains.                                                                                                                                                                                                                                                                                                                                                                        |
| Unauthorized certificate issuance           | OpenTofu-managed Cloudflare Certificate Transparency alerts email the operational address for every newly logged zone certificate; CAA records limit issuing CAs.                                                                                                                                                                                                                                                                                                                                                              |
| CI credential theft                         | Short-lived GitHub OIDC credentials, exact trust subject, read-only default workflow permissions, and pinned actions.                                                                                                                                                                                                                                                                                                                                                                                                          |
| Accidental broad Alexa exposure             | Explicit 14-entity allowlist; no domain/glob includes and no proactive-event credentials.                                                                                                                                                                                                                                                                                                                                                                                                                                      |

Cloudflare Access is intentionally absent from the alexa hostname because it
would intercept Alexa account linking and directives; the Amazon-only path
allowlist protects it instead. Interactive Home Assistant use is LAN-only
(remote through UniFi Teleport). Jellyfin and Vaultwarden are not published
through the tunnel at all. Bitwarden clients unlock and autofill from their
encrypted local cache and sync on the LAN or through the UniFi VPN.

Jellyfin is the privileged GPU workload listed below. A Jellyfin
remote-code-execution flaw would reach the node, so it is not published to the
internet, the namespace admits only Traefik, and Jellyfin image updates should
be merged promptly.

## Automated evidence

CI produces reproducible evidence through:

- `tofu fmt`, `validate`, and mocked `tofu test` suites.
- TFLint AWS rules.
- Checkov on OpenTofu resources.
- A repository-owned runtime policy over all raw workload manifests, including
  embedded storage helper Pods, with time-bounded per-container exceptions. It
  evaluates the effective container settings (container overrides pod) and
  flags host namespaces, `hostPath` volumes, and capabilities added beyond
  `NET_BIND_SERVICE`. It also rejects PVCs, PersistentVolumes, Secrets, and
  Namespaces that Flux pruning could delete.
- Trivy IaC, deployed-image, and repository-wide secret scans. The deployed
  inventory includes explicit raw-manifest images and images discovered by
  rendering every Flux HelmRelease.
- Kubeconform schema validation of raw and rendered Helm resources.
- Lambda authorization, error, timeout, and log-redaction unit tests.
- Renovate-only compatibility checks that render changed Helm charts, validate
  changed manifests against Kubernetes 1.37 schemas, and verify updated image
  digests and `linux/amd64` availability.

On pull requests, only image references introduced or changed relative to the
base revision are vulnerability-scanned. The required check reports only which
image failed and does not upload or print the SARIF details. Pushes to `main`,
manual runs, and the Monday scheduled run scan the applicable deployed image
inventory and upload SARIF to GitHub Code Scanning, where repository security
permissions control access. The scheduled and manual runs scan the complete
inventory; `main` pushes scan images changed by that push.

Every image can have a vulnerability allowlist under
`.github/security/trivy/`, selected by its canonical image repository. Trivy
therefore applies an exception only while scanning that specific image; unknown
images receive the intentionally empty `default.ignore`. Each image-specific
file records the versions used for its review and every entry has a Trivy
expiration date. An expired entry blocks CI until a patched version is adopted,
the entry is removed, or the risk is explicitly reviewed and given a new date.

This generic policy covers fixed HIGH/CRITICAL findings in third-party images
for which no reviewed upstream version without the finding is currently
available. Compensating controls are immutable digests for repository-owned
references, PR scans for changed deployed images, full scheduled inventory
scans, SARIF retention in GitHub Code Scanning rather than workflow logs,
Renovate update tracking, and a maximum one-month expiry. A newly discovered ID
remains blocking until it is reviewed; the allowlist is never generated or
renewed automatically.

The 2026-09-11 review also evaluated the open Renovate container updates:
cloudflared 2026.9.0, Argo CD chart 10.8.4, Renovate 44.79.6, and external-dns
chart 1.22.0. The Argo CD chart renders the same Argo CD, Dex, and Redis image
versions as chart 10.8.2. External-dns v0.22.0 embeds the affected gRPC 1.83.1
library, but the reported `CVE-2026-84445` denial of service requires the xDS
server API, which this DNS controller does not expose. Its image-specific
exception expires on 2026-10-11 and must be removed when upstream publishes an
image built with gRPC 1.83.2 or newer. The Helm 4.3.0 and AWS provider 6.64.0
updates are executable/dependency updates, not container images, and therefore
are outside the image allowlist.

## Renovate compatibility and automerge

Renovate patch, minor, pin, digest, and lock-file maintenance pull requests are
eligible for automatic merge, including minor updates to pre-1.0 dependencies.
Major and replacement updates always require manual review. Minor updates and
GitHub Actions updates wait six hours after release before they can merge.

OpenTofu provider updates wait 12 hours, patches included, because the
production apply runs them with deploy credentials. Renovate updates
`.terraform.lock.hcl` in the same pull request, so version and checksum changes
show up in the diff. CI runs `tofu init -lockfile=readonly`
in the validation and production jobs. If the configuration needs a provider
that the committed lock file doesn't list, or a download doesn't match its
recorded checksums, init fails instead of installing it.

HashiCorp-built providers (`hashicorp/aws`, `hashicorp/archive`,
`hashicorp/random`) are grouped separately and never automerge while the
HCSEC-2026-64 investigation into HashiCorp's build and signing CI is open.
Remove that Renovate rule once HashiCorp closes the bulletin.

Renovate performs the merge itself only after the branch is current with `main`
and every reported check has finished successfully. Platform-native automerge
is disabled so optional checks, including Socket Security, remain blocking for
automated merges. Compatibility checks are static: they do not deploy to an
ephemeral or production cluster and do not receive production credentials.

OpenTofu input validations, resource preconditions, and test assertions are
blocking. OpenTofu `check` blocks are supplementary cross-resource diagnostics;
their warnings are never the only enforcement for a security invariant.

## Exception governance

Every scanner or runtime-policy suppression must identify one rule, image, or
resource in its adjacent comments or supporting documentation and include:

1. Why the control is inapplicable or conflicts with the cost profile.
2. The compensating control.
3. A review date no later than one year away.

CI fails all other enforced runtime-policy findings and fixed HIGH/CRITICAL
Trivy image findings. Review the baseline whenever the AWS CIS, K3s CIS,
provider, Lambda runtime, or a deployed image's major version changes.
