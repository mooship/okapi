# Rebuild the VM from nothing

How to recreate the whole setup in a new Google Cloud project, or after the VM is lost. Terraform and `infra/startup.sh` build everything that can be code; this page covers the few steps that cannot. Keep it current: a change to `infra/` or to a manual step changes this page in the same pull request.

## What you need

- A Google Cloud project with billing, and `gcloud` signed in to an account that may create resources in it.
- Terraform 1.17 or newer.
- A Cloudflare zone for your domain, and the `cf` CLI (or the dashboard) to make one bootstrap token.
- A Tailscale tailnet.
- This repository, cloned.

## What is code and what is not

| In code | Not in code |
| --- | --- |
| VM, disk, service account, firewall, budget, APIs (`infra/main.tf`) | The Terraform state bucket (step 1) |
| Cloudflare DNS records and Caddy's scoped token, the secret that holds it (`infra/cloudflare.tf`) | The Cloudflare bootstrap token Terraform runs with (step 2) |
| Docker, Tailscale, the clone, the deploy timer, Caddy and its env file (`infra/startup.sh`) | Joining the tailnet (step 5) |
| Gatus and Beszel containers, config and theme (`compose.yaml`, `config/`, `theme/`) | Secrets in the VM's `.env`: ntfy topic, Beszel key and token (step 8) |
| `BESZEL_APP_URL` in the VM's `.env` (set by `startup.sh`) | Beszel's admin account and systems, Gatus history: both live in `data/` (step 9) |
| | The branch ruleset on `main` and other GitHub settings |
| | Each device's DNS: a filtering resolver such as NextDNS may block names that resolve to a `100.x` address, so allow-list the two hostnames |

## Steps

1. **State bucket, once per project.**
   ```bash
   gcloud storage buckets create gs://<project>-tfstate --location us-east1 \
     --uniform-bucket-level-access --public-access-prevention
   gcloud storage buckets update gs://<project>-tfstate --versioning
   gcloud services enable cloudresourcemanager.googleapis.com
   ```
2. **Cloudflare bootstrap token.** Create an API token with *API Tokens: Write* (user) and *DNS: Write* and *Zone: Read* on the one zone. Keep it in a password manager or the macOS Keychain and export it only for the run: `export CLOUDFLARE_API_TOKEN=...`. It is the one credential that can mint others; never write it to a file in the repo.
3. **Variables.** In `infra/`, copy `terraform.tfvars.example` to `terraform.tfvars` and `backend.hcl.example` to `backend.hcl` and fill them in (both are git-ignored). For a first build use any placeholder for `tailnet_ip`, for example `100.64.0.1`. Delete `infra/imports.tf`: it only adopts records that were once made by hand.
4. **Apply.**
   ```bash
   export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
   terraform init -backend-config=backend.hcl
   terraform plan -out=okapi.tfplan
   terraform apply okapi.tfplan
   ```
   Read the plan first: a destroy or a replacement of the VM or its disk needs a person's decision. The VM boots and `startup.sh` installs everything except the tailnet join, then waits.
5. **Join the tailnet.**
   ```bash
   gcloud compute ssh okapi --zone us-east1-b --tunnel-through-iap
   sudo tailscale up --hostname=okapi    # sign in with the link it prints
   tailscale ip -4
   ```
6. **Point DNS at the real address.** Put the address from step 5 in `tailnet_ip`, then plan and apply again. On the VM, run `sudo google_metadata_script_runner startup`: Caddy now starts, fetches its token from Secret Manager and asks Let's Encrypt for both certificates (about a minute). Check `sudo journalctl -u caddy`.
7. **Check.** From a device on the tailnet, both hostnames load with a valid certificate. From outside, nothing answers on the VM's public address (ports 80, 443, 3001, 8090 and 8443 refuse), and `gcloud compute firewall-rules list` shows only IAP SSH and internal traffic.
8. **Secrets.** In `/opt/status/gatus/.env` on the VM (never in git): `NTFY_TOPIC` for alerts (README, Alerts), and the Beszel `COMPOSE_PROFILES=agent`, `BESZEL_KEY` and `BESZEL_TOKEN` after you add the system in the hub (README, Host metrics). Then `sudo systemctl start okapi-deploy.service`.
9. **History.** `data/` on the VM's disk holds the Gatus history (`data.db`) and Beszel's accounts and metrics (`data/beszel/`). Nothing backs it up. To move it, stop the containers on the old VM, copy the folder across, and start them. If the old disk is gone, the history is gone: Beszel needs a new admin account and the system added again.

## Things to know

- The DNS records point at `tailnet_ip`. If the VM rejoins the tailnet and gets a new address, update `tailnet_ip` and apply, or the hostnames go to the old one.
- Caddy's binary comes from the Caddy download service at a pinned version, checked for the Cloudflare module but not against a checksum: the service builds on request, so there is no stable hash to commit. The risk is the one of any third-party build; the alternative is building with `xcaddy` and hosting the binary yourself.
- Caddy's token can edit every DNS record in its zone, and the VM holds it. Anything running on the VM (the `deploy` user is in the `docker` group) can also read it from Secret Manager. Use a dedicated zone if the zone ever carries sites that matter more than this one.
- The token value is in the Terraform state; keep the state bucket private.

## Loose ends from the first build

- Caddy ran for a short time with `--environ`, which printed the Cloudflare token it was started with into the VM's journal. The unit no longer does that. The token only edits DNS in one zone; rotate it when convenient with `terraform apply -replace=cloudflare_api_token.caddy` (a replace, so it needs a person's approval), then `sudo google_metadata_script_runner startup` on the VM.
- `data/data.db.bak-before-docs-rename` on the VM is a copy of the Gatus database from before one card's stored name was corrected by hand (Gatus keeps the name an endpoint first had). Delete it once you are happy with the dashboard.

## Day-to-day

- Change the dashboard or monitoring: a pull request to `main`; the VM deploys it within 15 minutes.
- Change the VM, DNS or Caddy: edit `infra/`, plan, review, apply a saved plan.
- Rotate Caddy's token: `terraform apply -replace=cloudflare_api_token.caddy`, then `sudo google_metadata_script_runner startup` on the VM.
- Roll back a bad deploy: revert the pull request.
- Reset the Beszel password (no email set up): `docker exec okapi-hub /beszel superuser upsert <email> <password>`, then set the same password for your user in the `/_/` admin panel (`users` collection).
