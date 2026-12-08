#!/usr/bin/env bash
# Wait for a GitHub Actions run of this repo and print compile errors + test summary.
# Usage: scripts/ci-wait.sh [run-id]   (default: latest run)
ID="${1:-$(gh run list --limit 1 --json databaseId --jq '.[0].databaseId')}"
echo "run $ID"
for i in $(seq 1 90); do
  s=$(gh run view "$ID" --json status,conclusion --jq '.status+" "+(.conclusion//"-")' 2>/dev/null)
  echo "$s" | grep -q "^completed" && break
  sleep 20
done
echo "$s"
gh run view "$ID" --log 2>/dev/null \
  | sed -E 's/^[^\t]*\t[^\t]*\t[0-9T:.-]+Z //' \
  | grep -E "error:|Executed [0-9]+ tests, with|\*\* |not acquired|Test Case .* failed" \
  | grep -v "36;1m" \
  | sed -E 's|/Users/runner/work/virtuve/virtuve/native/||' \
  | sort -u | head -"${2:-90}" | cut -c1-330
