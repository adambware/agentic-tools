#!/usr/bin/env bash
# Contract checks for plugins/test-review. The plugin is Markdown only, so these
# pin the promises its skills make rather than running a script.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="$ROOT/plugins/test-review"
MARKET="$ROOT/.claude-plugin/marketplace.json"
PR="$PLUGIN/skills/pr/SKILL.md"
PLAN="$PLUGIN/skills/plan/SKILL.md"

fail() {
  printf 'not ok - %s\n' "$1" >&2
  shift
  while [ "$#" -gt 0 ]; do printf '  %s\n' "$1" >&2; shift; done
  exit 1
}
ok() { printf 'ok - %s\n' "$1"; }

command -v jq >/dev/null 2>&1 || fail "jq is required to run test-review tests"

# --- manifests
jq empty "$MARKET" "$PLUGIN/.claude-plugin/plugin.json" || fail "manifests parse"
[ "$(jq -r .name "$PLUGIN/.claude-plugin/plugin.json")" = test-review ] || fail "plugin name"
grep -q '^name: pr$' "$PR" || fail "pr skill name"
grep -q '^name: plan$' "$PLAN" || fail "plan skill name"
ok "manifests and skill names"

for old in pr-test-reviewer test-plan-explorer; do
  target="$(jq -r --arg o "$old" '.renames[$o] // ""' "$MARKET")"
  [ "$target" = test-review ] || fail "$old is renamed to test-review" "got: $target"
  jq -e --arg t "$target" 'any(.plugins[]; .name == $t)' "$MARKET" >/dev/null ||
    fail "rename target $target is in plugins"
  [ ! -e "$ROOT/plugins/$old" ] || fail "plugins/$old is gone"
done
ok "renames"

# --- shared references
for skill in "$PR" "$PLAN"; do
  # shellcheck disable=SC2016
  paths="$(grep -oE '\$\{CLAUDE_PLUGIN_ROOT\}/[A-Za-z0-9_./-]+' "$skill" | sort -u)"
  [ -n "$paths" ] || fail "no plugin-root paths in $skill"
  while IFS= read -r p; do
    [ -f "$PLUGIN/${p#*\}/}" ] || fail "path named in a skill exists" "$skill: $p"
  done <<PATHS
$paths
PATHS
  # What is left once the plugin-root form is removed is a bare, broken path.
  if sed 's#${CLAUDE_PLUGIN_ROOT}/reference/##g' "$skill" | grep -n 'reference/'; then
    fail "bare reference/ path in $skill"
  fi
done
ok "reference paths resolve"

if grep -rnE 'Phase [0-9]' "$PLUGIN/reference"; then
  fail "shared references name no phase, since the two skills number them differently"
fi
ok "shared references are phase-free"

# --- pr skill contract
for outcome in 'Proven' 'Not proven' 'Inconclusive' 'Not run'; do
  grep -qF "| **$outcome** |" "$PR" || fail "pr skill defines the outcome: $outcome"
done
grep -F '| **Not proven** |' "$PR" | grep -qF '| Blocker |' || fail "Not proven is a Blocker"
for outcome in 'Inconclusive' 'Not run'; do
  grep -F "| **$outcome** |" "$PR" | grep -qF 'Never a Blocker by itself' ||
    fail "$outcome is never a Blocker by itself"
done
grep -F '| **Inconclusive** |' "$PR" | grep -qF '#[cfg(test)]' || fail "inline-test rule"
ban="$(grep -F "in the user's tree" "$PR" | grep -F 'Never run' || true)"
for cmd in 'git stash' 'git checkout' 'git reset' 'gh pr checkout'; do
  case "$ban" in *"\`$cmd\`"*) ;; *) fail "pr skill bans $cmd in the user's tree" ;; esac
done
grep -q '^allowed-tools:' "$PR" "$PLAN" && fail "skills must not pre-approve tools"
ok "pr skill run-evidence contract"

# --- old names
stray="$(cd "$ROOT" && grep -rnE --exclude-dir=.git --exclude-dir=node_modules \
  'pr-test-reviewer|test-plan-explorer' . |
  grep -vE '^\./(CHANGELOG\.md|tests/test-review-test\.sh):' |
  grep -vE '^\./\.claude-plugin/marketplace\.json:[0-9]+: *"(pr-test-reviewer|test-plan-explorer)": "test-review",?$' |
  grep -vE '^\./plugins/test-review/README\.md:[0-9]+:Renamed from ' || true)"
[ -z "$stray" ] || fail "old plugin names outside renames, changelog and migration line" "$stray"
ok "old names"

printf 'all test-review tests passed\n'
