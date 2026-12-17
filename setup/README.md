# Reference agent lane setup (OpenCode Dev and stable)

These are the applied OpenCode lane files that the dashboard describes:

- `opencode/AGENTS.md` — the execution/delegation policy and lane invariant.
- `opencode/opencode.jsonc` — default `orchestrator`, `experimental.subagent_depth: 1`,
  global `subagent` deny, hidden `general`/`explore`, and the `build` model override.
- `opencode/agents/*.md` — orchestrator plus the seven role agents.
- `opencode/rune-settings.json` and `apply-rune-settings.py` — the OpenCode Dev and
  stable New navigation, project grouping and Show → Subagents layout
  (`settings.v3.navigation`, plus legacy `sidebar_view`).
- `opencode/verify-config.sh` — checks deployed copies, config, agents, model variants,
  the OpenCode Dev and stable layout databases and optionally one verifier spawn.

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

## OpenCode Dev and stable layout

OpenCode Dev and stable keep their UI state in separate SQLite databases:

- Dev: `~/.local/share/rune-opencode/opencode.sqlite` (`RUNE_DATA_HOME` overrides
  the data directory; `XDG_DATA_HOME` is honored).
- stable: `~/.local/share/rune-opencode.stable/opencode.sqlite`
  (`RUNE_STABLE_DATA_HOME` overrides the data directory).

Close OpenCode Dev and stable before applying the SQLite settings, then reopen the
app(s) and approve **OpenCode Agent Lanes** under Settings → Extensions → Plugins:

    python3 ./opencode/apply-rune-settings.py
    python3 ./opencode/apply-rune-settings.py --channel stable

By default it updates every existing channel database (use `--channel dev|stable`
to limit it, or `--db <path>` for one explicit database). The layout uses
`settings.v3.navigation` with `experimentalEnabled: true`, project grouping and
subagents, which requires OpenCode v2.6.2+ (PR #72118); older builds normalize
those fields away.
