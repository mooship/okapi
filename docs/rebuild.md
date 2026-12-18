# Rebuild the VM from nothing

How to recreate the whole setup in a new Google Cloud project, or after the VM is lost. Terraform and `infra/startup.sh` build everything that can be code; this page covers the steps that cannot. Keep it current: a change to `infra/` or to a manual step changes this page in the same pull request.

## What you need

- A Google Cloud project with billing, and `gcloud` signed in to an account that may create resources in it (`gcloud auth login`, then `gcloud config set project <project id>`).
- Terraform 1.17 or newer.
- A Cloudflare zone for your domain.
- A Tailscale tailnet, and its admin console.
- This repository, cloned. `infra/startup.sh` clones `github.com/mooship/okapi` onto the VM; a fork edits `REPO` there first.

## What is code and what is not

| In code | Not in code |
| --- | --- |
| VM, disk, service account, IAP firewall rule, budget, APIs (`infra/main.tf`) | The Terraform state bucket (step 1) |
| Cloudflare DNS records, Caddy's scoped token and the secret that holds it (`infra/cloudflare.tf`) | The default network's open firewall rules, which Terraform does not remove (step 1) |
| Docker, Tailscale, the clone, the deploy timer, Caddy and its env file (`infra/startup.sh`) | The Cloudflare bootstrap token Terraform runs with (step 2) |
| Gatus and Beszel containers, config and theme (`compose.yaml`, `config/`, `theme/`) | Joining the tailnet and its key expiry (step 5) |
| `BESZEL_APP_URL` in the VM's `.env` (set by `startup.sh`) | Secrets in the VM's `.env`: ntfy topic, router address, Beszel key and token (step 8) |
| | Beszel's admin account and systems, Gatus history: both live in `data/` (step 7) |
| | The branch ruleset on `main` and other GitHub settings |
| | Each device's DNS: a filtering resolver such as NextDNS may block names that resolve to a `100.x` address, so allow-list the two hostnames |

## Steps

1. **Project set-up, once.**
   ```bash
   gcloud storage buckets create gs://<project>-tfstate --location us-east1 \
     --uniform-bucket-level-access --public-access-prevention
   gcloud storage buckets update gs://<project>-tfstate --versioning
   gcloud services enable cloudresourcemanager.googleapis.com compute.googleapis.com
   gcloud compute firewall-rules delete default-allow-ssh default-allow-rdp default-allow-icmp
   ```
   A new project's `default` network allows SSH and RDP from anywhere. Deleting those rules leaves `default-allow-internal`, and Terraform adds the IAP SSH rule. If the `default` network does not exist, create it in auto mode: Terraform's firewall rule and the VM both use it.
2. **Cloudflare bootstrap token.** Create an API token with *API Tokens: Write* (user) and *DNS: Write* and *Zone: Read* on the one zone. Make it in the dashboard, or with `cf auth login` and `cf user tokens create`. Keep it in a password manager or the macOS Keychain and export it only for a run: `export CLOUDFLARE_API_TOKEN=...`. It is the one credential that can mint others; never write it to a file in the repo.
3. **Variables.** In `infra/`, copy `terraform.tfvars.example` to `terraform.tfvars` and `backend.hcl.example` to `backend.hcl` and fill them in (both are git-ignored):
   - `project_number`: `gcloud projects describe <project id> --format='value(projectNumber)'`
   - `billing_account_id`: `gcloud billing accounts list`
   - `cloudflare_zone_id`: the zone's overview page in the Cloudflare dashboard
   - `vm_name`, `gatus_hostname` and `beszel_hostname`: your choice
   - `tailnet_ip`: any placeholder for now, for example `100.64.0.1`
4. **Apply.**
   ```bash
   export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
   terraform init -backend-config=backend.hcl
   terraform plan -out=okapi.tfplan
   terraform apply okapi.tfplan
   ```
   Read the plan first: a destroy or a replacement of the VM or its disk needs a person's decision.
5. **Join the tailnet.** The boot script installs everything except this step and then waits. Wait for it to finish, then join:
   ```bash
   gcloud compute ssh <vm_name> --zone us-east1-b --tunnel-through-iap
   sudo journalctl -u google-startup-scripts -f    # until it says it finished; Ctrl-C
   sudo tailscale up --hostname=<vm_name>           # sign in with the link it prints
   tailscale ip -4
   ```
   In the Tailscale admin console, disable key expiry for the machine. Otherwise the VM drops off the tailnet after about six months and both sites go dark.
6. **Point DNS at the real address.** Put the address from step 5 in `tailnet_ip`, then `terraform plan -out=okapi.tfplan` and `terraform apply okapi.tfplan` again. On the VM, run `sudo google_metadata_script_runner startup`: Caddy starts, fetches its token from Secret Manager and asks Let's Encrypt for both certificates (about a minute). Check `sudo journalctl -u caddy`.
7. **Restore history, if you have it.** `data/` holds Gatus's history (`data.db`) and Beszel's accounts and metrics (`data/beszel/`). The deploy timer starts the containers two minutes after boot, so stop them first:
   ```bash
   cd /opt/status/gatus && sudo -u deploy docker compose down
   ```
   Copy the old `data/` folder over `/opt/status/gatus/data/` as root with `cp -a` or `rsync -a`, so owners and modes survive. Nothing backs `data/` up: if the old disk is gone, the history is gone, and Beszel needs a new admin account and the system added again.
8. **Secrets.** Edit `/opt/status/gatus/.env` as the `deploy` user (`sudo -u deploy`; keep its owner and mode 600), never in git: `NTFY_TOPIC` for alerts (README, Alerts), `TARSIER_ADDR` (the router's tailnet IP, for the Tarsier check), and `COMPOSE_PROFILES=agent`, `BESZEL_KEY` and `BESZEL_TOKEN` once the system is added in the hub (README, Host metrics). Then `sudo systemctl start okapi-deploy.service`.
9. **Check.** From a device on the tailnet, both hostnames load with a valid certificate. From outside, nothing answers on the VM's public address (ports 80, 443, 3001 and 8090 time out), and `gcloud compute firewall-rules list` shows only `allow-iap-ssh` and `default-allow-internal`.

## Things to know

- The DNS records point at `tailnet_ip`. If the VM rejoins the tailnet and gets a new address, update `tailnet_ip` and apply, or the hostnames go to the old one.
- Caddy's binary comes from the Caddy download service at a pinned version, checked for the Cloudflare module but not against a checksum: the service builds on request, so there is no stable hash to commit. The alternative is building with `xcaddy` and hosting the binary yourself.
- Caddy's token can edit every DNS record in its zone, and the VM holds it. Anything running on the VM (the `deploy` user is in the `docker` group) can also read it from Secret Manager. Use a dedicated zone if the zone ever carries sites that matter more than this one.
- The token value is in the Terraform state; keep the state bucket private.

## Day-to-day

- Change the dashboard or monitoring: a pull request to `main`; the VM deploys it within 15 minutes.
- Change the VM, DNS or Caddy: edit `infra/`, then plan and apply a saved plan. A change to `infra/startup.sh` or `infra/caddy/` reaches the running VM only after `sudo google_metadata_script_runner startup` there; the deploy timer only pulls the repo.
- Rotate Caddy's token: `terraform plan -replace=cloudflare_api_token.caddy -out=okapi.tfplan`, read it, apply it, then re-run the boot script on the VM. It is a replace, so it needs a person's approval.
- Roll back a bad deploy: revert the pull request.
- Reset the Beszel password (no email set up): `docker exec okapi-hub /beszel superuser upsert <email> <password>`, then set the same password for your user in the `/_/` admin panel (`users` collection).
