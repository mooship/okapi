---
name: add-health-endpoint
description: The standard recipe for adding a /health endpoint to a web project (in that project's own repo, not this one) so it can be monitored. Use when a project has no /health route, or when starting a new web project.
---

# Add `/health` to a project

Read the target repo's own `AGENTS.md`/`CLAUDE.md` first and follow its rules (tests first, coverage, lint, docs, commit style, how it ships). Then:

**Contract.** `GET` and `HEAD /health` return 200 with `{"status":"ok"}`, `Content-Type: application/json`, `Cache-Control: no-store`. Liveness only: no database, bindings, secrets, version, cookies or analytics. Other methods are not 200 (405 is fine). It must not count as a visit or write anything.

**Reach the code.** On Cloudflare Workers with static assets, add `/health` to `run_worker_first` in every mode, or the assets layer and the 404 page will answer instead. A site with no Worker code serves a static file and sets its type in `_headers`, because the file has no extension.

**Tests first.** Write the test, watch it fail, wire the route. Cover: status, headers, body, HEAD, that it answers while its dependencies are broken, and that it writes nothing.

**Ship.** Branch, PR, wait for the repo's checks, merge only when green. A merge to the default branch may deploy to production; say so afterwards. After the deploy, `curl -si https://<host>/health` to confirm it, then use `add-endpoint` here.
