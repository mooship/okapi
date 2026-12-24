---
name: land-pr
description: "Ship a change here: branch, commit, PR, wait for CI, squash-merge when green. Use when work in this repo is finished."
---

# Land a change

1. Checks: `node scripts/build-theme.mjs --check` and `docker compose config -q`. If `infra/` changed, also `terraform -chdir=infra fmt -check` and `validate`, and try `plan` (say so if there are no credentials). Never apply: the maintainer does (AGENTS.md, "Never run").
2. Secret check on the diff: `git diff --cached` must hold no token, key, webhook URL or private hostname.
3. Branch (`feat/…`, `fix/…`, `chore/…`), commit with a Conventional Commit message and the co-author trailer.
4. Push, then `gh pr create`. The body states what changed and how it was checked. No "Generated with" line, no personal details.
5. Wait for every required check as below. If one fails, read the log and fix it on the branch.
6. When all are green: `gh pr merge --squash --match-head-commit <full head sha>`, then read the PR state to confirm it merged. Never use `--admin` or bypass a rule.
7. Delete the local and remote branch. The VM deploys the merge itself within 15 minutes (`infra/` changes reach it when the maintainer applies them, then re-runs the boot script).

## Waiting for CI

`gh pr checks <n>` is a one-shot read: it exits 0 when every check passed, 8 while one is pending and 1 on a failure. To wait, start a loop in the background (the tool's background option) with a long interval, once the first checks are listed, because a loop that starts before any check exists may end at once on the exit code:

```bash
until gh pr checks <n> --required; [ $? -ne 8 ]; do sleep 120; done
```

Read the loop's output only when it finishes, then read `gh pr checks <n>` once more for the final state. Do not poll in the foreground, and do not report while a loop is still running: stop it first.
