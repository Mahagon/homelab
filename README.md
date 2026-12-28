# Homelab

[![CI](https://github.com/Mahagon/homelab/actions/workflows/security-iac.yml/badge.svg?branch=main)](https://github.com/Mahagon/homelab/actions/workflows/security-iac.yml)
[![Renovate](https://img.shields.io/badge/renovate-enabled-1A1F6C?logo=renovate)](.github/renovate.json)
[![License: PolyForm Noncommercial](https://img.shields.io/badge/license-PolyForm%20Noncommercial-blue)](LICENSE.md)

My home server, defined in Git: one small PC running Fedora CoreOS and K3s,
with Argo CD deploying every app from this repository.

[![Architecture: Argo CD deploys the apps from GitHub, the home network reaches them through Traefik, and Alexa reaches only Home Assistant through a Cloudflare Tunnel](docs/diagrams/architecture.svg)](docs/diagrams/architecture.mmd)

## Apps

|  | App | What it does | Address |
| --- | --- | --- | --- |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/home-assistant.svg" width="24" height="24" alt=""> | [Home Assistant](k8s/apps/home-assistant) | Home automation, energy dashboard and Alexa | `homeassistant.<your-domain>` |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/paperless-ngx.svg" width="24" height="24" alt=""> | [Paperless-ngx](k8s/apps/paperless) | Document archive | `paperless.<your-domain>` |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/jellyfin.svg" width="24" height="24" alt=""> | [Jellyfin](k8s/apps/jellyfin) | Media server | `jellyfin.<your-domain>` |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/vaultwarden.svg" width="24" height="24" alt=""> | [Vaultwarden](k8s/apps/vaultwarden) | Password manager | `vault.<your-domain>` |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/forgejo.svg" width="24" height="24" alt=""> | [Forgejo](k8s/apps/forgejo) | Git hosting | `git.<your-domain>` |
| <img src="https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/argo-cd.svg" width="24" height="24" alt=""> | [Argo CD](k8s/apps/argocd) | Deploys everything here | `argocd.<your-domain>` |

All of these addresses work only on the home network. The only thing exposed to
the internet is a Cloudflare Tunnel hostname that lets Amazon's Alexa service
talk to Home Assistant.

<details>
<summary>Platform services</summary>

| Purpose | Components |
| --- | --- |
| Ingress, DNS and TLS | Traefik, external-dns, cert-manager, cloudflared |
| Data | PostgreSQL, Redis, local-path storage |
| Secrets | kubernetes-secret-generator, kubernetes-replicator |
| Monitoring | Grafana Alloy, kube-state-metrics, node-exporter, metrics-server |
| Resource tuning | Vertical Pod Autoscaler |
| Backups | restic and `pg_dumpall` |
| Edge protection | [ip-bans](k8s/apps/ip-bans) keeps a Cloudflare block list up to date |

</details>

## Hardware

| Part | Used for |
| --- | --- |
| Gigabyte GA-J1900N-D3V, 8 GB RAM | The only node |
| 256 GB SSD | OS, K3s state, databases and app config |
| 4 TB HDD | Media and documents |
| 4 TB USB drive | Backups |

## Documentation

| Guide | Contents |
| --- | --- |
| [Installation](docs/installation.md) | From an empty disk to a running cluster |
| [Storage and backups](docs/backup.md) | Disk layout, schedule, retention and the restic password |
| [K3s upgrade](K3s_upgrade.md) | Moving to the next minor version |
| [Home Assistant and Alexa](docs/home-assistant-alexa.md) | Lambda, Cloudflare Tunnel and OpenTofu |
| [Security baseline](docs/security-compliance.md) | CIS-aligned controls and documented exceptions |

## Contributing

Issues and pull requests are welcome. [CONTRIBUTING.md](.github/CONTRIBUTING.md)
covers the conventions and the checks to run. Please report security problems
privately, as described in [SECURITY.md](.github/SECURITY.md).

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md): use, fork and change it for any
noncommercial purpose. Commercial use needs separate permission. Third-party
files keep their own licenses, listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
