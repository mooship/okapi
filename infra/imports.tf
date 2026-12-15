# The records and the token's first life were made by hand with the Cloudflare CLI. These adopt the
# records so the first apply does not collide with them. Safe to delete once applied.
import {
  to = cloudflare_dns_record.tailnet["gatus"]
  id = "${var.cloudflare_zone_id}/c64e333cfa94168d8412077cf2329376"
}

import {
  to = cloudflare_dns_record.tailnet["beszel"]
  id = "${var.cloudflare_zone_id}/af75f7bdcdeab6d229cbc6a430abb768"
}
