#!/bin/sh
# Configures the GitHub repository so the CI checks are enforced:
#   - a ruleset on the default branch: required CI checks, no force push,
#     no deletion (changes then land through pull requests with green CI),
#   - private vulnerability reporting (SECURITY.md points there),
#   - Dependabot alerts and security updates,
#   - delete head branches after merge.
# Idempotent: run it again after changing the list of checks.
#
# Usage: scripts/github-setup.sh [owner/repo]   (needs gh, logged in as a repo admin)
set -eu

repo=${1:-zutibor/ssh-pq}
ruleset_name='main: required checks'

# Job names from .github/workflows/ci.yml; keep in sync with it.
checks='Lint
Test (ubuntu-24.04)
Test (ubuntu-22.04)
Test (macos-15)
Docker check'

command -v gh >/dev/null 2>&1 || {
  echo "github-setup: the GitHub CLI (gh) is required" >&2
  exit 1
}
gh repo view "$repo" --json name >/dev/null || {
  echo "github-setup: cannot access $repo; create and push it first" >&2
  exit 1
}

# 15368 is the GitHub Actions app: only results reported by Actions count.
contexts=$(printf '%s\n' "$checks" | awk '
  { printf "%s{\"context\": \"%s\", \"integration_id\": 15368}", (NR > 1 ? ", " : ""), $0 }')

body=$(
  cat <<JSON
{
  "name": "$ruleset_name",
  "target": "branch",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": true,
        "do_not_enforce_on_create": true,
        "required_status_checks": [ $contexts ]
      }
    }
  ]
}
JSON
)

id=$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$ruleset_name\") | .id")
if [ -n "$id" ]; then
  printf '%s' "$body" | gh api -X PUT "repos/$repo/rulesets/$id" --input - >/dev/null
  echo "updated ruleset '$ruleset_name'"
else
  printf '%s' "$body" | gh api -X POST "repos/$repo/rulesets" --input - >/dev/null
  echo "created ruleset '$ruleset_name'"
fi

gh api -X PUT "repos/$repo/private-vulnerability-reporting" >/dev/null
echo "enabled private vulnerability reporting"
gh api -X PUT "repos/$repo/vulnerability-alerts" >/dev/null
gh api -X PUT "repos/$repo/automated-security-fixes" >/dev/null
echo "enabled Dependabot alerts and security updates"
gh repo edit "$repo" --delete-branch-on-merge >/dev/null
echo "enabled delete branch on merge"

echo
echo "Required checks on the default branch of $repo:"
printf '%s\n' "$checks" | sed 's/^/  /'
