# Contributing

## Creating a New Plugin

1. Create `plugins/<name>/`
2. Add `.claude-plugin/plugin.json`:
   ```json
   {
     "name": "<name>",
     "version": "1.0.0",
     "description": "What it does",
     "author": {
       "name": "<your name>"
     },
     "homepage": "https://github.com/adambware/agentic-tools",
     "repository": "https://github.com/adambware/agentic-tools",
     "license": "MIT"
   }
   ```
3. Add your components:
   - Hooks: `hooks/hooks.json`
   - Skills: `skills/<skill-name>/SKILL.md`
   - MCP servers: `.mcp.json`
4. Add an entry to `.claude-plugin/marketplace.json`
5. Add a `README.md` with install instructions
6. Run the checks in [TESTING.md](TESTING.md)

## Structure

```
agentic-tools/
├── .claude-plugin/
│   └── marketplace.json        # Plugin registry
├── plugins/
│   └── <plugin-name>/
│       ├── .claude-plugin/
│       │   └── plugin.json     # Plugin metadata
│       ├── hooks/hooks.json    # Hook definitions (if any)
│       ├── skills/             # Skill definitions (if any)
│       ├── .mcp.json           # MCP servers (if any)
│       └── README.md
├── CLAUDE.md
├── CONTRIBUTING.md
├── TESTING.md
└── README.md
```
