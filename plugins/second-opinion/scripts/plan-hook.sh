#!/bin/bash
# plan-hook.sh: PreToolUse hook on ExitPlanMode.
#
# Sends the finished plan to two reviewers and denies the call once, so Claude
# revises the plan before the user is asked to approve it. It denies at most
# once per user prompt, and never denies a plan that nobody reviewed.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)" || exit 0

# Off unless turned on. The guard keeps a reviewer from reviewing itself.
case "${CLAUDE_PLUGIN_OPTION_PLAN_REVIEW:-}" in
  true | 1) ;;
  *) exit 0 ;;
esac
[ -z "${SECOND_OPINION_CHILD:-}" ] || exit 0

if ! command -v jq >/dev/null 2>&1; then
  printf '%s\n' '{"systemMessage": "Plan NOT reviewed: install jq"}'
  exit 0
fi

# shellcheck source=lib.sh
. "$HERE/lib.sh"

# The plan was not reviewed: tell the user and leave the decision to them.
not_reviewed() {
  jq -n --arg why "$1" '{systemMessage: ("Plan NOT reviewed. " + $why)}'
  exit 0
}

INPUT="$(cat)"
field() { printf '%s' "$INPUT" | jq -r "$1 // empty" 2>/dev/null; }

PLAN="$(field .tool_input.plan)"
[ -n "$PLAN" ] || exit 0
SESSION="$(field .session_id)"
PROMPT_ID="$(field .prompt_id)"
SCRATCH="$(field .scratchpad_dir)"
CWD="$(field .cwd)"

# The session id becomes a file name.
case "$SESSION" in
  "") SESSION="no-session-$PPID" ;;
  .* | *[!A-Za-z0-9._-]*) SESSION="$(printf '%s' "$SESSION" | so_hash)" ;;
esac

DATA="${CLAUDE_PLUGIN_DATA:-${HOME:-/nonexistent}/.claude/plugins/data/second-opinion}"
STATE="$DATA/state/$SESSION"
HASH="$(printf '%s' "$PLAN" | so_hash)"

seen() { [ -f "$STATE" ] && grep -Fqx -- "$1" "$STATE"; }

seen "plan $HASH" && exit 0

# One denial per prompt, or per session when there is no prompt id. A plan that
# comes back after a denial is the revised one, and goes to the user.
if [ -n "$PROMPT_ID" ]; then
  seen "denied $PROMPT_ID" && ALREADY=1 || ALREADY=0
else
  [ -f "$STATE" ] && grep -q '^denied ' "$STATE" && ALREADY=1 || ALREADY=0
fi
if [ "$ALREADY" = 1 ]; then
  { printf 'plan %s\n' "$HASH" >> "$STATE"; } 2>/dev/null
  exit 0
fi

# Without a marker the next call would be denied again, so check before spending.
{ mkdir -p "$DATA/state" && : >> "$STATE"; } 2>/dev/null || not_reviewed "Cannot write to $DATA/state."
so_prune "$DATA"

# Claude can read its scratchpad without a permission prompt. Without one, the
# reviews also go into the denial itself.
INLINE=0
RUN=""
if [ -n "$SCRATCH" ] && [ -d "$SCRATCH" ]; then
  RUN="$(so_new_run "$SCRATCH")"
fi
if [ -z "$RUN" ]; then
  INLINE=1
  RUN="$(so_new_run "$DATA/runs")" || not_reviewed "Cannot write to $DATA/runs."
fi

printf '%s\n' "$PLAN" > "$RUN/plan.md" || not_reviewed "Cannot write to $RUN."

[ -z "$CWD" ] || cd "$CWD" 2>/dev/null
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" && [ -n "$ROOT" ] && cd "$ROOT"

cat > "$RUN/prompt.txt" <<PROMPT
You are a senior staff engineer reviewing an implementation plan before any code is written.

1. Read the plan at: $RUN/plan.md
2. Explore the project in the current directory: the code the plan touches, its tests and its
   conventions. Read CLAUDE.md and AGENTS.md if they exist, because they were not loaded for you.
3. Write a critique covering:
   - missing edge cases and failure modes
   - architectural risks
   - sequencing problems: wrong order, missing prerequisites
   - scope gaps, and scope that is not needed
   - assumptions to check before work starts
   - conflicts with existing code or conventions

Be specific and cite files and line numbers. Put the most important problems first. If a part of
the plan is sound, do not invent a problem with it. Do not change any files. Reply with the
critique only.
PROMPT

so_review "$RUN" "${SECOND_OPINION_DEADLINE:-1140}"
rm -f "$RUN/prompt.txt"

if [ "$SO_CLAUDE_OK" = 0 ] && [ "$SO_CODEX_OK" = 0 ]; then
  rm -rf "$RUN"
  not_reviewed "Claude reviewer: $SO_CLAUDE_WHY. Codex reviewer: $SO_CODEX_WHY."
fi

DENIAL="$(
  for r in claude codex; do
    if [ -f "$RUN/$r.md" ]; then cat "$RUN/$r.md"; fi > "$RUN/$r.tmp"
  done
  # jq cuts by character, so a multi-byte character is never split.
  jq -n \
    --arg run "$RUN" --arg inline "$INLINE" \
    --arg claude_why "$SO_CLAUDE_WHY" --arg codex_why "$SO_CODEX_WHY" \
    --rawfile claude "$RUN/claude.tmp" --rawfile codex "$RUN/codex.tmp" '
    9000 as $total | ($total / 2) as $half
    | ($claude | length) as $a | ($codex | length) as $b
    | (if $a + $b <= $total then [$a, $b]
       elif $a <= $half then [$a, $total - $a]
       elif $b <= $half then [$total - $b, $b]
       else [$half, $half] end) as $room
    | def review($name; $file; $why; $text; $max):
        if $why != "" then "- \($name) review: FAILED (\($why))"
        elif $inline == "0" then "- \($name) review: \($run)/\($file)"
        else "- \($name) review: \($run)/\($file)\n<review by=\"\($name)\">\n\($text[:$max] | sub("\\s+$"; ""))"
          + (if ($text | length) > $max then "\n[cut here; the full review is in the file above]" else "" end)
          + "\n</review>"
        end;
    {hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: (
        "second-opinion reviewed this plan before the user sees it. This is a review, not a rejection by the user.\n\n"
        + review("Claude"; "claude.md"; $claude_why; $claude; $room[0]) + "\n"
        + review("Codex"; "codex.md"; $codex_why; $codex; $room[1]) + "\n\n"
        + "Read what the reviewers wrote and check their claims against the code. Revise the plan: take the points that hold, "
        + "reject the ones that do not, and settle any conflict between reviewers. Tell the user briefly what you changed, "
        + "what you rejected and why"
        + (if $claude_why != "" or $codex_why != "" then ", and that one reviewer failed" else "" end)
        + ". Then call ExitPlanMode again. The revised plan goes to the user for approval without another review."
      )
    }}'
)"
rm -f "$RUN/claude.tmp" "$RUN/codex.tmp"
[ -n "$DENIAL" ] || not_reviewed "The reviews are in $RUN, but could not be passed to Claude."

{ printf 'plan %s\ndenied %s\n' "$HASH" "${PROMPT_ID:-none}" >> "$STATE"; } 2>/dev/null \
  || not_reviewed "The reviews are in $RUN, but could not be passed to Claude: cannot write to $STATE."

printf '%s\n' "$DENIAL"
