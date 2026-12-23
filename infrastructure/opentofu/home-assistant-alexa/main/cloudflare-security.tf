locals {
  # homeassistant.<domain> is LAN-only (ExternalDNS); the tunnel publishes Home
  # Assistant only as the alexa hostname.
  alexa_waf_scope = "(http.host eq \"${local.alexa_hostname}\")"

  # Alexa directives come from the eu-west-1 Lambda and token refreshes from
  # Amazon's token service (AS16509). The ASN check alone is not enough, since
  # anyone can rent an AWS instance, so it is combined with the two paths.
  home_assistant_amazon_asns  = [16509, 14618]
  home_assistant_amazon_paths = ["/api/alexa/smart_home", "/auth/token"]
  amazon_alexa_traffic        = "(ip.src.asnum in {${join(" ", local.home_assistant_amazon_asns)}} and http.request.uri.path in {${join(" ", [for p in local.home_assistant_amazon_paths : "\"${p}\""])}})"

  # Rule expressions reference lists as $<name>. Cloudflare validates expressions
  # against the live account during plan, which fails while the list does not
  # exist yet. The empty suffix from the list's computed ID keeps the expression
  # unknown until the list is created, so that check is skipped on the plan that
  # creates it and runs on every later plan.
  ip_bans_list = format("$%s%s", cloudflare_list.ip_bans.name, substr(cloudflare_list.ip_bans.id, 0, 0))

  # Secret-file, source-control, and CMS probes seen in the zone's security
  # events. Home Assistant serves no dotfiles, PHP, WordPress, or Spring Actuator
  # paths. The suffixes catch nested variants (/backend/.env, /old/phpinfo.php).
  # The Amazon-only rule blocks these too, but this rule's hits feed the ip-bans
  # recon job (k8s/apps/ip-bans), so it stays.
  recon_path_prefixes = ["/.git", "/.svn", "/.hg", "/.env", "/.aws", "/.docker", "/.kube", "/actuator", "/wp-", "/phpmyadmin"]
  recon_path_suffixes = ["/.env", ".php"]
  recon_paths = join(" or ", concat(
    [for p in local.recon_path_prefixes : "starts_with(${local.lower_path}, \"${p}\")"],
    [for s in local.recon_path_suffixes : "ends_with(${local.lower_path}, \"${s}\")"],
    ["${local.lower_path} eq \"/.ds_store\""],
  ))

  hsts_header = "max-age=31536000"

  lower_path = "lower(http.request.uri.path)"
}

# Cloudflare deploys its Free Managed Ruleset on Free zones by default; owning
# the managed-phase entry point keeps that deployment under drift detection so
# it cannot be disabled in the dashboard unnoticed. Cloudflare updates the
# ruleset's rules (for example the php2shell CVE-2026-109618 rules) itself.
resource "cloudflare_ruleset" "cloudflare_managed_waf" {
  zone_id     = var.cloudflare_zone_id
  name        = "Cloudflare managed WAF"
  description = "Deploy the Cloudflare Free Managed Ruleset on every zone request."
  kind        = "zone"
  phase       = "http_request_firewall_managed"

  rules = [
    {
      ref         = "execute_cloudflare_free_managed_ruleset"
      description = "Execute the Cloudflare Free Managed Ruleset"
      expression  = "true"
      action      = "execute"
      enabled     = true
      action_parameters = {
        id = "77454fe2d30c4220b5701f6fdfb893ba"
      }
    }
  ]
}

# This entry-point ruleset adds custom controls for the only tunnel hostname,
# alexa (Home Assistant's Alexa endpoints, Amazon only). Home Assistant's UI,
# Vaultwarden, and Jellyfin are LAN-only (ExternalDNS), so they have no edge
# rules.
resource "cloudflare_ruleset" "home_assistant_custom_waf" {
  zone_id     = var.cloudflare_zone_id
  name        = "Home Assistant custom WAF controls"
  description = "Free-plan custom WAF controls scoped to the tunnel hostname."
  kind        = "zone"
  phase       = "http_request_firewall_custom"

  rules = [
    {
      ref         = "home_assistant_https_only"
      description = "Block tunnel traffic on ports other than HTTPS 443"
      expression  = "${local.alexa_waf_scope} and (cf.edge.server_port ne 443)"
      action      = "block"
      enabled     = true
    },
    {
      # The ban list shares this rule to keep a Free-plan slot spare.
      # Amazon's Alexa traffic is exempt: shared AWS addresses are reported often.
      ref         = "home_assistant_unsafe_methods"
      description = "Block HTTP methods that Home Assistant never requires, and temporarily banned IPs"
      expression  = "${local.alexa_waf_scope} and ((http.request.method in {\"CONNECT\" \"TRACE\" \"TRACK\"}) or (ip.src in ${local.ip_bans_list} and not ${local.amazon_alexa_traffic}))"
      action      = "block"
      enabled     = true
    },
    {
      ref         = "home_assistant_reconnaissance_paths"
      description = "Block common source-control, secret-file, and unrelated CMS probes"
      expression  = "${local.alexa_waf_scope} and (${local.recon_paths})"
      action      = "block"
      enabled     = true
    },
    {
      ref         = "alexa_amazon_only"
      description = "Block everything on the Alexa hostname except Amazon on the Alexa directive and token endpoints"
      expression  = "${local.alexa_waf_scope} and not ${local.amazon_alexa_traffic}"
      action      = "block"
      enabled     = true
    }
  ]
}

# Temporary bans for reconnaissance probes and recent German AbuseIPDB entries,
# written only by the ip-bans CronJobs (k8s/apps/ip-bans). Leaving `items` unset
# keeps the addresses out of state and plans: the provider then never reads
# them. Never add items here or `tofu import` this list, which reads them all.
resource "cloudflare_list" "ip_bans" {
  account_id  = var.cloudflare_account_id
  name        = "homelab_ip_bans"
  description = "Temporary bans managed by the ip-bans CronJobs; items are not tracked by OpenTofu."
  kind        = "ip"
}

# Home Assistant is authenticated and stateful. Explicitly bypassing the edge
# cache prevents a future origin-header change from making any response cache
# eligible, including API and authentication responses.
resource "cloudflare_ruleset" "home_assistant_cache" {
  zone_id     = var.cloudflare_zone_id
  name        = "Home Assistant cache policy"
  description = "Never cache Home Assistant responses at the Cloudflare edge."
  kind        = "zone"
  phase       = "http_request_cache_settings"

  rules = [
    {
      ref         = "bypass_home_assistant_cache"
      description = "Bypass Cloudflare cache for every Home Assistant response"
      expression  = local.alexa_waf_scope
      action      = "set_cache_settings"
      enabled     = true
      action_parameters = {
        cache = false
      }
    }
  ]
}

# The 30-day HSTS trial ran without problems, so the lifetime is now one year.
# includeSubDomains and preload stay off because this module owns only one
# zone hostname.
resource "cloudflare_ruleset" "home_assistant_response_headers" {
  zone_id     = var.cloudflare_zone_id
  name        = "Home Assistant security response headers"
  description = "Set conservative browser security headers on Home Assistant responses."
  kind        = "zone"
  phase       = "http_response_headers_transform"

  rules = [
    {
      ref         = "home_assistant_security_headers"
      description = "Set HSTS and disable MIME content sniffing for Home Assistant"
      expression  = local.alexa_waf_scope
      action      = "rewrite"
      enabled     = true
      action_parameters = {
        headers = {
          "strict-transport-security" = {
            operation = "set"
            value     = local.hsts_header
          }
          "x-content-type-options" = {
            operation = "set"
            value     = "nosniff"
          }
        }
      }
    }
  ]
}
