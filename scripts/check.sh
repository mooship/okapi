#!/usr/bin/env bash
# Fast checks, the same ones CI runs without Docker start-up: theme, compose, Terraform.
# Slower CI-only checks: Gatus start-up and scripts/check-theme-selectors.mjs (need a running Gatus).
set -u
cd "$(dirname "$0")/.." || exit 1
failed=()
run() {
  local name=$1; shift
  echo "== $name" >&2
  "$@" >&2 || failed+=("$name")
}
run "theme is current" node scripts/build-theme.mjs --check
if command -v docker >/dev/null 2>&1; then
  run "compose file is valid" docker compose config -q
else
  echo "skipped compose check: docker not installed" >&2
fi
if command -v terraform >/dev/null 2>&1; then
  run "terraform fmt" terraform -chdir=infra fmt -check -recursive
  [ -d infra/.terraform ] || terraform -chdir=infra init -backend=false -input=false >&2
  run "terraform validate" terraform -chdir=infra validate
else
  echo "skipped terraform checks: terraform not installed" >&2
fi
if [ ${#failed[@]} -gt 0 ]; then
  echo "FAILED: ${failed[*]}" >&2
  exit 1
fi
echo "All checks passed" >&2
