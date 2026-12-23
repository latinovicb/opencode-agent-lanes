# Reference agent lane setup (OpenCode stable)

These are the applied OpenCode lane files that the dashboard describes:

- `opencode/AGENTS.md` — the execution/delegation policy and lane invariant.
- `opencode/opencode.jsonc` — default `orchestrator`, `experimental.subagent_depth: 1`,
  hidden `general`/`explore`, and the `build` model override. No global `subagent`
  deny: role agents deny spawning themselves and the orchestrator allows its roles.
- `opencode/agents/*.md` — orchestrator plus the seven role agents.
- `opencode/rune-settings.json` and `apply-rune-settings.py` — the OpenCode
  stable v2.6.4 New navigation layout: Sidebar mode, Manual sort, open tabs
  grouped by project (`settings.v3.navigation`).
- `opencode/verify-config.sh` — checks deployed copies, config, agents, model variants,
  the OpenCode stable layout database and optionally one verifier spawn.

## Install into ~/.config/opencode

Run the installer. It copies missing policy, config and agent files and leaves
identical copies alone. By default it also keeps existing differing files and
symlinks (including broken ones), plus extra agent files not in this repo, so
editing this repo does not change OpenCode until you reinstall.
`opencode plugin add` installs the runtime plugin, which registers the role
agents and injects the lane policy; it does not deploy this optional reference
setup. The reference setup adds reference config extras and copies and is not
required for lanes; install it with `./install.sh --setup` (non-destructive
skip-existing; `--force` to back up and replace):

    # from the repository root
    ./install.sh --setup
    ./setup/opencode/verify-config.sh
    ./setup/opencode/verify-config.sh --smoke

Pass `--force` (or `./install.sh --all --force`) to back up differing files and
symlinks to `<path>.bak.<timestamp>` and replace them with reference copies;
directories are never replaced and extra agents are always kept. From this
directory, `./opencode/install.sh` is the low-level step and also accepts
`--dry-run`. After any edit here, re-run the installer. The verifier requires
exact reference copies and fails if a deployed file differs from its source or
is a symlink, hinting at `install.sh --setup --force`.

Merge `opencode.jsonc` with any existing machine-local config; the MCP settings
in `~/.config/opencode/opencode.json` are a separate document.

Existing installs from older versions may carry reference `AGENTS.md` /
`agents/*.md` copies, an `opencode.jsonc` with a legacy global `subagent: *`
deny, or old Rune plugin symlinks. Those copies override the plugin's runtime
role prompts and models; the global deny overrides the orchestrator's role
allow-list and hides the `subagent` tool. From 0.5.2 the plugin server part
automatically repairs an exact historical reference `opencode.jsonc` on load
(removes the deny, keeps `.bak.<timestamp>`); customized config is untouched.
For the other legacy copies, `opencode plugin update` does not remove them:
from a clone, run `./scripts/migrate-legacy.sh --dry-run` then
`./install.sh --migrate-legacy` to archive only exact legacy reference copies
and old plugin symlinks under `~/.config/opencode/legacy/<timestamp>/`; custom or
differing files and extra agents are kept. Restart or reload OpenCode after
migration. The migration script is clone-only (not in npm).

## Verify

    ./opencode/verify-config.sh
    ./opencode/verify-config.sh --smoke

## OpenCode stable layout

OpenCode stable keeps its UI state in this SQLite database:

- `~/.local/share/rune-opencode.stable/opencode.sqlite`
  (`RUNE_STABLE_DATA_HOME` overrides the data directory; `XDG_DATA_HOME` is honored).

Close OpenCode stable before applying the SQLite settings, then reopen it and
approve **OpenCode Agent Lanes** under Settings → Extensions → Plugins:

    python3 ./opencode/apply-rune-settings.py

Use `--db <path>` for one explicit database. The layout replaces
`settings.v3.navigation` with the v2.6.4 schema (`mode: sessions`,
`sidebarSort: manual`, `manualGroupBy: project`, `groupBy: none`, pin row
action, hide action ask), which requires OpenCode v2.6.4+; v2.6.3 reverted
PR #72118 and older builds normalize or ignore those fields. OpenCode v2.6.4's
native sidebar hides child sessions, so child lanes are shown in the plugin's
Lanes and Lane models tabs.
