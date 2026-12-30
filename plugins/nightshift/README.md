# Nightshift

nightshift reviews a codebase for security and user-experience problems, and has a second agent try to disprove every finding before it is recorded.

**Status: experiment.** Works for the author's own projects; expect rough edges.

![The top of a nightshift dashboard, headed "6 things need you": two critical findings waiting for a person to verify them, and areas that are due for another review](docs/images/dashboard.png)

*The top of the dashboard, showing fictional sample data.*

You keep a list of the parts of your code that matter, such as "who can read another customer's
tickets". Each run picks the few that were reviewed longest ago or have changed since, reviews
them, and throws out the findings that a second agent can disprove. What is left goes into a
log in your repo and onto one local HTML page that covers all your repos.

## Install

In Claude Code:

```
/plugin marketplace add adambware/agentic-tools
/plugin install nightshift@agentic-tools
```

## First run

**1. Set up your repo.** Open it in Claude Code and run `/nightshift:onboard`. It detects your
stack, proposes a list of areas to review, and writes it to `.nightshift/` once you approve.

**2. Set up the `ns` command.** It starts runs from a terminal, and needs `node` and a
signed-in `claude`. Use any folder outside your repos for `NIGHTSHIFT_OPS`; the dashboard,
logs and settings live there.

```sh
git clone https://github.com/adambware/agentic-tools ~/agentic-tools
mkdir -p ~/bin ~/agentic-nightshift
ln -s ~/agentic-tools/plugins/nightshift/bin/ns ~/bin/ns    # ~/bin must be on your PATH
export NIGHTSHIFT_OPS=~/agentic-nightshift                  # add this to your shell profile
cp ~/agentic-tools/plugins/nightshift/templates/ops/config.yml $NIGHTSHIFT_OPS/
```

Edit that `config.yml` so `path` points at your repo.

**3. Run it.** The name is your repo's folder name.

```sh
ns status                  # what is due for review; free, calls no model
ns run my-project security # one review, then the dashboard is rebuilt
```

The dashboard is `$NIGHTSHIFT_OPS/dashboard.html`. The first few runs are for tuning: fix the
areas in `.nightshift/registries/vectors.yml` until the findings are worth reading.

## Limits

- **You start every run by hand.** Nothing schedules them yet.
- **Runs use your Claude subscription.** Each one starts several agents. The dashboard shows
  the cost Claude Code reports for each run.
- **There is no accuracy score yet.** A [test with planted bugs](examples/novudesk/eval/) exists,
  but no results have been published.
- **The user-experience lane is the least proven part.** No real run of it is on record. It needs
  your app running locally, with test accounts, and refuses staging and production.
- **The dashboard can be too calm.** Its top strip can say "Nothing needs you" after a run that
  reviewed nothing. Check the status line beside the repo's name too.
- **The write guard is a safety net, not a sandbox.** It blocks common ways of changing your
  source during a run, but not every one.

## More

- [Reference](docs/reference.md): every command and agent, how a run works, and how to develop nightshift
- [Runbook template](templates/ops/runbook.md): day-to-day use, triage and troubleshooting
- [NovuDesk](examples/novudesk/): a complete, fictional example setup
- [Open work](TODOS.md) and [internal planning docs](docs/internal/) (historical)
