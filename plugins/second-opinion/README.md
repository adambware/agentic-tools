# second-opinion

**Status: beta.** Tested with stand-in reviewers; first live run pending.

Sends a finished plan to two reviewers, Claude and Codex, before you approve it, while changing course
is still cheap. `/second-opinion:code` does the same for your branch.

## Install

```bash
/plugin marketplace add adambware/agentic-tools
/plugin install second-opinion@agentic-tools
```

Needs the `claude` command and `jq`. The `codex` command is optional: without it you get one review, and
the output says so. macOS and Linux only.

Renamed from plan-critique and ab-code-review; plan review is now off until you turn it on. If the plugin
is missing after an update, run the install command above.

## Plan review

Plan review is a setting, off until you turn it on, because it uses model tokens on every plan. An
interactive install asks. To change it later, run `/plugin configure second-opinion@agentic-tools` or use
`/config`. From a shell, install with
`claude plugin install second-opinion@agentic-tools --config plan_review=true`.

When it is on:

1. Claude finishes a plan. Before you see it, two reviewers read the plan and your project in parallel.
   This takes minutes, and stops after 19.
2. Claude gets both reviews, revises the plan, and tells you what it changed and what it rejected.
3. The revised plan comes to you for approval as usual.

If one reviewer fails, Claude gets the other review and the name of the one that failed. If both fail,
you see "Plan NOT reviewed" with the reasons, and the plan comes to you unchanged.

It holds a plan back at most once per message you send. So:

- If you ask for changes, the plan written in response is reviewed again, which costs two more reviewer runs.
- Any later plan under the same message goes straight to you, even a full rewrite.

Two things to know:

- While this plugin is enabled, `/plan` uses plan mode instead of the sidebar, even with the setting off.
  Claude Code does that for any plugin with a hook on `ExitPlanMode`.
- Claude Code does not pass `CLAUDE_CODE_OAUTH_TOKEN` to hooks. If you sign in that way, the Claude
  reviewer may fail during plan review.

## Code review

```
/second-opinion:code
/second-opinion:code develop
```

Reviews everything on your branch since it left `main` or `master`, or the base you name. That includes
staged, unstaged and untracked files; ignored files and untracked files over 1 MB are left out. Claude
then checks the findings and sorts them into must-fix, should-fix and nit. It does not start fixing unless
you ask.

The reviewers stop after 9.5 minutes. For an everyday review from one model, use the built-in `/code-review`.

## What the reviewers can do

- Claude runs with only its read, glob and grep tools. Codex runs in its read-only sandbox. Neither
  changes your project.
- Both can read your project, and what they read goes to Anthropic and OpenAI under your own accounts.
  Code review also sends untracked files that are not ignored, so ignore anything secret first.

## Where files go

Nothing is written inside your project. A plan review goes in the session's scratchpad directory. Code
reviews, and plan reviews in sessions without a scratchpad, go in
`~/.claude/plugins/data/second-opinion-agentic-tools/runs/`. Runs there are deleted after 30 days, the
next time a review starts. The output of each run names its directory.

The scripts need bash (3.2 or later), an exception to this repo's POSIX rule for hooks: stopping both
reviewers cleanly relies on bash job control. Tests are in
[`tests/second-opinion-test.sh`](../../tests/second-opinion-test.sh).
