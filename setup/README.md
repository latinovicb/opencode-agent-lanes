# Reference agent lane setup (OpenCode Dev)

These are the applied OpenCode lane files that the dashboard describes:

- `opencode/AGENTS.md` — the execution/delegation policy and lane invariant.
- `opencode/opencode.jsonc` — default `orchestrator`, `experimental.subagent_depth: 1`,
  global `subagent` deny, hidden `general`/`explore`, and the `build` model override.
- `opencode/agents/*.md` — orchestrator plus the seven role agents.
- `opencode/rune-settings.json` and `apply-rune-settings.py` — the OpenCode Dev
  sidebar/tab layout (Customize, project groups, Show → Subagents).
- `opencode/verify-config.sh` — checks deployed copies, config, agents, model variants,
  OpenCode Dev layout and optionally one verifier spawn.

## Install into ~/.config/opencode

Run the installer. It copies the policy, config and agents; the live files are
not symlinks, so editing this repo does not change OpenCode until you reinstall:

    # from the repository root
    ./install.sh --setup
    ./setup/opencode/verify-config.sh
    ./setup/opencode/verify-config.sh --smoke

From this directory, `./opencode/install.sh` is the low-level copy step.
After any edit here, re-run the installer. The verifier fails if a deployed
file differs from its source or is still a symlink.

Merge `opencode.jsonc` with any existing machine-local config; the MCP settings
in `~/.config/opencode/opencode.json` are a separate document.

## Verify

    ./opencode/verify-config.sh
    ./opencode/verify-config.sh --smoke

## OpenCode Dev layout

Close OpenCode Dev (or the older OpenCode (Rune) app) before applying the
SQLite settings, then reopen it and approve **OpenCode Agent Lanes** under
Settings → Extensions → Plugins:

    python3 ./opencode/apply-rune-settings.py
