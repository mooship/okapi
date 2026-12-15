locals {
  services = [
    "compute.googleapis.com",
    "iam.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "iap.googleapis.com",
    "billingbudgets.googleapis.com",
    "recommender.googleapis.com",
    "secretmanager.googleapis.com",
  ]
}

resource "google_project_service" "enabled" {
  for_each = toset(local.services)

  service            = each.value
  disable_on_destroy = false
}

# Logs and metrics roles only, not the default compute account's Editor.
resource "google_service_account" "vm" {
  account_id   = "${var.vm_name}-vm"
  display_name = "${var.vm_name} VM"

  depends_on = [google_project_service.enabled]
}

resource "google_project_iam_member" "vm" {
  for_each = toset(["roles/logging.logWriter", "roles/monitoring.metricWriter"])

  project = var.project_id
  role    = each.value
  member  = google_service_account.vm.member
}

# No inbound rule from the internet: SSH only through Identity-Aware Proxy.
resource "google_compute_firewall" "iap_ssh" {
  name      = "allow-iap-ssh"
  network   = "default"
  direction = "INGRESS"

  source_ranges = ["35.235.240.0/20"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  depends_on = [google_project_service.enabled]
}

resource "google_compute_instance" "vm" {
  name         = var.vm_name
  machine_type = "e2-micro" # the always-free size, in us-east1
  zone         = var.zone

  allow_stopping_for_update = true

  # data/ lives on the boot disk. To tear down on purpose, set false and apply first.
  deletion_protection = true

  boot_disk {
    auto_delete = true

    initialize_params {
      image = "debian-cloud/debian-13"
      size  = 30
      type  = "pd-standard" # standard persistent disk, free up to 30 GB
    }
  }

  network_interface {
    network = "default"

    # Needed to reach GitHub and the registry (no NAT). Nothing listens on it.
    access_config {}
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  service_account {
    email  = google_service_account.vm.email
    scopes = ["cloud-platform"]
  }

  # Not metadata_startup_script: it is not read back on import and would force a replacement.
  metadata = {
    startup-script     = file("${path.module}/startup.sh")
    tailscale-hostname = var.vm_name
    gatus-hostname     = var.gatus_hostname
    beszel-hostname    = var.beszel_hostname
    caddy-token-secret = google_secret_manager_secret.caddy_token.secret_id
  }

  lifecycle {
    # The disk predates this config; do not rebuild for drift.
    ignore_changes = [boot_disk[0].initialize_params]
  }

  depends_on = [google_project_service.enabled, google_project_iam_member.vm]
}

# Spend should be zero.
resource "google_billing_budget" "any_spend" {
  billing_account = var.billing_account_id
  display_name    = "Okapi: any spend"

  budget_filter {
    projects               = ["projects/${var.project_number}"]
    calendar_period        = "MONTH"
    credit_types_treatment = "INCLUDE_ALL_CREDITS"
  }

  amount {
    specified_amount {
      currency_code = "USD"
      units         = tostring(var.budget_usd)
    }
  }

  threshold_rules {
    threshold_percent = 0.5
  }

  threshold_rules {
    threshold_percent = 1.0
  }

  depends_on = [google_project_service.enabled]
}
