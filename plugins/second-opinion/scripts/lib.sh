#!/bin/bash
# lib.sh: runs the two reviewers. Sourced by plan-hook.sh and review-code.sh.
# Must stay compatible with macOS /bin/bash 3.2.

umask 077

SO_CLAUDE_PID=""
SO_CODEX_PID=""
SO_WATCH_PID=""
SO_RUN=""
SO_CLAUDE_OK=0
SO_CODEX_OK=0
SO_CLAUDE_WHY=""
SO_CODEX_WHY=""

so_hash() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 | cut -d ' ' -f 1
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum | cut -d ' ' -f 1
  else
    cksum | tr ' ' '-'
  fi
}

# so_new_run <parent dir>: print a new private directory made inside it.
so_new_run() {
  mkdir -p "$1" 2>/dev/null || return 1
  mktemp -d "$1/second-opinion.XXXXXX" 2>/dev/null
}

# so_prune <plugin data dir>: drop runs and session markers over 30 days old.
so_prune() {
  if [ -d "$1/runs" ]; then
    find "$1/runs" -mindepth 1 -maxdepth 1 -type d -name 'second-opinion.*' -mtime +30 \
      -exec rm -rf {} + 2>/dev/null
  fi
  if [ -d "$1/state" ]; then
    find "$1/state" -mindepth 1 -maxdepth 1 -type f -mtime +30 -exec rm -f {} + 2>/dev/null
  fi
  return 0
}

# so_signal <signal>: signal each reviewer that has not finished, with its
# children. Each runs in its own process group, led by the pid we hold. A
# finished one has left a .rc file and is skipped: its pid may be reused.
so_signal() {
  if [ -n "$SO_CLAUDE_PID" ] && [ ! -f "$SO_RUN/claude.rc" ]; then
    kill "-$1" -- "-$SO_CLAUDE_PID" 2>/dev/null
  fi
  if [ -n "$SO_CODEX_PID" ] && [ ! -f "$SO_RUN/codex.rc" ]; then
    kill "-$1" -- "-$SO_CODEX_PID" 2>/dev/null
  fi
  return 0
}

so_abort() {
  trap - HUP INT TERM
  so_signal TERM
  sleep 1
  so_signal KILL
  [ -z "$SO_WATCH_PID" ] || kill -KILL -- "-$SO_WATCH_PID" 2>/dev/null
  exit 143
}

# Stops the reviewers at the deadline, or when the main script is gone (a
# SIGKILL gives it no chance to clean up). macOS has no `timeout`.
so_watch() {
  local end=$((SECONDS + $1)) why=""
  while [ -z "$why" ]; do
    sleep 1
    if ! kill -0 "$$" 2>/dev/null; then
      why=orphaned
    elif [ "$SECONDS" -ge "$end" ]; then
      why=timeout
      : > "$SO_RUN/timeout"
    fi
  done
  so_signal TERM
  sleep 2
  so_signal KILL
}

# so_tail <file>: its last two non-blank lines, as one short printable line.
so_tail() {
  LC_ALL=C tr -d '\000-\010\013-\037' 2>/dev/null < "$1" | grep '[^[:space:]]' | tail -n 2 \
    | tr '\n' ' ' | cut -c 1-300 | sed 's/[[:space:].]*$//'
}

# so_why <reviewer> <seconds>: one line on why it failed; empty if it succeeded.
so_why() {
  local rc detail
  if [ ! -f "$SO_RUN/$1.rc" ]; then
    if [ -f "$SO_RUN/timeout" ]; then
      printf 'timed out after %s seconds' "$2"
    else
      printf 'was stopped before it finished'
    fi
    return
  fi
  rc="$(cat "$SO_RUN/$1.rc")"
  if [ "$rc" != 0 ]; then
    # Errors normally go to stderr, but some CLIs print them on stdout.
    detail="$(so_tail "$SO_RUN/$1.err")"
    [ -n "$detail" ] || detail="$(so_tail "$SO_RUN/$1.out")"
    printf 'exited with code %s%s' "$rc" "${detail:+: $detail}"
  elif ! grep -q '[^[:space:]]' "$SO_RUN/$1.md" 2>/dev/null; then
    printf 'returned no output'
  fi
}

# so_review <run dir> <deadline in seconds>
#
# Sends <run dir>/prompt.txt to both reviewers from the current directory. The
# prompt goes in on stdin and names the file under review by path, so nothing
# large is ever an argument. Leaves claude.md and codex.md in the run dir for
# the reviewers that succeeded, and sets SO_*_OK and SO_*_WHY.
so_review() {
  local run="$1" deadline="$2"
  SO_RUN="$run"
  trap so_abort HUP INT TERM

  # Job control gives every background job its own process group.
  set -m
  if command -v claude >/dev/null 2>&1; then
    (
      unset CLAUDECODE
      SECOND_OPINION_CHILD=1 claude -p --model opus --safe-mode --permission-mode dontAsk \
        --tools "Read,Glob,Grep" --add-dir "$run" --no-session-persistence \
        < "$run/prompt.txt" > "$run/claude.out" 2> "$run/claude.err"
      echo "$?" > "$run/claude.rc"
    ) > /dev/null 2>&1 &
    SO_CLAUDE_PID=$!
  fi
  if command -v codex >/dev/null 2>&1; then
    (
      unset CLAUDECODE
      # Plan mode also works outside git repositories, where codex otherwise refuses to run.
      SECOND_OPINION_CHILD=1 codex exec --sandbox read-only --ephemeral --skip-git-repo-check \
        -o "$run/codex.md" - \
        < "$run/prompt.txt" > "$run/codex.out" 2> "$run/codex.err"
      echo "$?" > "$run/codex.rc"
    ) > /dev/null 2>&1 &
    SO_CODEX_PID=$!
  fi
  so_watch "$deadline" > /dev/null 2>&1 < /dev/null &
  SO_WATCH_PID=$!
  set +m

  [ -z "$SO_CLAUDE_PID" ] || wait "$SO_CLAUDE_PID" 2>/dev/null
  [ -z "$SO_CODEX_PID" ] || wait "$SO_CODEX_PID" 2>/dev/null
  kill -KILL -- "-$SO_WATCH_PID" 2>/dev/null
  wait "$SO_WATCH_PID" 2>/dev/null
  trap - HUP INT TERM

  if [ -z "$SO_CLAUDE_PID" ]; then
    SO_CLAUDE_WHY="the claude command was not found"
  else
    [ ! -f "$run/claude.out" ] || cp "$run/claude.out" "$run/claude.md"
    SO_CLAUDE_WHY="$(so_why claude "$deadline")"
  fi
  if [ -z "$SO_CODEX_PID" ]; then
    SO_CODEX_WHY="the codex command was not found"
  else
    SO_CODEX_WHY="$(so_why codex "$deadline")"
  fi
  if [ -z "$SO_CLAUDE_WHY" ]; then SO_CLAUDE_OK=1; else rm -f "$run/claude.md"; fi
  if [ -z "$SO_CODEX_WHY" ]; then SO_CODEX_OK=1; else rm -f "$run/codex.md"; fi

  # Reviewer logs can quote the plan or the diff, so none are kept.
  rm -f "$run"/claude.out "$run"/claude.err "$run"/claude.rc \
    "$run"/codex.out "$run"/codex.err "$run"/codex.rc "$run/timeout"
}
