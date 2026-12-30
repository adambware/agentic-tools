#!/bin/bash
# review-code.sh: two independent reviews of the current branch, including
# uncommitted and untracked work.
#
# Usage: review-code.sh <plugin data dir> [base]
#
# Prints both reviews. Changes nothing in the repository.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)" || exit 1

die() {
  printf 'ERROR: %s\n' "$1" >&2
  exit 1
}

[ -z "${SECOND_OPINION_CHILD:-}" ] || die "already running inside a second-opinion review."
[ -n "${1:-}" ] || die "usage: review-code.sh <plugin data dir> [base]"
DATA="$1"
BASE="${2:-}"

# shellcheck source=lib.sh
. "$HERE/lib.sh"

# Keep read commands from rewriting the user's index.
export GIT_OPTIONAL_LOCKS=0

TOP="$(git rev-parse --show-toplevel 2>/dev/null)" && [ -n "$TOP" ] || die "not inside a git working tree."
mkdir -p "$DATA" 2>/dev/null && DATA="$(cd "$DATA" && pwd)" || die "cannot write to $1."
cd "$TOP" || die "cannot open $TOP."
git rev-parse --verify --quiet HEAD >/dev/null || die "this repository has no commits yet."

is_commit() { git rev-parse --verify --quiet "$1^{commit}" >/dev/null 2>&1; }

if [ -n "$BASE" ]; then
  case "$BASE" in -*) die "'$BASE' is not a branch or commit." ;; esac
  if ! is_commit "$BASE"; then
    is_commit "refs/remotes/origin/$BASE" || die "base '$BASE' was not found. Pass a branch, tag or commit that exists here."
    BASE="origin/$BASE"
  fi
else
  for ref in refs/heads/main refs/heads/master \
    refs/remotes/origin/HEAD refs/remotes/origin/main refs/remotes/origin/master; do
    if is_commit "$ref"; then
      BASE="${ref#refs/heads/}"
      BASE="${BASE#refs/remotes/}"
      break
    fi
  done
  [ -n "$BASE" ] || die "no main or master branch found. Pass the base branch as an argument."
fi

FROM="$(git merge-base "$BASE" HEAD 2>/dev/null)" || die "'$BASE' and HEAD have no common history."
BRANCH="$(git symbolic-ref --quiet --short HEAD)" || BRANCH="detached HEAD at $(git rev-parse --short HEAD)"

so_prune "$DATA"
RUN="$(so_new_run "$DATA/runs")" || die "cannot write to $DATA/runs."
DIFF="$RUN/changes.diff"
quit() {
  rm -rf "$RUN"
  die "$1"
}

gdiff() { git -c core.quotepath=off diff --no-color --no-ext-diff --no-textconv "$@"; }

# Merge-base to working tree: commits, staged and unstaged work in one diff.
gdiff "$FROM" -- > "$DIFF" || quit "git diff failed."

UNTRACKED=0
SKIPPED=""
while IFS= read -r -d '' f; do
  if [ -d "$f" ] && [ ! -L "$f" ]; then
    SKIPPED="$SKIPPED
  - $f (nested repository)"
  elif [ ! -L "$f" ] && [ -n "$(find "./$f" -prune -size +1024k 2>/dev/null)" ]; then
    SKIPPED="$SKIPPED
  - $f (over 1 MB)"
  else
    # Exits 1 when the files differ, which is always.
    gdiff --no-index -- /dev/null "$f" >> "$DIFF"
    [ "$?" -le 1 ] || quit "git diff failed on the untracked file $f."
    UNTRACKED=$((UNTRACKED + 1))
  fi
done < <(git ls-files --others --exclude-standard -z)

count() { wc -l | tr -d ' '; }
{
  printf 'Branch: %s\nBase: %s (from %s)\n' "$BRANCH" "$BASE" "$(git rev-parse --short "$FROM")"
  printf 'Included: %s commit(s), %s staged file(s), %s unstaged file(s), %s untracked file(s)\n' \
    "$(git rev-list --count "$FROM..HEAD")" \
    "$(git diff --cached --name-only | count)" \
    "$(git diff --name-only | count)" \
    "$UNTRACKED"
  [ -z "$SKIPPED" ] || printf 'Not reviewed, untracked:%s\n' "$SKIPPED"
} > "$RUN/scope.txt"
cat "$RUN/scope.txt"

if [ ! -s "$DIFF" ]; then
  rm -rf "$RUN"
  echo "Nothing to review."
  exit 0
fi

git log --no-color --format='%h %s' "$FROM..HEAD" > "$RUN/commits.txt"

cat > "$RUN/prompt.txt" <<PROMPT
You are a senior staff engineer reviewing a code change.

- The change, as a diff of $(count < "$DIFF") lines: $DIFF
  If it is too long for one read, read it in parts until you have read all of it.
- What it covers: $RUN/scope.txt
- Its commits, if any: $RUN/commits.txt

The current directory is the repository with the change applied. Do not review the diff in
isolation: read the code around it, its callers and its tests. Read CLAUDE.md and AGENTS.md if
they exist, because they were not loaded for you.

Look for bugs and logic errors, security problems, missing error handling at system boundaries,
broken interfaces, performance problems that matter, behaviour that needs a test and has none,
and departures from the repository's conventions.

For each finding give file:line, a severity (must-fix, should-fix or nit), what goes wrong and in
which case, and a suggested fix. Put the most serious first. If the change is sound, say so and
do not invent findings. Do not change any files. Reply with the review only.
PROMPT

so_review "$RUN" "${SECOND_OPINION_DEADLINE:-570}"
rm -f "$RUN/prompt.txt"

if [ "$SO_CLAUDE_OK" = 0 ] && [ "$SO_CODEX_OK" = 0 ]; then
  quit "both reviewers failed, so nothing was reviewed. Claude: $SO_CLAUDE_WHY. Codex: $SO_CODEX_WHY."
fi

show() {
  printf '\n## %s review\n\n' "$1"
  if [ "$2" = 1 ]; then
    cat "$RUN/$3"
    printf '\n'
  else
    printf 'FAILED: %s\n' "$4"
  fi
}
show Claude "$SO_CLAUDE_OK" claude.md "$SO_CLAUDE_WHY"
show Codex "$SO_CODEX_OK" codex.md "$SO_CODEX_WHY"

cat <<DONE

---
Files from this run: $RUN

Triage the findings for the user. Check each one against the code, merge duplicates, and drop false
positives with a reason. Then list what is left as must-fix, should-fix and nit. If a reviewer
failed, say so. Do not edit any files unless the user asks.
DONE
