# These settings apply to every proxied hostname in the zone, not only
# Home Assistant. TLS 1.3 only: browsers, the Home Assistant and Bitwarden apps,
# and the Python 3.14 Alexa Lambda all support it. Amazon does not document the
# TLS version of its account-linking token calls to /auth/token; if Alexa
# linking or token refresh breaks, set this back to "1.2" first.
resource "cloudflare_zone_setting" "minimum_tls_version" {
  zone_id    = var.cloudflare_zone_id
  setting_id = "min_tls_version"
  value      = "1.3"
}

resource "cloudflare_zone_setting" "tls_1_3" {
  zone_id    = var.cloudflare_zone_id
  setting_id = "tls_1_3"
  value      = "on"
}

# Cloudflare signs the zone and returns the DS record. DNSSEC is not fully
# chained until that DS value is published through the domain registrar.
# GoDaddy cannot publish DS records for .de and Cloudflare Registrar does not
# support .de, so the zone stays "pending" until the domain moves to a
# registrar that does.
resource "cloudflare_zone_dnssec" "zone" {
  zone_id = var.cloudflare_zone_id
  status  = "active"
}

# Bot Fight Mode stays off: it cannot be skipped by WAF rules on the Free plan
# and managed-challenged the Alexa Lambda (AWS, Apache-HttpClient) calling
# /auth/token, which broke account linking and token refresh. AI Labyrinth
# (crawler_protection) still serves AI crawlers a link maze, and the free
# "Block AI bots" rule drops verified AI crawlers outright: nothing behind the
# tunnel is public content. The Alexa Lambda is not classified as an AI bot.
resource "cloudflare_bot_management" "zone" {
  zone_id            = var.cloudflare_zone_id
  enable_js          = true
  fight_mode         = false
  crawler_protection = "enabled"
  ai_bots_protection = "block"
}
