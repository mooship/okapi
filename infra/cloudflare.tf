# Tailnet-only hostnames for Gatus and the Beszel hub. The records point at a 100.x address, so
# they are DNS only (never proxied) and useless to anyone off the tailnet.
locals {
  hostnames = {
    gatus  = var.gatus_hostname
    beszel = var.beszel_hostname
  }

  # Cloudflare permission group IDs are fixed: "DNS Write" and "Zone Read".
  cloudflare_dns_write = "4755a26eedb94da69e1066d98aa820be"
  cloudflare_zone_read = "c8fed203ed3043cba015a93ad1616f1f"
}

resource "cloudflare_dns_record" "tailnet" {
  for_each = local.hostnames

  zone_id = var.cloudflare_zone_id
  name    = each.value
  type    = "A"
  content = var.tailnet_ip
  ttl     = 300
  proxied = false
  comment = "Tailnet only, served by Caddy on the ${var.vm_name} VM"
}

# Caddy's ACME DNS-01 token: DNS edit on this one zone and nothing else.
resource "cloudflare_api_token" "caddy" {
  name = "${var.vm_name} caddy acme dns-01"

  policies = [{
    effect = "allow"
    permission_groups = [
      { id = local.cloudflare_dns_write },
      { id = local.cloudflare_zone_read },
    ]
    resources = jsonencode({
      "com.cloudflare.api.account.zone.${var.cloudflare_zone_id}" = "*"
    })
  }]
}

# The VM reads the token from Secret Manager at boot. It is also in the Terraform state (a private,
# versioned bucket), which is the price of Terraform creating it.
resource "google_secret_manager_secret" "caddy_token" {
  secret_id = "${var.vm_name}-caddy-cloudflare-token"

  replication {
    auto {}
  }

  depends_on = [google_project_service.enabled]
}

resource "google_secret_manager_secret_version" "caddy_token" {
  secret      = google_secret_manager_secret.caddy_token.id
  secret_data = cloudflare_api_token.caddy.value

  # A rotated token disables the old version instead of leaving it readable.
  deletion_policy = "DISABLE"
}

resource "google_secret_manager_secret_iam_member" "vm_reads_caddy_token" {
  secret_id = google_secret_manager_secret.caddy_token.id
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.vm.member
}
