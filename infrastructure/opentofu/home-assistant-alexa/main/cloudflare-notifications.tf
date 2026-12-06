# Free-plan Cloudflare notifications, sent to the same address as the Grafana
# backup alerts. The tunnel alert matters most: Home Assistant, Alexa,
# Vaultwarden, and Jellyfin all go dark when the connector is down. Leaving
# new_status unset also reports the recovery to healthy.
resource "cloudflare_notification_policy" "tunnel_health" {
  account_id  = var.cloudflare_account_id
  name        = "Homelab tunnel health"
  description = "Tunnel connector degraded, down, or recovered."
  alert_type  = "tunnel_health_event"
  enabled     = true

  filters = {
    tunnel_id = [cloudflare_zero_trust_tunnel_cloudflared.home_assistant.id]
  }

  mechanisms = {
    email = [{ id = var.budget_email }]
  }
}

# A tunnel created or deleted outside OpenTofu means a leaked API token or
# dashboard access. No filter: a new tunnel has no ID to filter on in advance.
resource "cloudflare_notification_policy" "tunnel_update" {
  account_id  = var.cloudflare_account_id
  name        = "Homelab tunnel created or deleted"
  description = "A Cloudflare Tunnel was created or deleted in the account."
  alert_type  = "tunnel_update_event"
  enabled     = true

  mechanisms = {
    email = [{ id = var.budget_email }]
  }
}

# The non-Enterprise HTTP DDoS alert accepts no filters (zone and hostname
# filters belong to the Advanced variant), so it covers every zone in the account.
resource "cloudflare_notification_policy" "http_ddos" {
  account_id  = var.cloudflare_account_id
  name        = "Homelab HTTP DDoS attack"
  description = "Cloudflare mitigated an HTTP DDoS attack on the zone."
  alert_type  = "dos_attack_l7"
  enabled     = true

  mechanisms = {
    email = [{ id = var.budget_email }]
  }
}

# Universal SSL alerts accept no filters either (the API rejects a zones filter
# with error 17007), so this also covers every zone in the account.
resource "cloudflare_notification_policy" "universal_ssl" {
  account_id  = var.cloudflare_account_id
  name        = "Homelab Universal SSL"
  description = "Universal SSL certificate validation, issuance, renewal, or expiry problems."
  alert_type  = "universal_ssl_event_type"
  enabled     = true

  mechanisms = {
    email = [{ id = var.budget_email }]
  }
}

# Certificate Transparency alerts report every publicly logged certificate for
# the zone, so a certificate issued outside Cloudflare and cert-manager shows up.
# Managing it here keeps the zone setting under drift detection.
resource "cloudflare_ct_alerting" "zone" {
  zone_id = var.cloudflare_zone_id
  enabled = true
  emails  = [var.budget_email]
}
