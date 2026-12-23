# OpenCode Agent Lanes

An OpenCode stable (Rune-based) side-panel plugin for **role lanes**. A lane is a
role's long-lived child session (`parentID` = the routed session), not a task.
A server part registers the orchestrator and seven role agents and injects the
concise lane policy into every session, so the package is standalone when
installed with `opencode plugin add`.

The plugin shows:

- the routed parent's **lane count**,
- the parent's **Cache-hit** rate and each lane's cache hit rate,
- every direct child lane's **role** (`agent`), **model** and title,
- the shipped **lane contract** and **plugin role cast**,
- a **Lane models** tab with colored lane chips and provider, model and effort
  selectors, plus **Apply to all** to set every lane and the parent orchestrator
  to one model,
- **Compact** per lane and **Compact all** actions to queue a context
  compaction.

Clicking a lane opens it in a tab; **Compact** queues a context
compaction for one lane, **Compact all** for every direct child lane, and the
Lane models tab can switch one lane's provider/model/effort or apply one choice
to every lane and the parent orchestrator.

## What it reads and writes

It reads the local OpenCode server:

- `GET /api/session?parentID=<sid>&limit=1000` for the routed session's direct
  child lanes (the `parentID` filter avoids older lanes falling off the default
  50-session page) and `GET /api/session/<sid>` for the routed parent's cache
  totals;
- `GET /api/model` for the provider/model catalog and each model's effort
  variants;
- `GET /api/agent` for each role's configured default model, used by Undo.

It makes three kinds of write request:

- `POST /api/session/<lane>/model` with the chosen provider, model and variant
  when you press **Apply** (one lane) or **Apply to all** (every direct child
  lane and the parent orchestrator) in the Lane models tab;
- `POST /api/session/<lane>/compact` with `{}` (the API's default `steer`
  delivery) when you press **Compact** or **Compact all** in the Lanes tab;
- `POST /api/session/<routed>/synthetic` with `resume: false` and `queue`
  delivery when the routed session's model changes: one reminder that the
  instructions, tools, skills, role agents and lane policy are unchanged and
  that this is not a context reset, delivered at the next prompt.

Those are the only request writes. It does **not** spawn, interrupt or delete
sessions, write config or files, run shell commands, or make external network
requests. The server part registers role agents and injects the lane policy in
memory at startup; it does not write config or files. It also does not install
or edit the optional reference setup; the `setup/opencode` files are separate
and optional.

## What is predefined

The plugin ships a fixed contract and a fixed plugin role cast. Both are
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
7. A lane runs one model at a time; switching applies from the next call and resets its cache.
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
- the cache is tied to the model, so switching the model invalidates it;
- the dashboard shows the result as a cache hit rate,
  `cache.read / (cache.read + input)`.

This reduces full-price input and re-orientation, not the work itself. New tool
output is always full price, and a lane whose context is stale or wrong should
be reset rather than kept for the sake of a cache number.

### Plugin role cast and model inheritance (predefined)

The plugin registers the orchestrator and the seven role agents below at
runtime, including their prompts, modes and permission rules. Role agents do
not force a model: they inherit the session/default model, and the Lane models
tab can switch a live lane without editing role files. The optional reference
setup pins `opencode-go/deepseek-v4.1-flash#max` in its reference copies.

| Role | Purpose |
|---|---|
| `planner` | plans, design/review/risky decisions; never executes |
| `verifier` | independent PASS/FAIL verification with evidence |
| `researcher` | read-only investigation and evidence summaries |
| `implementer` | well-specified code changes and file transforms |
| `test-runner` | runs checks, triages failures, reports exit codes |
| `asset-renderer` | image/video/audio production and self-verification |
| `app-operator` | live app/MCP operation, inspection and saving |

The orchestrator is also registered as a primary role and inherits the
session/default model.

The **Lane spec** tab shows this cast and a **Change a role** section with a
predefined prompt and copy button: it tells your own agent to set
`agents.<role>.model` in `~/.config/opencode/opencode.jsonc`, reload, and
confirm via `/api/agent`. Changing a role's prompt, permissions or name means
editing `plugin/lane-agents.mjs` in a checkout and reinstalling the plugin.

This cast is a **reference example, not a whitelist**. The Lanes tab reads each
session's actual `agent` and `model` fields, so custom role agents appear
automatically. The Lane spec tab keeps showing the shipped catalog above.

### Optional reference harness files

`setup/opencode/` contains optional OpenCode reference files. `opencode plugin
add` already supplies the runtime role agents and lane policy; these files are
not required for lanes:

- `AGENTS.md` — optional reference copy of the delegation and lane policy.
- `opencode.jsonc` — optional orchestrator default, delegation depth 1 and
  built-in hints (no global `subagent` deny; role agents enforce their own
  spawn restrictions).
- `agents/*.md` — optional reference copies of the orchestrator and seven roles.
- `rune-settings.json` / `apply-rune-settings.py` — OpenCode stable
  v2.6.4 New navigation layout: Sidebar mode, Manual sort, open tabs grouped
  by project (`settings.v3.navigation`).
- `verify-config.sh` — checks deployed copies, config, agents, model variants
  and the stable layout database.

`./install.sh --setup` (or `--all`) copies missing `AGENTS.md`,
`opencode.jsonc` and `agents/*.md` into `~/.config/opencode` and leaves
identical files alone; existing differing files, symlinks and extra agents are
kept by default. `--force` backs up differing files and symlinks to
`<path>.bak.<timestamp>` and replaces them; `rune-settings.json`,
`apply-rune-settings.py` and `verify-config.sh` stay in this repo and are run
separately. The reference `AGENTS.md` / `agents/*.md` copies are only for the
optional harness extras; installed copies load over the plugin and override the
plugin's runtime role prompts and models. The verifier requires exact copies
and rejects symlinks; after editing any of these files, rerun the installer
(with `--force` to replace kept files). See [`setup/README.md`](setup/README.md).

## Install

The package is a standalone OpenCode plugin (`plugin/`, Rune contract `1.15`;
OpenCode stable `2.6.1`+; Psychoscript JS GUI with an ESM server part). Its
server part registers the orchestrator and seven role agents and injects the
concise lane policy at runtime; the GUI part provides the Lanes and Lane models
panels. It is published as npm `opencode-agent-lanes`. Install from npm or
GitHub:

    opencode plugin add opencode-agent-lanes@latest
    opencode plugin add github:latinovicb/opencode-agent-lanes

Both commands install the runtime plugin (server and GUI) and add its spec to
the global OpenCode configuration. They do not run `install.sh`, write the
optional reference setup files (`AGENTS.md`, `opencode.jsonc`, `agents/*.md`),
or install skills; deploy that optional reference harness explicitly with
`./install.sh --setup` below (non-destructive skip-existing; `--force` backs up
and replaces). `opencode plugin add` accepts npm and Git packages only, not
local paths; for a local package root use `plugins` in OpenCode config pointing
at the repository directory (or `./install.sh --plugin`, which links only the
GUI folder and not the server part), or the copy instructions below.

From a clone:

    git clone https://github.com/latinovicb/opencode-agent-lanes.git
    cd opencode-agent-lanes
    ./install.sh --all

`--all` copies missing and identical optional reference setup files into
`~/.config/opencode` (keeping differing files, symlinks and extra agents; add
`--force` to back them up and replace them) and links `plugin/` to
`~/.local/share/rune-opencode.stable/plugins/opencode-agent-lanes`
(`RUNE_STABLE_DATA_HOME` overrides that path). Use `--setup` to deploy only the
optional reference setup, or `--plugin` to link only the GUI runtime plugin
folder; at least one action is required, and `--force` requires `--setup` or
`--all`. See `./install.sh --help`.

To apply the OpenCode stable sidebar layout, close OpenCode stable first and
run `python3 setup/opencode/apply-rune-settings.py` from the clone. It updates
the stable database; use `--db <path>` for one explicit database. The
`navigation` settings (`sidebarSort`, `manualGroupBy`, `groupBy`, `rowActions`,
`hideAction`, ...)
require OpenCode v2.6.4+; v2.6.3 reverted the earlier #72118 schema and older
builds normalize or ignore these fields. The v2.6.4 native sidebar groups open
tabs by project in Manual sort (and groups Recent sessions by status), but it
no longer shows child sessions; child lanes are shown in the plugin's
**Lanes** and **Lane models** tabs.

Restart OpenCode stable and approve **OpenCode Agent Lanes** under
**Settings → Extensions → Plugins**. The first run asks, and any changed plugin
file asks again.

The runtime plugin is the `plugin/` folder. `--plugin` links only the GUI
folder (not the server part), so README, `SPEC.md` and `setup/` changes do not
invalidate the app's trust hash. `--setup` deploys optional reference copies
non-destructively (use `--force` to back up and replace kept files), so re-run
it after editing the reference files.

To install a copy instead:

    mkdir -p ~/.local/share/rune-opencode.stable/plugins
    cp -r plugin ~/.local/share/rune-opencode.stable/plugins/opencode-agent-lanes

Linux follows XDG and the stable channel uses `rune-opencode.stable`.

## Upgrading old installs

From v0.5.2 the server part automatically repairs an exact historical reference
`opencode.jsonc` on load: it removes the legacy global `subagent: *` deny and keeps a
timestamped `.bak` copy. Customized config is untouched, and the fix applies to existing
clones as well as plugin-add installs; existing sessions pick up the restored `subagent`
tool on the next config reload/prompt.

From v0.5.0 the plugin runtime registers the role agents and injects the lane
policy, so `opencode plugin add` users have no external role or policy files to
clean up. Older clone installs (`install.sh --setup` or `--all`) may have copied
`~/.config/opencode/AGENTS.md` and `agents/*.md` and left old Rune plugin
symlinks; those copies override the plugin's role prompts/models. The
clone-only migration script archives only exact legacy reference copies and old
plugin symlinks:

    ./scripts/migrate-legacy.sh --dry-run   # show what would move
    ./install.sh --migrate-legacy           # archive legacy items

Items move to `~/.config/opencode/legacy/<timestamp>/` preserving relative
paths; custom or differing files, extra agents and already-repaired config are kept.
`opencode plugin update` updates package/config entries but does not archive legacy
agent files; the 0.5.2 plugin repairs the legacy reference `opencode.jsonc` deny itself.
Restart or reload OpenCode after migration. The migration script is not included in the
npm package.

## Checks

Run the same checks CI runs:

    ./scripts/check.sh

## Use

- `/lanes` or **Lanes**: the live dashboard for the routed session. Each lane
  has a **Compact** button; **Compact all** acts on every direct child lane.
- `/lane-models` or **Lane models**: pick a direct child lane (each lane keeps
  a stable color), then choose its provider, model and effort.
- `/lane-spec` or **Lane spec**: the predefined contract and plugin role cast.

**Compact** queues a summary of one lane's history; **Compact all** queues it
for every direct child lane. Requests use the API's default `steer` delivery,
so compaction runs before the lane's next model call. The lane and its session
are kept; compaction is not a reset or deletion. The controls are disabled on a
read-only server, and Compact all continues through per-lane failures and
reports how many queued and failed.

Changing a lane's model applies from its next model call and resets its prompt
cache; the lane keeps its accumulated context. Role agents inherit the
session/default model and are not rewritten by a lane switch.

**Undo** first discards unapplied selections. With no pending changes it
restores the model used before the last Apply, or the role's configured default
when the panel has no history.

## Data and safety

- Reads `GET /api/session?parentID=<sid>&limit=1000`, `GET /api/session/<sid>`,
  `GET /api/model` and `GET /api/agent` from the local OpenCode server.
- Writes only `POST /api/session/<lane>/model` on Apply and
  `POST /api/session/<lane>/compact` on Compact or Compact all, plus one queued
  `POST /api/session/<routed>/synthetic` reminder (`resume: false`) when the
  routed session's model changes.
- Cache hit rate: `cache.read / (input + cache.read)` from each session's
  aggregate token totals; shown as `—` when no tokens are recorded.
- Clipboard is used only by **Copy role prompt** in the Lane spec tab; clicking
  a lane opens its session tab.
- No shell commands, no external network access, no session spawn/interrupt/delete. The
  server part registers role agents and injects the lane policy in memory at startup;
  on startup it also repairs an exact historical reference `opencode.jsonc` by removing
  the legacy global `subagent` deny and backing up the original to
  `opencode.jsonc.bak.<timestamp>`. Customized or symlinked config is never touched.
  A `tool.execute.before` hook repairs a truncated/placeholder `sessionID` on native
  `subagent` calls only when the current session has exactly one direct child lane for
  the requested role; ambiguous or unmatched calls are left unchanged.
- Requires OpenCode stable `2.6.1`+ (Rune plugin contract `1.15`). The shipped
  navigation layout requires OpenCode v2.6.4+.

## Repository layout

- `plugin/` — runtime OpenCode plugin: GUI (`plugin.toml`, `init.js`), server
  (`server.mjs`), legacy-config repair (`legacy-config.mjs`), policy
  (`lane-policy.mjs`) and role agents (`lane-agents.mjs`).
- `package.json` — npm package manifest (single source for publish metadata and version).
- `SPEC.md` — the long-form lane model, lifecycle and cache economics.
- `setup/opencode/` — optional reference harness configuration.
- `install.sh` — `--plugin`, `--setup`, `--all` or `--migrate-legacy` entrypoint.
- `scripts/check.sh`, `scripts/test-server.mjs`, `scripts/publish-plugin.sh`,
  `scripts/migrate-legacy.sh` — local CI checks, server tests, publishing and
  legacy-install migration.

## Publishing

The Rune plugin is its folder. Publish this repository or a release archive and
point users at the install steps above. Keep `plugin/` (`plugin.toml`,
`init.js`, `server.mjs`, `lane-policy.mjs`, `lane-agents.mjs`), `SPEC.md` and
`README.md` together.

The runtime plugin is published to npm as `opencode-agent-lanes`, so the
repository can be installed with `opencode plugin add` from npm or GitHub. The
root `package.json` is the single package manifest source; keep its `version`
in sync with `plugin/plugin.toml`.

    ./scripts/publish-plugin.sh --dry-run   # show the tarball
    ./scripts/publish-plugin.sh             # npm publish

The script stages `package.json`, `README.md`, `SPEC.md`, `CHANGELOG.md`,
`LICENSE` and the `plugin/` layout (`plugin/plugin.toml`, `plugin/init.js`,
`plugin/server.mjs`, `plugin/legacy-config.mjs`, `plugin/lane-policy.mjs`,
`plugin/lane-agents.mjs`), then publishes with `--access public`.

## License

MIT. See [LICENSE](LICENSE).
