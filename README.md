# OpenCode Agent Lanes

A read-only OpenCode (Rune) side-panel plugin for **role lanes**. A lane is a
role's long-lived child session (`parentID` = the routed session), not a task.

The plugin shows:

- the routed parent's **lane count**,
- the parent's **cache hit rate** and each lane's cache hit rate,
- every direct child lane's **role** (`agent`), **model** and title,
- the shipped **lane contract** and **reference role cast** in a second tab.

Clicking a lane copies its `sessionID` so it can be reused with a delta brief.

## What "read-only" means

"Read-only" describes what the plugin does, not which roles you may use. It
only reads `GET /api/session` from the local OpenCode server and copies text
to the clipboard. It does **not** spawn, prompt, interrupt or delete sessions,
write config or files, run shell commands, or make external network requests.

It also does not install or edit the reference setup described below. The
`setup/opencode` files are a separate, optional reference.

## What is predefined

The plugin ships a fixed contract and a fixed reference catalog. Both are
rendered by the **Lane spec** tab; neither is generated from your live config.
The **Lanes** tab is different: it is live and lists whatever direct child
sessions the routed session has.

### Lane contract (predefined)

1. A lane is a role's working session: one lane per role.
2. Spawn it on its first real task; then keep it for the session.
3. Reuse it by `sessionID` with a delta brief; never re-send shared context.
4. Never close or delete a lane to tidy up or free a slot.
5. Reset only when its context is stale or wrong, its model is wrong, or the
   user asks.
6. Lanes cannot spawn lanes; name the need in the reply for the parent.
7. One model per lane; the role's model binding stays fixed.
8. Spawning pays a cold prefix; reuse pays only the delta.

### Context reuse and token savings

A lane is a **session**, not a label. Reusing it means continuing the same child
session with a delta brief, so its accumulated conversation and tool history
stay in place. On the next task, the cached portion of that history is reported
as `cache.read` rather than fresh input.

That is the token saving:

- a **fresh child per task** pays the system prompt, tool catalog and
  orientation again at full price;
- a **reused lane** pays the repeated prefix at the cache-read rate when the
  cache is warm, plus the new delta brief and new tool output at full price;
- keeping one model per lane matters because switching models invalidates the
  cache;
- the dashboard shows the result as a cache hit rate,
  `cache.read / (cache.read + input)`.

This reduces full-price input and re-orientation, not the work itself. New tool
output is always full price, and a lane whose context is stale or wrong should
be reset rather than kept for the sake of a cache number.

### Reference cast and model bindings (predefined)

These are the role names and model bindings shipped in this repository's
reference setup. The provider is `opencode-go`; all use the `#max` variant.

| Role | Model | Purpose |
|---|---|---|
| `planner` | `glm-5.3#max` | plans, design/review/risky decisions; never executes |
| `verifier` | `glm-5.3#max` | independent PASS/FAIL verification with evidence |
| `researcher` | `deepseek-v4.1-flash#max` | read-only investigation and evidence summaries |
| `implementer` | `deepseek-v4.1-flash#max` | well-specified code changes and file transforms |
| `test-runner` | `deepseek-v4.1-flash#max` | runs checks, triages failures, reports exit codes |
| `asset-renderer` | `deepseek-v4.1-flash#max` | image/video/audio production and self-verification |
| `app-operator` | `deepseek-v4.1-flash#max` | live app/MCP operation, inspection and saving |

The orchestrator also uses `deepseek-v4.1-flash#max` by default.

This cast is a **reference example, not a whitelist**. The Lanes tab reads each
session's actual `agent` and `model` fields, so custom role agents appear
automatically. The Lane spec tab keeps showing the shipped catalog above.

### Reference harness files (predefined, not installed)

`setup/opencode/` contains the applied OpenCode files:

- `AGENTS.md` — the delegation and lane policy.
- `opencode.jsonc` — orchestrator default, delegation depth 1, role allow-list.
- `agents/*.md` — the orchestrator plus the seven roles in the table above.
- `rune-settings.json` / `apply-rune-settings.py` — Rune tab and sidebar layout.
- `verify-config.sh` — checks links, config, agents, model variants and layout.

The Rune plugin does not install these. Copy or symlink them yourself; see
[`setup/README.md`](setup/README.md).

## Install

Rune plugins are folders; there is no npm package or plugin registry.

From a clone:

    git clone https://github.com/latinovicb/opencode-agent-lanes.git
    cd opencode-agent-lanes
    ./install.sh

That links `plugin/` to
`~/.local/share/rune-opencode/plugins/opencode-agent-lanes` (or the XDG data
directory). Restart Rune and approve **OpenCode Agent Lanes** under
**Settings → Extensions → Plugins**. The first run asks, and any changed plugin
file asks again.

The runtime plugin is the `plugin/` folder. `install.sh` links only that
folder, so README, `SPEC.md` and `setup/` changes do not invalidate Rune's
trust hash.

To install a copy instead:

    mkdir -p ~/.local/share/rune-opencode/plugins
    cp -r plugin ~/.local/share/rune-opencode/plugins/opencode-agent-lanes

For a one-off run:

    opencode-rune --plugin-dir /path/to/opencode-agent-lanes/plugin

Linux follows XDG; macOS uses
`~/Library/Application Support/rune-opencode`; Windows uses
`%APPDATA%\rune-opencode`.

## Use

- `/lanes` or **Lanes**: the live dashboard for the routed session.
- `/lane-spec` or **Lane spec**: the predefined contract and reference cast.

The plugin reads the routed session only. Open another tab to inspect that
session's lanes.

## Data and safety

- Data source: `GET /api/session` on the local OpenCode server.
- Cache hit rate: `cache.read / (input + cache.read)` from each session's
  aggregate token totals; shown as `—` when no tokens are recorded.
- Clipboard use is limited to clicking a lane (copies its `sessionID`).
- No file writes, shell commands, or network access beyond the local server.
- Requires Rune plugin contract `1.0`.

## Repository layout

- `plugin/` — the runtime Rune plugin (`plugin.toml` + `init.luau`).
- `SPEC.md` — the long-form lane model, lifecycle and cache economics.
- `setup/opencode/` — optional reference harness configuration.
- `install.sh` — links `plugin/` into Rune's user plugin folder.

## Publishing

A Rune plugin is its folder. Publish this repository or a release archive and
point users at the install steps above; there is no registry to submit to.
Keep `plugin/` (`plugin.toml` + `*.luau`), `SPEC.md` and `README.md`
together.

## License

MIT. See [LICENSE](LICENSE).
