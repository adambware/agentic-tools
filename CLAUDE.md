# CLAUDE.md

Project-level instructions for Claude Code sessions.

## Project Overview

This repository is a Claude Code plugin marketplace. Each plugin lives in `plugins/<name>/` and can contain hooks, skills, agents, MCP servers, or standalone CLI tools.

## Conventions

- Each plugin lives in its own directory under `plugins/`
- Every plugin has `.claude-plugin/plugin.json` with name, version, and description
- Every plugin directory includes a `README.md` with install instructions
- Hook scripts should be POSIX-compatible shell
- Use `${CLAUDE_PLUGIN_ROOT}` in hook commands to reference files within the plugin

## Adding a Plugin

1. Create `plugins/<name>/` with the appropriate structure
2. Add an entry to `.claude-plugin/marketplace.json`
3. See `CONTRIBUTING.md` for the full template

## Testing

Run `bash tests/dev-doctor-test.sh` before shipping plugin changes, and validate
the marketplace and each plugin you touched:

```bash
claude plugin validate . --strict
claude plugin validate plugins/<name> --strict
```

For changes under `plugins/loops`, also run
`(cd plugins/loops && npm ci && npm run check)` (typecheck, vitest, and the
build; commit the rebuilt `bin/` with its source).

See `TESTING.md` for conventions. New plugin manifests should have JSON
validation, shell scripts should pass `bash -n`, and behavior that affects agent
decisions should have a regression test.
