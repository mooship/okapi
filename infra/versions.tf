terraform {
  required_version = ">= 1.17"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.12"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.30"
    }
  }

  # Bucket comes from backend.hcl (git-ignored): terraform init -backend-config=backend.hcl
  backend "gcs" {
    prefix = "status" # the name from before the rename to Okapi; changing it would orphan the state
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone

  # The Billing Budgets API bills quota to a project, not to the caller.
  user_project_override = true
  billing_project       = var.project_id
}

# Reads CLOUDFLARE_API_TOKEN from the environment (README, Infrastructure as code).
provider "cloudflare" {}
