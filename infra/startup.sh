#!/bin/bash
# Runs as root on every boot, so it must be idempotent. Builds the VM from Debian 13: Docker,
# Tailscale, a clone of this repo, Caddy for tailnet HTTPS and the deploy timer. Joining the tailnet
# is manual (README); Caddy waits for it.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

REPO=https://github.com/mooship/okapi.git
HOME_DIR=/opt/status # the name from before the rename to Okapi; moving it would mean re-cloning
CLONE=$HOME_DIR/gatus
NAME=$(curl -fsS -H 'Metadata-Flavor: Google' \
  http://metadata.google.internal/computeMetadata/v1/instance/attributes/tailscale-hostname)

install -d -m 0755 /etc/apt/keyrings

if ! command -v docker >/dev/null; then
  curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
    >/etc/apt/sources.list.d/docker.list
  apt-get update -qq
  apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-compose-plugin git
fi
# 1 GB of RAM: swap keeps the OOM killer off the monitor.
if [ ! -f /swapfile ]; then
  fallocate -l 1G /swapfile && chmod 600 /swapfile && mkswap -q /swapfile
fi
grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >>/etc/fstab
swapon -a

if [ ! -f /etc/docker/daemon.json ]; then
  echo '{"log-driver":"json-file","log-opts":{"max-size":"10m","max-file":"3"}}' >/etc/docker/daemon.json
  systemctl restart docker
fi

if ! command -v tailscale >/dev/null; then
  . /etc/os-release
  curl -fsSL "https://pkgs.tailscale.com/stable/debian/$VERSION_CODENAME.noarmor.gpg" -o /usr/share/keyrings/tailscale-archive-keyring.gpg
  curl -fsSL "https://pkgs.tailscale.com/stable/debian/$VERSION_CODENAME.tailscale-keyring.list" -o /etc/apt/sources.list.d/tailscale.list
  apt-get update -qq
  apt-get install -y -qq tailscale
fi

id deploy >/dev/null 2>&1 || useradd --system --create-home --home-dir "$HOME_DIR" --shell /usr/sbin/nologin --groups docker deploy
[ -d "$CLONE/.git" ] || runuser -u deploy -- git clone -q "$REPO" "$CLONE"

# `tailscale serve` needs operator rights for a non-root user.
tailscale set --operator=deploy 2>/dev/null || true
if ! tailscale status >/dev/null 2>&1; then
  echo "Not on the tailnet yet: run 'sudo tailscale up --hostname=$NAME'." >&2
fi

cat >/etc/systemd/system/okapi-deploy.service <<UNIT
[Service]
Type=oneshot
User=deploy
SupplementaryGroups=docker
ExecStart=$CLONE/scripts/deploy.sh
UNIT
cat >/etc/systemd/system/okapi-deploy.timer <<'UNIT'
[Timer]
OnBootSec=2min
OnUnitActiveSec=15min
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now okapi-deploy.timer

# --- Caddy: tailnet-only HTTPS on our own hostnames (README, Own-domain HTTPS) ---
# Pinned. The stock package lacks the Cloudflare DNS module, so use the download service's build.
CADDY_VERSION=v2.11.9
CADDY_DNS_CLOUDFLARE=v0.2.4
caddy_upgraded=0
META=http://metadata.google.internal/computeMetadata/v1
meta() { curl -fsS -H 'Metadata-Flavor: Google' "$META/$1"; }

if ! /usr/local/bin/caddy version 2>/dev/null | grep -q "^$CADDY_VERSION "; then
  curl -fsSL -o /usr/local/bin/caddy.new \
    "https://caddyserver.com/api/download?os=linux&arch=$(dpkg --print-architecture)&version=$CADDY_VERSION&p=github.com/caddy-dns/cloudflare@$CADDY_DNS_CLOUDFLARE"
  chmod 0755 /usr/local/bin/caddy.new
  MODULES=$(/usr/local/bin/caddy.new list-modules)
  grep -q '^dns.providers.cloudflare$' <<<"$MODULES"
  mv /usr/local/bin/caddy.new /usr/local/bin/caddy
  caddy_upgraded=1
fi
id caddy >/dev/null 2>&1 || useradd --system --home-dir /var/lib/caddy --shell /usr/sbin/nologin caddy

if tailscale status >/dev/null 2>&1; then
  GATUS_HOST=$(meta instance/attributes/gatus-hostname)
  BESZEL_HOST=$(meta instance/attributes/beszel-hostname)
  SECRET=$(meta instance/attributes/caddy-token-secret)
  PROJECT=$(meta project/project-id)
  ACCESS=$(meta instance/service-accounts/default/token | python3 -c 'import json,sys;print(json.load(sys.stdin)["access_token"])')
  # The bearer token goes in on stdin, not argv, so it never shows in `ps`.
  CF_API_TOKEN=$(curl -fsS --config - \
    "https://secretmanager.googleapis.com/v1/projects/$PROJECT/secrets/$SECRET/versions/latest:access" \
    <<<"header = \"Authorization: Bearer $ACCESS\"" |
    python3 -c 'import base64,json,sys;print(base64.b64decode(json.load(sys.stdin)["payload"]["data"]).decode(),end="")')

  TAILNET_IP=$(tailscale ip -4 | head -n1)
  [ -n "$TAILNET_IP" ] && [ -n "$CF_API_TOKEN" ]

  install -d -m 0755 /etc/caddy
  (
    umask 077
    printf 'CF_API_TOKEN=%s\nTAILNET_IP=%s\nGATUS_HOST=%s\nBESZEL_HOST=%s\n' \
      "$CF_API_TOKEN" "$TAILNET_IP" "$GATUS_HOST" "$BESZEL_HOST" >/etc/caddy/caddy.env.new
  )
  chown root:caddy /etc/caddy/caddy.env.new && chmod 0640 /etc/caddy/caddy.env.new

  changed=$caddy_upgraded
  put() { # put <source> <destination>: replace only on change
    if ! cmp -s "$1" "$2"; then install -m "${3:-0644}" -o root -g "${4:-root}" "$1" "$2"; changed=1; fi
  }
  put /etc/caddy/caddy.env.new /etc/caddy/caddy.env 0640 caddy
  rm -f /etc/caddy/caddy.env.new
  put "$CLONE/infra/caddy/Caddyfile" /etc/caddy/Caddyfile
  put "$CLONE/infra/caddy/caddy.service" /etc/systemd/system/caddy.service
  systemctl daemon-reload
  systemctl enable caddy >/dev/null 2>&1
  if [ "$changed" = 1 ]; then systemctl restart caddy; else systemctl start caddy; fi
  sleep 3
  systemctl is-active --quiet caddy || echo "Caddy is not running: see 'journalctl -u caddy'." >&2

  # Links in Beszel alerts point at the hub's real address. Recreate it only when that changes.
  ENV_FILE=$CLONE/.env
  WANT="BESZEL_APP_URL=https://$BESZEL_HOST"
  if ! grep -qxF "$WANT" "$ENV_FILE" 2>/dev/null; then
    (
      umask 077
      { grep -v '^BESZEL_APP_URL=' "$ENV_FILE" 2>/dev/null || true; echo "$WANT"; } >"$ENV_FILE.new"
    )
    chown deploy: "$ENV_FILE.new"
    mv "$ENV_FILE.new" "$ENV_FILE"
    (cd "$CLONE" && runuser -u deploy -- docker compose up -d) || true
  fi
else
  echo "Not on the tailnet yet: Caddy is installed but not started." >&2
fi
