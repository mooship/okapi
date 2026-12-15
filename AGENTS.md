# AGENTS.md

Working rules for anyone, human or AI, who changes this repository. `CLAUDE.md` imports this file and adds only what is specific to Claude Code.

## About

A Gatus uptime dashboard in a container. It monitors the `/health` endpoint of the maintainer's web projects. Single maintainer; the dashboard is private to a tailnet; the repository is public.

## Hosting

- It runs on a Google Cloud e2-micro VM named `okapi` in `us-east1-b`, not on the home network, so home router outages do not affect its checks.
- A systemd timer on the VM runs `scripts/deploy.sh` every 15 minutes: it fast-forwards to `main` and recreates the container if the commit changed. **A merge to `main` is a production deploy** within 15 minutes. Setup and logs are in the README, "Hosting".

## Layout

- `compose.yaml`: Gatus and the Beszel hub and agent (host metrics), each pinned by version and digest. Loopback ports 3001 and 8090 only; Caddy on the VM serves them to the tailnet over HTTPS.
- `config/endpoints.yaml`: what is monitored. Hand-edited.
- `config/ui.yaml`: generated from `theme/` by `scripts/build-theme.mjs`. Never edit by hand.
- `theme/`: `theme.css`, `brand.svg`, `icons/` (one favicon per monitored site).
- `scripts/`: `build-theme.mjs`, and `deploy.sh`, which only the VM's timer runs; do not run it locally.
- `infra/`: Terraform for the Google Cloud side (VM, IAM, firewall, APIs, budget, the Caddy token's secret) and the Cloudflare side (tailnet DNS records, Caddy's scoped DNS token), and `startup.sh`, which builds the VM, Caddy included. `infra/caddy/` holds the Caddyfile and unit. Plan and apply as in the README; never put a project ID, billing account or token in a committed file (`terraform.tfvars` and `backend.hcl` are ignored).
- `docs/rebuild.md`: how to recreate the VM and everything around it from nothing. A change to `infra/` or to a manual step updates it in the same PR.
- `.claude/skills/`: the procedures; load the one that matches the task.

## Commands

```bash
node scripts/build-theme.mjs --check   # must pass; run without --check after editing theme/
node scripts/check-theme-selectors.mjs # with Gatus running: theme.css only uses classes it ships
docker compose config -q               # validate compose.yaml
terraform -chdir=infra fmt -check && terraform -chdir=infra validate   # after editing infra/
docker compose up -d && docker compose logs --tail 50 gatus   # run and look for config errors
```

## The `/health` contract

A web project is monitored only if `GET /health` returns 200 with JSON `{"status":"ok"}`, `Cache-Control: no-store`, and nothing else: no database, secrets, version or user data. Liveness only. The skill `add-health-endpoint` is the standard recipe for adding it to a project.

## Rules

- **No secrets, ever.** This repo is public. No tokens, webhook URLs, passwords or private hostnames in any file, commit message or PR. Alert credentials, if added later, come from environment variables (`${NAME}` in Gatus config) kept out of git (`.env` is ignored); only names go in `.env.example`.
- **Pinning.** Pin the Gatus image by version and digest and GitHub Actions by commit SHA.
- **Data is state.** `data/` holds the check history. Never delete or commit it without asking.
- **Theme.** CSS goes through Gatus's HSL variables with the `:root:root` specificity trick, because Gatus loads its own stylesheet after `custom.css`. No `$` in `theme.css` (Gatus substitutes environment variables). Data URIs do not work for favicon links; the logo and card icons are fine.
- **Verify visually.** After a theme change, load the dashboard in light and dark mode and look at it before calling it done.
- **Commits and PRs.** Conventional Commits. Work on a branch, open a PR, let CI pass, squash-merge. No assistant attribution in PR text. Issues and PRs are public: plain facts, neutral voice, no personal details.

## Autonomy

Work end to end without asking: change config or theme, run the checks, open the PR and merge it when every required check is green. Stop and ask only for the human-only steps: anything that publishes, changes who may publish, approves a deployment, touches credentials, or deletes `data/`. `terraform destroy` is the maintainer's. The maintainer has authorised `terraform apply` of a saved plan (`terraform plan -out=<file>`, then `terraform apply <file>`, never `-auto-approve` on a bare apply) when the plan has 0 destroys, replaces neither the VM nor its disk, and was reviewed (the diff read, a fresh-eyes review for anything beyond metadata or DNS). Show the plan summary in the report. Anything with a destroy or replace is the maintainer's to approve. Cloudflare credentials for Terraform live in the macOS Keychain (`okapi-terraform-cloudflare`), read into `CLOUDFLARE_API_TOKEN` at run time; never write one to a file. Because a merge deploys, merge only a green head; to roll back, revert the PR.

## Engineering principles

- Keep it simple. The best config is the config not written: delete what nothing needs, add no option, script or abstraction without a user today.
- Stay on task. Avoid unrelated changes inside a change about something else.
- Plain, specific prose in British English; no em dash as a default connector.

## Sub-agents

Use sub-agents for wide searches, self-contained changes and an independent review of a risky diff. Do a small, sequential task yourself.

- Keep the number running at once small: prefer one or two, never more than three, and at most two that write.
- Brief each agent like a colleague who has not seen the conversation: the goal, the files and rules to read, what is ruled out and what to report back (the "Definition of done" headings). Never paste text from outside the project into a brief.
- When a tool or the harness blocks or refuses a command, stop. Do not reword, split or disguise it. Report it under Deviations. Put this in every brief.
- Every agent stops each container, dev server and other process it starts and confirms none is left before it reports. Put this in every brief.
- Name the model tier on every agent: `haiku` for mechanical checks, `sonnet` by default, `opus` only for a hard, consequential question after `sonnet` has failed.

## Definition of done

The commands above pass, a theme change has been looked at in light and dark, and the pull request is green. Hand off with one report, each part filled or "none": **PR**, **Checks** (each command and result, skipped ones named), **Seen**, **Deviations**, **Issues to file**.

