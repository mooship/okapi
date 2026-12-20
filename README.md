# Okapi

My personal uptime dashboard: [Gatus](https://github.com/TwiN/gatus) in a container, watching the `/health` endpoint of each of my web projects, plus the Beszel hub and my home router. Private to my tailnet, so it has no login.

Everything is configuration as code. What is monitored is `config/endpoints.yaml`; the look is `theme/`.

## Run it

Needs a container runtime with `docker compose`.

```bash
docker compose up -d      # start, and keep running (restart: always)
docker compose logs -f    # watch it work
docker compose down       # stop
```

The dashboard listens on `127.0.0.1:3001` only. On the VM, Caddy serves it to the tailnet on your own domain (see "Own-domain HTTPS").

## Hosting

It runs on a Google Cloud `e2-micro` VM (Debian 13, `us-east1`, 30 GB standard disk, Secure Boot on) named `okapi`. The VM accepts nothing from the public internet: the only inbound rule is SSH from Identity-Aware Proxy (`gcloud compute ssh okapi --zone us-east1-b --tunnel-through-iap`) and the dashboard and the Beszel hub are served to the tailnet by Caddy (see "Own-domain HTTPS").

A systemd timer on the VM runs `scripts/deploy.sh` every 15 minutes as the `deploy` user: it fast-forwards the clone in `/opt/status/gatus` to `main` and recreates the containers only when `config/` or `compose.yaml` changed, so a merged PR deploys itself. The VM pulls without a login, so this repository has to stay public: making it private stops deploys. To deploy straight away: `sudo systemctl start okapi-deploy.service`. Logs: `journalctl -u okapi-deploy`.

### Infrastructure as code

A full rebuild, step by step, is in [docs/rebuild.md](docs/rebuild.md).

[`infra/`](infra) is Terraform for the Google Cloud side (the VM, its service account, the IAP firewall rule, the enabled APIs, the spend alert and the secret that holds Caddy's token) and the Cloudflare side (the tailnet DNS records and Caddy's scoped token). `infra/startup.sh` runs on every boot and builds the box: Docker, Tailscale, the clone, Caddy and the deploy timer. State is in a versioned Cloud Storage bucket.

```bash
cd infra
cp terraform.tfvars.example terraform.tfvars   # project, billing account, VM name, zone and hostnames
cp backend.hcl.example backend.hcl             # state bucket
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
export CLOUDFLARE_API_TOKEN=...   # see docs/rebuild.md, step 2
terraform init -backend-config=backend.hcl
terraform plan -out=okapi.tfplan
terraform apply okapi.tfplan
```

Changing Secure Boot or the service account stops the VM briefly during an apply. Read the plan before you apply it.

## Own-domain HTTPS

Caddy on the VM serves Gatus and the Beszel hub at real hostnames on a domain you own, with Let's Encrypt certificates, reachable only over the tailnet. Gatus and the hub stay on loopback (`127.0.0.1:3001` and `:8090`); Caddy binds only the VM's Tailscale address, so nothing answers on the public IP. Certificates use the DNS-01 challenge, so no inbound port is opened.

Terraform does the Cloudflare and Google side (`infra/cloudflare.tf`): the DNS-only `A` records, a token limited to Zone:Zone:Read and Zone:DNS:Edit on the one zone, and the secret that holds it. Set `cloudflare_zone_id`, `gatus_hostname`, `beszel_hostname` and `tailnet_ip` in `terraform.tfvars`, export `CLOUDFLARE_API_TOKEN` (a token that can edit DNS on the zone and write API tokens) and apply. `infra/startup.sh` then installs Caddy (pinned, with the `caddy-dns/cloudflare` module), reads the token from Secret Manager, writes `/etc/caddy/caddy.env` (mode 640, `root:caddy`), installs `infra/caddy/`, starts Caddy and sets `BESZEL_APP_URL`. It waits until the VM has joined the tailnet. To re-run it after a change: `sudo google_metadata_script_runner startup`.

Caddy renews certificates by itself; follow it with `journalctl -u caddy`. The token and the hostnames are never in git. The token is in Secret Manager, the Terraform state and `/etc/caddy/caddy.env` on the VM; the hostnames are in your ignored `terraform.tfvars`, the VM's `.env`, public DNS and certificate-transparency logs.

## Alerts

Failures and recoveries are pushed to your phone through [ntfy.sh](https://ntfy.sh). The topic name is the only secret, so use a long random one and keep it out of git:

```bash
echo "NTFY_TOPIC=okapi-$(openssl rand -hex 16)" >> .env   # on the VM, in the clone
docker compose up -d --force-recreate gatus
```

Subscribe to that topic on the default server (`ntfy.sh`):

- **iPhone:** in the ntfy iOS app, tap **+**, enter the topic and subscribe.
- **Android:** install ntfy from [Google Play](https://play.google.com/store/apps/details?id=io.heinrich.ntfy) or [F-Droid](https://f-droid.org/packages/io.heinrich.ntfy/), tap **+**, enter the topic and subscribe. If alerts arrive late, turn off battery optimisation for ntfy. Google Play builds deliver through Firebase and need nothing more; the F-Droid build keeps its own connection, so leave its foreground notification on.

To test, run `curl -d "test" https://ntfy.sh/<topic>`. Anyone who learns the topic can read and send alerts: if it leaks, pick a new one.

## Host metrics

[Beszel](https://beszel.dev) shows the VM's own CPU, memory, swap and disk, so a failing box shows up before the sites do. The hub starts with the rest of the stack, on `127.0.0.1:8090`. Caddy serves it (see "Own-domain HTTPS"). The agent is off until the hub has issued a key, and it reads the host only: no Docker socket, no open port. Once, on the VM, open the hub, create the admin account, and choose **Add system**. Set the host to `/beszel_socket/beszel.sock`, copy the key and token it shows, then in the clone's `.env`:

```bash
COMPOSE_PROFILES=agent
BESZEL_KEY=<key>
BESZEL_TOKEN=<token>
```

`BESZEL_APP_URL` (the hub's public address, so alert links do not open `localhost`) is set in that `.env` by `infra/startup.sh`; Gatus reads it too, to check the hub at `/api/health`.

`docker compose up -d` (or the next deploy) starts the agent. The history is in `data/beszel/`, which is ignored by git. Alerts for the VM (for example memory or disk above 80%) are set in the hub; add ntfy there as `ntfy://ntfy.sh/<topic>`.

## Change what is monitored

Edit `config/endpoints.yaml`, then `docker compose restart gatus`. Every web project is checked for a 200, `status` equal to `ok` in the JSON body, a response under two seconds and a certificate valid for at least seven more days. A web project only belongs here once it serves `GET /health`; the contract is in [AGENTS.md](AGENTS.md). Two checks are not web projects:

- **Beszel hub:** its own `/api/health`, for a 200, response time and certificate expiry, so a failing Caddy certificate renewal shows up as an alert.
- **tarsier, the home router:** a TCP connection to its web port over the tailnet. Its address is `TARSIER_ADDR` in the VM's `.env`.

## Change the look

`theme/theme.css` and `theme/brand.svg` are the sources. Gatus takes its theme from a YAML string, so a small script generates `config/ui.yaml`:

```bash
node scripts/build-theme.mjs          # regenerate config/ui.yaml
node scripts/build-theme.mjs --check  # CI: fail if it is out of date
```

Site favicons on the cards are small files in `theme/icons/`, inlined into the generated CSS by `build-theme.mjs`.

## Move it to another machine

To run it on any machine with Docker: clone the repo and run `docker compose up -d`. History is the SQLite file in `data/`: stop the container, copy that folder across, then start it. To rebuild the Google Cloud VM and everything around it from nothing, follow [docs/rebuild.md](docs/rebuild.md).

## Upgrading

The image is pinned by version and digest in `compose.yaml`. Dependabot proposes upgrades weekly. See `.claude/skills/upgrade-gatus`.

## Licence

[0BSD](LICENSE): do what you like.
