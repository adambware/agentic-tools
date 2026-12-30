#!/bin/bash
# Behaviour tests for plugins/second-opinion. No model is called: stand-in
# `claude` and `codex` commands are the only ones on PATH.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN="$ROOT/plugins/second-opinion"

if ! command -v jq >/dev/null 2>&1; then
  printf 'not ok - jq is required to run second-opinion tests\n' >&2
  exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/second-opinion-test.XXXXXX")"
WORK="$(cd "$WORK" && pwd -P)"
cleanup() {
  if [ "${KEEP_TMP:-0}" = 1 ]; then
    printf '# kept %s\n' "$WORK"
  else
    rm -rf "$WORK"
  fi
}
trap cleanup EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  shift
  while [ "$#" -gt 0 ]; do printf '  %s\n' "$1" >&2; shift; done
  exit 1
}
ok() { printf 'ok - %s\n' "$1"; }
eq() { [ "$1" = "$2" ] || fail "$3" "want: $1" "got:  $2"; }
has() { grep -Fq -- "$1" "$2" || fail "$3" "missing: $1" "in: $(head -c 1500 "$2")"; }
hasnt() { if grep -Fq -- "$1" "$2"; then fail "$3" "found: $1" "file: $2"; fi; }

# --- Setup --------------------------------------------------------------------

# PATH holds wrappers for exactly these tools, so a real claude or codex can
# never run and a new dependency shows up as a failure.
TOOLS="$WORK/tools"
STUBS="$WORK/stubs"
mkdir -p "$TOOLS" "$STUBS"
for t in git jq cat cp cut date dirname find grep head ls mkdir mktemp rm sed sleep sort tail touch tr wc \
  shasum sha256sum cksum; do
  p="$(command -v "$t" || true)"
  [ -n "$p" ] || continue
  # The tool itself gets the original PATH, in case it is a shim that looks up the real one.
  printf '#!/bin/bash\nPATH="%s" exec "%s" "$@"\n' "$PATH" "$p" > "$TOOLS/$t"
  chmod +x "$TOOLS/$t"
done

cat > "$STUBS/claude" <<'STUB'
#!/bin/bash
# Stand-in reviewer, used as both claude and codex. It records its arguments
# and prompt, copies the file it was told to review, then acts as told.
me="${0##*/}"
n="$(mktemp -d "$STUB_LOG/$me.XXXXXX")"
printf '%s\n' "$@" > "$n/argv"
printf '%s' "${SECOND_OPINION_CHILD:-}" > "$n/child"
pwd -P > "$n/cwd"
cat > "$n/prompt"
target="$(sed -n 's/^.*: \(\/.*\/\(plan\.md\|changes\.diff\)\)$/\1/p' "$n/prompt" | head -n 1)"
[ -n "$target" ] || target="$(grep -oE '/.*/(plan\.md|changes\.diff)$' "$n/prompt" | head -n 1)"
cat "$target" > "$n/target"
out=/dev/stdout
if [ "$me" = codex ]; then
  while [ "$#" -gt 0 ]; do
    if [ "$1" = -o ]; then out="$2"; fi
    shift
  done
  mode="${CODEX_STUB:-ok}"
else
  mode="${CLAUDE_STUB:-ok}"
fi
echo "progress: $(cat "$target" | head -c 200)" >&2
case "$mode" in
  ok) echo "REVIEW-BY-$me" > "$out" ;;
  long) { echo "REVIEW-BY-$me"; head -c 20000 /dev/zero | tr '\0' 'x'; } > "$out" ;;
  empty) echo "  " > "$out" ;;
  fail) echo "partial" > "$out"; echo "$me broke" >&2; exit 3 ;;
  hang) sleep 300 & echo "$! $$" > "$n/pids"; echo "partial" > "$out"; wait ;;
esac
STUB
cp "$STUBS/claude" "$STUBS/codex"
chmod +x "$STUBS/claude" "$STUBS/codex"

SAFE_PATH="$STUBS:$TOOLS"
export HOME="$WORK/home"
export STUB_LOG="$WORK/log"
export GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=T GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=T GIT_COMMITTER_EMAIL=t@example.com
unset CLAUDE_PLUGIN_OPTION_PLAN_REVIEW SECOND_OPINION_CHILD SECOND_OPINION_DEADLINE CLAUDE_PLUGIN_DATA
mkdir -p "$HOME"

OUT="$WORK/out"
ERR="$WORK/err"
RC=0

fresh() {
  rm -rf "$STUB_LOG" "$WORK/data" "$WORK/scratch"
  mkdir -p "$STUB_LOG" "$WORK/data" "$WORK/scratch"
}
runs() { find "$STUB_LOG" -mindepth 1 -maxdepth 1 -name "${1:-*}.*" | wc -l | tr -d ' '; }

make_repo() {
  rm -rf "$WORK/repo"
  git init -q "$WORK/repo"
  git -C "$WORK/repo" symbolic-ref HEAD "refs/heads/${1:-main}"
  echo base > "$WORK/repo/file.txt"
  echo ignored.txt > "$WORK/repo/.gitignore"
  git -C "$WORK/repo" add -A
  git -C "$WORK/repo" commit -qm base
}

# input <session> <prompt id or ""> <plan> [scratchpad dir]
input() {
  jq -n --arg s "$1" --arg p "$2" --arg plan "$3" --arg d "${4:-}" --arg cwd "$WORK/repo" '
    {session_id: $s, cwd: $cwd, hook_event_name: "PreToolUse", tool_name: "ExitPlanMode",
     tool_input: {plan: $plan}}
    + (if $p != "" then {prompt_id: $p} else {} end)
    + (if $d != "" then {scratchpad_dir: $d} else {} end)'
}
HOOK="$PLUGIN/scripts/plan-hook.sh"
SETTING=true
hook() {
  RC=0
  input "$@" | (
    cd "$WORK/repo"
    [ "$SETTING" = unset ] || export CLAUDE_PLUGIN_OPTION_PLAN_REVIEW="$SETTING"
    CLAUDE_PLUGIN_DATA="$WORK/data" PATH="$SAFE_PATH" "$HOOK"
  ) > "$OUT" 2> "$ERR" || RC=$?
  eq 0 "$RC" "hook exits 0"
}
decision() { jq -r '.hookSpecificOutput.permissionDecision // "none"' "$OUT"; }
denied() {
  eq deny "$(decision)" "$1"
  eq PreToolUse "$(jq -r .hookSpecificOutput.hookEventName "$OUT")" "$1: event name"
  jq -r .hookSpecificOutput.permissionDecisionReason "$OUT" > "$WORK/reason"
}
silent() { [ ! -s "$OUT" ] || fail "$1" "output: $(cat "$OUT")"; }

code() {
  RC=0
  (cd "$WORK/repo" && PATH="$SAFE_PATH" "$PLUGIN/scripts/review-code.sh" "$WORK/data" "$@") \
    > "$OUT" 2> "$ERR" || RC=$?
}
reviewed_diff() { cat "$STUB_LOG"/claude.*/target > "$WORK/diff"; }

# --- Manifests ----------------------------------------------------------------

MARKET="$ROOT/.claude-plugin/marketplace.json"
jq empty "$PLUGIN/.claude-plugin/plugin.json" "$PLUGIN/hooks/hooks.json" "$MARKET"
for s in "$PLUGIN"/scripts/*.sh; do bash -n "$s"; done
eq second-opinion "$(jq -r '.renames["plan-critique"]' "$MARKET")" "plan-critique is renamed"
eq second-opinion "$(jq -r '.renames["ab-code-review"]' "$MARKET")" "ab-code-review is renamed"
eq 1 "$(jq '[.plugins[] | select(.name == "second-opinion")] | length' "$MARKET")" "one marketplace entry"
eq false "$(jq '.userConfig.plan_review | has("default")' "$PLUGIN/.claude-plugin/plugin.json")" \
  "the setting has no default"
ok "manifests"

make_repo

# --- Plan hook: when it runs --------------------------------------------------

for SETTING in unset false 0 ""; do
  fresh; hook s1 p1 "Plan A"; silent "setting '$SETTING' is off"
  eq 0 "$(runs)" "setting '$SETTING' runs no reviewer"
done
SETTING=1; fresh; hook s1 p1 "Plan A"; denied "setting 1 is on"
SETTING=true
ok "off unless turned on"

fresh
export SECOND_OPINION_CHILD=1
hook s1 p1 "Plan A"; silent "a reviewer does not trigger the hook"
code; [ "$RC" != 0 ] || fail "a reviewer cannot start a code review"
eq 0 "$(runs)" "no recursion"
unset SECOND_OPINION_CHILD
ok "child guard stops recursion"

fresh; hook s1 p1 ""; silent "empty plan"; eq 0 "$(runs)" "empty plan runs nothing"
ok "empty plan is ignored"

fresh
hook s1 p1 "Plan A"; denied "first plan is reviewed"
eq 2 "$(runs)" "both reviewers ran"
hook s1 p1 "Plan A"; silent "unchanged plan passes"
hook s1 p1 "Plan B, revised"; silent "revised plan under the same prompt passes"
hook s1 p1 "A full rewrite"; silent "later plans under the same prompt pass"
eq 2 "$(runs)" "no more reviews under one prompt"
hook s1 p2 "Plan B, revised"; silent "a plan that already passed is not reviewed later"
hook s1 p2 "Plan C"; denied "a new prompt is reviewed"
hook s2 p1 "Plan A"; denied "another session is reviewed"
ok "one denial per prompt, keyed by session"

fresh
hook s1 "" "Plan A"; denied "no prompt id: first plan is reviewed"
hook s1 "" "Plan B"; silent "no prompt id: one denial per session"
hook s2 "" "Plan B"; denied "no prompt id: another session is reviewed"
ok "falls back to one denial per session"

fresh
hook "../../escape" p1 "Plan A"; denied "odd session id"
[ ! -e "$WORK/escape" ] || fail "session id escaped the state directory"
hook "../../escape" p1 "Plan A2"; silent "odd session id is remembered"
ok "session id cannot leave the state directory"

# --- Plan hook: how the reviews are delivered ---------------------------------

fresh
hook s1 p1 "Plan A" "$WORK/scratch"; denied "scratchpad run"
for r in claude codex; do
  f="$(grep -o "$WORK/scratch/.*/$r.md" "$WORK/reason")" || fail "reason lists the $r review path"
  has "REVIEW-BY-$r" "$f" "$r review file"
done
hasnt "REVIEW-BY" "$WORK/reason" "with a scratchpad, reviews are not inline"
ok "reviews go to the scratchpad"

fresh
hook s1 p1 "Plan A"; denied "no scratchpad"
has "REVIEW-BY-claude" "$WORK/reason" "claude review inline"
has "REVIEW-BY-codex" "$WORK/reason" "codex review inline"
has "$WORK/data/runs/" "$WORK/reason" "run directory named"
hasnt "[cut here" "$WORK/reason" "short reviews are not cut"
CLAUDE_STUB=long CODEX_STUB=long hook s1 p2 "Plan B"; denied "long reviews"
has "[cut here" "$WORK/reason" "the cut is stated"
n="$(tr -cd x < "$WORK/reason" | wc -c | tr -d ' ')"
[ "$n" -gt 8000 ] && [ "$n" -le 9100 ] || fail "long reviews are cut to about 9,000 characters" "got: $n"
ok "without a scratchpad, reviews are inline and capped"

# --- Plan hook: failures ------------------------------------------------------

for mode in fail empty; do
  fresh
  CLAUDE_STUB=$mode CODEX_STUB=$mode hook s1 p1 "Plan A"
  eq none "$(decision)" "both $mode: no decision"
  has "Plan NOT reviewed" "$OUT" "both $mode: the user is told"
  hook s1 p1 "Plan A"; denied "both $mode: nothing was recorded, so the next try is reviewed"

  fresh
  CLAUDE_STUB=$mode hook s1 p1 "Plan A"; denied "claude $mode"
  has "Claude review: FAILED" "$WORK/reason" "claude $mode is named"
  has "REVIEW-BY-codex" "$WORK/reason" "claude $mode: codex review still arrives"
  hasnt "partial" "$WORK/reason" "claude $mode: partial output is not passed on"

  fresh
  CODEX_STUB=$mode hook s1 p1 "Plan A"; denied "codex $mode"
  has "Codex review: FAILED" "$WORK/reason" "codex $mode is named"
  has "REVIEW-BY-claude" "$WORK/reason" "codex $mode: claude review still arrives"
done
fresh; CLAUDE_STUB=fail CODEX_STUB=fail hook s1 p1 "Plan A"
has "claude broke" "$OUT" "claude's reason is shown"
has "codex broke" "$OUT" "codex's reason is shown"
ok "failed reviewers are named, and a double failure never denies"

mkdir "$WORK/only-claude"; cp "$STUBS/claude" "$WORK/only-claude/"
fresh; SAFE_PATH="$WORK/only-claude:$TOOLS" hook s1 p1 "Plan A"; denied "codex not installed"
has "the codex command was not found" "$WORK/reason" "missing codex is named"
fresh; SAFE_PATH="$TOOLS" hook s1 p1 "Plan A"
eq none "$(decision)" "neither installed: no decision"
ok "missing commands"

mkdir "$WORK/no-jq"; cp "$TOOLS"/* "$WORK/no-jq/"; rm "$WORK/no-jq/jq"
fresh; SAFE_PATH="$STUBS:$WORK/no-jq" hook s1 p1 "Plan A"
eq "Plan NOT reviewed: install jq" "$(jq -r .systemMessage "$OUT")" "jq missing"
eq 0 "$(runs)" "jq missing runs nothing"
ok "missing jq gives valid JSON and no decision"

fresh; rm -rf "$WORK/data"; : > "$WORK/data"
hook s1 p1 "Plan A"
eq none "$(decision)" "unwritable state: no decision"
has "Plan NOT reviewed" "$OUT" "unwritable state: the user is told"
eq 0 "$(runs)" "unwritable state runs nothing"
rm -f "$WORK/data"
ok "never denies when it cannot remember that it did"

# --- Reviewer processes -------------------------------------------------------

alive() {
  local p
  for p in $(cat "$STUB_LOG"/*/pids 2>/dev/null); do
    if kill -0 "$p" 2>/dev/null; then return 0; fi
  done
  return 1
}
wait_dead() {
  local i=0
  while alive; do
    i=$((i + 1))
    [ "$i" -le 80 ] || fail "$1: reviewers are still running"
    sleep 0.1
  done
}

fresh
SECOND_OPINION_DEADLINE=2 CODEX_STUB=hang hook s1 p1 "Plan A"; denied "codex over the deadline"
has "timed out after 2 seconds" "$WORK/reason" "the timeout is named"
wait_dead "deadline"
ok "a deadline stops a slow reviewer and keeps the other review"

for sig in TERM KILL; do
  fresh
  input s1 p1 "Plan A" > "$WORK/in.json"
  CLAUDE_PLUGIN_OPTION_PLAN_REVIEW=true CLAUDE_PLUGIN_DATA="$WORK/data" CLAUDE_STUB=hang CODEX_STUB=hang \
    PATH="$SAFE_PATH" "$HOOK" < "$WORK/in.json" > "$OUT" 2> "$ERR" &
  pid=$!
  i=0
  while [ "$(cat "$STUB_LOG"/*/pids 2>/dev/null | wc -l | tr -d ' ')" != 2 ]; do
    i=$((i + 1)); [ "$i" -le 100 ] || fail "reviewers did not start"
    sleep 0.1
  done
  kill "-$sig" "$pid"
  wait "$pid" 2>/dev/null || true
  wait_dead "SIG$sig"
  silent "SIG$sig prints no decision"
done
ok "reviewers stop when the hook is killed"

fresh
hook s1 p1 "Plan A" "$WORK/scratch"
for r in claude codex; do
  eq 1 "$(cat "$STUB_LOG/$r".*/child)" "$r gets the child guard"
  eq "$WORK/repo" "$(cat "$STUB_LOG/$r".*/cwd)" "$r runs in the project"
  hasnt "Plan A" "$(echo "$STUB_LOG/$r".*/argv)" "$r: no plan text in the arguments"
  eq "Plan A" "$(cat "$STUB_LOG/$r".*/target)" "$r can read the plan file"
done
tr '\n' ' ' < "$(echo "$STUB_LOG"/claude.*/argv)" > "$WORK/argv"
has "-p --model opus --safe-mode --permission-mode dontAsk --tools Read,Glob,Grep --add-dir $WORK/scratch/" \
  "$WORK/argv" "claude is read-only and names its model"
has "--no-session-persistence" "$WORK/argv" "claude keeps no session"
tr '\n' ' ' < "$(echo "$STUB_LOG"/codex.*/argv)" > "$WORK/argv"
has "exec --sandbox read-only --ephemeral --skip-git-repo-check -o " "$WORK/argv" "codex is read-only"
ok "reviewer commands"

fresh
hook s1 p1 "SECRET-PLAN-TEXT" "$WORK/scratch"
found="$(grep -rl SECRET-PLAN-TEXT "$WORK/scratch" "$WORK/data" || true)"
eq "plan.md" "${found##*/}" "plan text is only in plan.md"
eq "" "$(git -C "$WORK/repo" status --porcelain --ignored)" "nothing is written in the project"
ok "no plan text in logs, nothing written in the project"

mkdir -p "$WORK/a path"; cp -R "$PLUGIN" "$WORK/a path/second opinion"
fresh
HOOK="$WORK/a path/second opinion/scripts/plan-hook.sh" hook s1 p1 "Plan A"; denied "plugin path with a space"
eq '${CLAUDE_PLUGIN_ROOT}/scripts/plan-hook.sh' \
  "$(jq -r '.hooks.PreToolUse[0].hooks[0] | select(.args == []) | .command' "$PLUGIN/hooks/hooks.json")" \
  "the hook uses exec form, which needs no quoting"
ok "plugin path with a space"

# --- Code review --------------------------------------------------------------

make_repo
cd "$WORK/repo"
fresh; code; eq 0 "$RC" "clean base branch"; has "Nothing to review" "$OUT" "clean base branch"
eq 0 "$(runs)" "nothing to review runs nothing"

echo uncommitted-on-main >> file.txt
fresh; code; eq 0 "$RC" "on the base branch"; reviewed_diff
has "+uncommitted-on-main" "$WORK/diff" "on the base branch, uncommitted work is reviewed"
git checkout -q -- file.txt

git checkout -qb feature
echo only-uncommitted >> file.txt
fresh; code; reviewed_diff; has "+only-uncommitted" "$WORK/diff" "uncommitted only"
git checkout -q -- file.txt

echo committed-line > committed.txt; git add committed.txt; git commit -qm "add committed"
echo staged-line > staged.txt; git add staged.txt
echo unstaged-line >> file.txt
echo untracked-line > "un tracked.txt"
echo ignored-line > ignored.txt
head -c 1100000 /dev/zero | tr '\0' 'y' > big.txt
git status --porcelain > "$WORK/before"
sum="$(cksum < .git/index)"
fresh; code; eq 0 "$RC" "mixed changes"; reviewed_diff
for l in committed staged unstaged untracked; do has "+$l-line" "$WORK/diff" "$l work is reviewed"; done
hasnt "ignored-line" "$WORK/diff" "ignored files are left out"
hasnt "yyyyyyyy" "$WORK/diff" "huge untracked files are left out"
has "Included: 1 commit(s), 1 staged file(s), 1 unstaged file(s), 1 untracked file(s)" "$OUT" "scope is printed"
has "big.txt (over 1 MB)" "$OUT" "a skipped file is named"
git status --porcelain > "$WORK/after"
cmp -s "$WORK/before" "$WORK/after" || fail "git status changed"
eq "$sum" "$(cksum < .git/index)" "the index is untouched"
ok "covers commits, staged, unstaged and untracked work"

has "## Claude review" "$OUT" "claude heading"; has "REVIEW-BY-claude" "$OUT" "claude review"
has "## Codex review" "$OUT" "codex heading"; has "REVIEW-BY-codex" "$OUT" "codex review"
has "Files from this run: $WORK/data/runs/" "$OUT" "run directory is printed"
has "Do not edit any files unless the user asks" "$OUT" "no-edit instruction"
grep -Eiq 'begin (executing|fixing)|then fix|start fixing' "$OUT" && fail "output tells Claude to start editing"
ok "output ends in a triage, not an edit"

fresh; CODEX_STUB=fail code; eq 0 "$RC" "one reviewer fails"
has "FAILED: exited with code 3" "$OUT" "the failed reviewer is named"
fresh; CLAUDE_STUB=empty CODEX_STUB=fail code
[ "$RC" != 0 ] || fail "both reviewers failing is an error"
has "both reviewers failed" "$ERR" "both failures are reported"
if grep -qi complete "$OUT" "$ERR"; then fail "a double failure must not say complete"; fi
ok "code review failures"

rm -f big.txt
i=0; while [ "$i" -lt 6000 ]; do echo "line $i of a large change, long enough to pass 270 KB"; i=$((i + 1)); done > large.txt
git add large.txt; git commit -qm large
fresh; code; eq 0 "$RC" "large diff"; reviewed_diff
[ "$(wc -c < "$WORK/diff")" -gt 270000 ] || fail "the fixture diff is over 270 KB"
has "line 5999 of" "$WORK/diff" "a large diff reaches the reviewer whole"
ok "a diff over 270 KB goes by file"

fresh; code nope; [ "$RC" != 0 ] || fail "bad base is an error"
eq "ERROR: base 'nope' was not found. Pass a branch, tag or commit that exists here." "$(cat "$ERR")" "bad base"
fresh; code --output=x; has "is not a branch or commit" "$ERR" "an option is not a base"
fresh; code HEAD; reviewed_diff; hasnt "+committed-line" "$WORK/diff" "an explicit base is used"
git checkout -q --detach
fresh; code; has "Branch: detached HEAD at $(git rev-parse --short HEAD)" "$OUT" "detached HEAD label"
git checkout -q feature
mkdir sub
fresh; (cd sub && PATH="$SAFE_PATH" "$PLUGIN/scripts/review-code.sh" "$WORK/data") > "$OUT"; reviewed_diff
has "+untracked-line" "$WORK/diff" "run from a subdirectory"
git update-ref refs/remotes/origin/main main; git branch -qD main
fresh; code; eq 0 "$RC" "only origin/main"; has "Base: origin/main" "$OUT" "only origin/main"
git update-ref -d refs/remotes/origin/main
fresh; code; has "no main or master branch found" "$ERR" "no base at all"
ok "base selection"

git init -q "$WORK/unborn"
RC=0; (cd "$WORK/unborn" && PATH="$SAFE_PATH" "$PLUGIN/scripts/review-code.sh" "$WORK/data") 2> "$ERR" || RC=$?
eq 1 "$RC" "no commits"; has "no commits yet" "$ERR" "no commits"
RC=0; (cd "$WORK" && GIT_CEILING_DIRECTORIES="$WORK" PATH="$SAFE_PATH" "$PLUGIN/scripts/review-code.sh" "$WORK/data") 2> "$ERR" || RC=$?
eq 1 "$RC" "not a repository"; has "not inside a git" "$ERR" "not a repository"
ok "clear errors outside a usable repository"

# --- Skill --------------------------------------------------------------------

SKILL="$PLUGIN/skills/code/SKILL.md"
has 'name: code' "$SKILL" "skill name"
has '"${CLAUDE_PLUGIN_ROOT}/scripts/review-code.sh" "${CLAUDE_PLUGIN_DATA}"' "$SKILL" "skill passes the data directory"
has 600000 "$SKILL" "skill sets the Bash timeout"
has "Do not edit any files unless the user asks" "$SKILL" "skill does not start fixing"
ok "skill"

printf 'second-opinion tests passed\n'
