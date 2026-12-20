#!/usr/bin/env bash
# Stop hook: run scripts/check.sh when the tree has changes. Exit 2 makes Claude read stderr and fix.
cd "$CLAUDE_PROJECT_DIR" || exit 2
[ -z "$(git status --porcelain)" ] && exit 0
counter="${TMPDIR:-/tmp}/okapi-stop-hook-failures-$(printf %s "$CLAUDE_PROJECT_DIR" | cksum | cut -d' ' -f1)"
if bash scripts/check.sh >&2; then
  rm -f "$counter"
  exit 0
fi
n=$(( $(cat "$counter" 2>/dev/null || echo 0) + 1 ))
if [ "$n" -ge 3 ]; then
  rm -f "$counter"
  echo "Checks failed 3 times in a row; giving up so the session can end." >&2
  exit 0
fi
echo "$n" > "$counter"
echo "Checks failed" >&2
exit 2
