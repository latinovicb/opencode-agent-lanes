# OpenCode Agent Lanes

An OpenCode stable (Rune-based) side-panel plugin for **role lanes**. A lane is a
role's long-lived child session (`parentID` = the routed session), not a task.

The plugin shows:

- the routed parent's **lane count**,
- the parent's **Cache-hit** rate and each lane's cache hit rate,
- every direct child lane's **role** (`agent`), **model** and title,
- the shipped **lane contract** and **reference role cast**,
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
  instructions are unchanged and to re-read `AGENTS.md` and load needed skills,
  delivered at the next prompt.

Those are the only writes. It does **not** spawn, interrupt or delete
sessions, write config or files, run shell commands, or make external network
requests. It also does not install or edit the reference setup; the
`setup/opencode` files are separate and optional.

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

### Reference cast and model bindings (predefined)

These are the default role names and model bindings shipped in this
repository's reference setup. The provider is `opencode-go`; all use the
`#max` variant. They are defaults, not a cage: the Lane models tab can switch a
live lane without editing these files.

| Role | Model | Purpose |
|---|---|---|
| `planner` | `deepseek-v4.1-flash#max` | plans, design/review/risky decisions; never executes |
| `verifier` | `deepseek-v4.1-flash#max` | independent PASS/FAIL verification with evidence |
| `researcher` | `deepseek-v4.1-flash#max` | read-only investigation and evidence summaries |
| `implementer` | `deepseek-v4.1-flash#max` | well-specified code changes and file transforms |
| `test-runner` | `deepseek-v4.1-flash#max` | runs checks, triages failures, reports exit codes |
| `asset-renderer` | `deepseek-v4.1-flash#max` | image/video/audio production and self-verification |
| `app-operator` | `deepseek-v4.1-flash#max` | live app/MCP operation, inspection and saving |

The orchestrator also uses `deepseek-v4.1-flash#max` by default.

This cast is a **reference example, not a whitelist**. The Lanes tab reads each
session's actual `agent` and `model` fields, so custom role agents appear
automatically. The Lane spec tab keeps showing the shipped catalog above.

### Reference harness files

`setup/opencode/` contains the applied OpenCode files:

- `AGENTS.md` — the delegation and lane policy.
- `opencode.jsonc` — orchestrator default, delegation depth 1, role allow-list.
- `agents/*.md` — the orchestrator plus the seven roles in the table above.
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
separately. The verifier requires exact copies and rejects symlinks; after
editing any of these files, rerun the installer (with `--force` to replace kept
files). See [`setup/README.md`](setup/README.md).

## Install

The runtime plugin is a Rune GUI plugin folder (`plugin/`, contract `1.15`;
OpenCode stable `2.6.1`+; Psychoscript JS plugins) and is also published as npm
`opencode-agent-lanes`. Install the runtime plugin from npm or GitHub:

    opencode plugin add opencode-agent-lanes@latest
    opencode plugin add github:latinovicb/opencode-agent-lanes

Both commands install only the runtime plugin and add its spec to the global
OpenCode configuration. They do not run `install.sh`, deploy the reference
`AGENTS.md`, `opencode.jsonc` or `agents/*.md`, or install skills; deploy that
reference harness explicitly with `./install.sh --setup` below (non-destructive
skip-existing; `--force` backs up and replaces). `opencode plugin add` accepts
npm and Git packages only, not local paths; for a local folder use
`./install.sh --plugin` or the copy instructions below.

From a clone:

    git clone https://github.com/latinovicb/opencode-agent-lanes.git
    cd opencode-agent-lanes
    ./install.sh --all

`--all` copies missing and identical reference setup files into
`~/.config/opencode` (keeping differing files, symlinks and extra agents; add
`--force` to back them up and replace them) and links `plugin/` to
`~/.local/share/rune-opencode.stable/plugins/opencode-agent-lanes`
(`RUNE_STABLE_DATA_HOME` overrides that path). Use `--setup` to deploy only the
reference setup, or `--plugin` to link only the runtime plugin; at least one
action is required, and `--force` requires `--setup` or `--all`. See
`./install.sh --help`.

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

The runtime plugin is the `plugin/` folder. `--plugin` links only that
folder, so README, `SPEC.md` and `setup/` changes do not invalidate the app's
trust hash. `--setup` deploys copies non-destructively (use `--force` to back up
and replace kept files), so re-run it after editing the reference files.

To install a copy instead:

    mkdir -p ~/.local/share/rune-opencode.stable/plugins
    cp -r plugin ~/.local/share/rune-opencode.stable/plugins/opencode-agent-lanes

Linux follows XDG and the stable channel uses `rune-opencode.stable`.

## Checks

Run the same checks CI runs:

    ./scripts/check.sh

## Use

- `/lanes` or **Lanes**: the live dashboard for the routed session. Each lane
  has a **Compact** button; **Compact all** acts on every direct child lane.
- `/lane-models` or **Lane models**: pick a direct child lane (each lane keeps
  a stable color), then choose its provider, model and effort.
- `/lane-spec` or **Lane spec**: the predefined contract and reference role
  defaults.

**Compact** queues a summary of one lane's history; **Compact all** queues it
for every direct child lane. Requests use the API's default `steer` delivery,
so compaction runs before the lane's next model call. The lane and its session
are kept; compaction is not a reset or deletion. The controls are disabled on a
read-only server, and Compact all continues through per-lane failures and
reports how many queued and failed.

Changing a lane's model applies from its next model call and resets its prompt
cache; the lane keeps its accumulated context. The role defaults in the
reference setup are not changed.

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
- No clipboard use; clicking a lane opens its session tab.
- No file or config writes, no shell commands, no external network access.
- Requires OpenCode stable `2.6.1`+ (Rune plugin contract `1.15`). The shipped
  navigation layout requires OpenCode v2.6.4+.

## Repository layout

- `plugin/` — the runtime OpenCode stable plugin (Rune contract 1.15; `plugin.toml` + `init.js`).
- `package.json` — npm package manifest (single source for publish metadata and version).
- `SPEC.md` — the long-form lane model, lifecycle and cache economics.
- `setup/opencode/` — optional reference harness configuration.
- `install.sh` — `--plugin`, `--setup` or `--all` entrypoint.
- `scripts/check.sh` — local CI checks used by the workflow.

## Publishing

The Rune plugin is its folder. Publish this repository or a release archive and
point users at the install steps above. Keep `plugin/` (`plugin.toml` +
`*.js`), `SPEC.md` and `README.md` together.

The runtime plugin is also published to npm as `opencode-agent-lanes`, so the
repository can be installed with `opencode plugin add` from npm or GitHub. The
root `package.json` is the single package manifest source; keep its `version`
in sync with `plugin/plugin.toml`.

    ./scripts/publish-plugin.sh --dry-run   # show the tarball
    ./scripts/publish-plugin.sh             # npm publish

The script stages `package.json`, `README.md`, `SPEC.md`, `CHANGELOG.md`,
`LICENSE` and the `plugin/` layout (`plugin/plugin.toml`, `plugin/init.js`),
then publishes with `--access public`.

## License

MIT. See [LICENSE](LICENSE).
