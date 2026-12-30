#!/usr/bin/env bash
# eval-setup.sh: lay out fresh planted-bug eval runs. Calls no model.
#
#   bash plugins/nightshift/scripts/eval-setup.sh <new-dir> [runs=3]
#
# Creates <new-dir>/engine      the committed engine, without examples/ (the answer key)
#         <new-dir>/novudesk-N  one fresh git repo per run, copied from eval/target
#         <new-dir>/ops         an ops home listing those repos
# and prints the commands to run and score them. Refuses an existing directory: a
# second run in a used copy scores differently.
set -euo pipefail

die() { printf 'eval-setup: %s\n' "$*" >&2; exit 2; }

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  die "usage: eval-setup.sh <new-dir> [runs]"
fi
RUNS=${2:-3}
case $RUNS in '' | *[!0-9]* | 0*) die "runs must be a positive number, got \"$RUNS\"" ;; esac
[ ! -e "$1" ] || die "$1 already exists; use a new directory"

PLUGIN=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
ROOT=$(git -C "$PLUGIN" rev-parse --show-toplevel) || die "run this from a git checkout of agentic-tools"
COMMIT=$(git -C "$ROOT" rev-parse HEAD)
# Every score is published against a commit, so what runs must be that commit.
[ -z "$(git -C "$ROOT" status --porcelain -- plugins/nightshift)" ] ||
  die "plugins/nightshift has uncommitted changes; commit or stash them first"

mkdir -p "$1"
DIR=$(cd -- "$1" && pwd)
mkdir "$DIR/engine" "$DIR/ops"

# Only what a run loads. No examples/, src/ or docs/: those hold or describe the key.
git -C "$ROOT" archive "$COMMIT" -- \
  plugins/nightshift/.claude-plugin plugins/nightshift/agents plugins/nightshift/bin \
  plugins/nightshift/hooks plugins/nightshift/schemas plugins/nightshift/package.json \
  plugins/nightshift/nightshift.workflow.js |
  tar -xf - -C "$DIR/engine" --strip-components=2
printf '%s\n' "$COMMIT" >"$DIR/engine/COMMIT"

echo "repos:" >"$DIR/ops/config.yml"
i=1
while [ "$i" -le "$RUNS" ]; do
  repo="$DIR/novudesk-$i"
  cp -R "$PLUGIN/examples/novudesk/eval/target" "$repo"
  git -C "$repo" init -q
  git -C "$repo" add -A
  # A neutral message: the reviewer can read this repo's files, .git included.
  git -C "$repo" -c user.name=NovuDesk -c user.email=dev@novudesk.example \
    -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm "Initial commit"
  printf '  - path: "%s"\n    lanes: [security]\n    name: novudesk-%s\n' "$repo" "$i" >>"$DIR/ops/config.yml"
  i=$((i + 1))
done

"$DIR/engine/bin/ns" status --ops "$DIR/ops"

# These variables would change the billing, the models, the engine or the date.
printf '\nReady. Start one run at a time:\n\n'
i=1
while [ "$i" -le "$RUNS" ]; do
  printf 'env -u ANTHROPIC_API_KEY -u CLAUDE_CODE_SUBAGENT_MODEL -u NIGHTSHIFT_ENGINE -u NIGHTSHIFT_TODAY "%s/engine/bin/ns" run novudesk-%s security --no-open --ops "%s/ops"\n\n' "$DIR" "$i" "$DIR"
  i=$((i + 1))
done
printf 'Score what has finished, at any point:\n\nnode "%s/scripts/eval-results.mjs" "%s"\n' "$PLUGIN" "$DIR"
