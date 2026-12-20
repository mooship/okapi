---
name: verify
description: See a change to okapi working from a fresh clone, headless, with test data only. Use after changing config/, theme/, compose.yaml or scripts/ and before calling the work done.
---

# Verify a change

1. Static checks: `bash scripts/check.sh`.
2. Start Gatus with no secrets: `cp .env.example .env` if `.env` is missing (names only, leave values blank), then `docker compose up -d gatus` (on the Mac run `orbctl start` first if the daemon is down). Use `COMPOSE_PROFILES=` blank so Beszel stays off.
3. Wait for endpoints: `curl -fsS http://127.0.0.1:3001/api/v1/endpoints/statuses | jq length` must print 1 or more. Then `docker compose logs --tail 50 gatus` must show no panic, fatal or invalid config.
4. Theme change: `node scripts/check-theme-selectors.mjs`, then open http://127.0.0.1:3001 in light and dark mode and look at it.
5. Try something that should fail: add a `span[title="x"]` line to `theme/theme.css` with no matching endpoint, run `node scripts/build-theme.mjs --check`, confirm it fails, then revert it.
6. Show the command output in the report, then `docker compose down` and confirm nothing listens on port 3001.

Never touch `data/` and never run `scripts/deploy.sh`.
