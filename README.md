# Agent Lanes

A read-only OpenCode (Rune) side-panel plugin for role lanes. It shows:

- the routed parent's **lane count**,
- the parent's **cache hit rate** and each lane's cache hit rate,
- the parent's direct subagent lanes (role, model, title),
- the complete **reusable-context lane setup** in a second tab.

It does not spawn, prompt, interrupt or delete sessions. Clicking a lane copies
its sessionID so it can be reused with a delta brief.

## Install

Rune plugins are folders; there is no npm/plugin registry. From this repository:

    ./install.sh

That links this folder to ~/.local/share/rune-opencode/plugins/agent-lanes
(or the XDG data directory). Restart Rune and approve **Agent Lanes** under
**Settings → Extensions → Plugins** (the first run asks, and any changed plugin
file asks again).

The runtime plugin is the `plugin/` folder; `install.sh` links that folder, not
the repository, so docs and `setup/` changes do not invalidate Rune's trust hash.

To install a copy instead:

    mkdir -p ~/.local/share/rune-opencode/plugins
    cp -r plugin ~/.local/share/rune-opencode/plugins/agent-lanes

For a one-off run:

    opencode-rune --plugin-dir /path/to/agent-lanes/plugin

Linux follows XDG; macOS uses
~/Library/Application Support/rune-opencode; Windows uses
%APPDATA%\rune-opencode.

## Use

- /lanes or **Lanes**: dashboard.
- /lane-spec or **Lane spec**: the complete lane setup.

## The setup

The plugin ships [SPEC.md](SPEC.md): the lane model, the seven-role reference
cast, lifecycle, delta-brief reuse, reset rules, delegation depth, cache
economics and inventory. It is self-contained; no external repository is
required.

The applied OpenCode files — policy, config and eight role agents — are under
[setup/](setup/README.md). They are reference files; the Rune plugin does not
install them automatically.

## Data and safety

- Reads GET /api/session from the local OpenCode server.
- Cache hit rate is cache.read / (input + cache.read) from the session's
  aggregate token totals.
- No network access, file writes, shell commands, or destructive actions.
- Requires Rune plugin contract 1.0.

## Publishing

A Rune plugin is its folder. Publish this repository (or a release archive) and
point users at the install steps above; there is no registry to submit to.
Keep `plugin/` (plugin.toml + *.luau), SPEC.md and README.md together.

## License

MIT. See [LICENSE](LICENSE).
