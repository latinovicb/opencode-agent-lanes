# Reference agent lane setup (OpenCode)

These are the applied OpenCode lane files that the dashboard describes:

- `opencode/AGENTS.md` — the execution/delegation policy and lane invariant.
- `opencode/opencode.jsonc` — default `orchestrator`, `experimental.subagent_depth: 1`,
  global `subagent` deny, hidden `general`/`explore`, and the `build` model override.
- `opencode/agents/*.md` — orchestrator plus the seven role agents.
- `opencode/rune-settings.json` and `apply-rune-settings.py` — the Rune sidebar/tab
  layout (Customize, project groups, Show → Subagents).
- `opencode/verify-config.sh` — checks links, config, agents, model variants,
  Rune layout and optionally one verifier spawn.

## Install into ~/.config/opencode

Symlink the policy, config and agents so the verifier can check them:

    mkdir -p ~/.config/opencode/agents
    ln -sfn "$PWD/opencode/AGENTS.md" ~/.config/opencode/AGENTS.md
    ln -sfn "$PWD/opencode/opencode.jsonc" ~/.config/opencode/opencode.jsonc
    for f in "$PWD"/opencode/agents/*.md; do
        ln -sfn "$f" ~/.config/opencode/agents/$(basename "$f")
    done

Merge `opencode.jsonc` with any existing machine-local config; the MCP settings
in `~/.config/opencode/opencode.json` are a separate document.

## Verify

    ./opencode/verify-config.sh
    ./opencode/verify-config.sh --smoke

## Rune layout

Close Rune before applying the SQLite settings, then reopen it and approve
**OpenCode Agent Lanes** under Settings → Extensions → Plugins:

    python3 ./opencode/apply-rune-settings.py
