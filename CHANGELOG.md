# Changelog

## 0.5.6 - 2026-12-23

- Injected lane policy now gives the exact inventory command
  `opencode api get "/api/session?parentID=$OPENCODE_SESSION_ID&limit=1000"` and
  requires copying the full `ses_...` `sessionID` (never truncate it).
- Orchestrator role prompt updated to pass the full `sessionID`.
- Server `tool.execute.before` hook repairs a truncated/placeholder
  `sessionID` on native `subagent` calls when the current session has exactly
  one direct child lane for the requested role; ambiguous or unmatched calls
  are left unchanged.

## 0.5.5 - 2026-12-23

- Require re-checking the existing lanes inventory before every `subagent` call;
  reuse an existing role lane by `sessionID` instead of spawning a duplicate.

## 0.5.4 - 2026-12-23

- Expand the injected lane policy with the parallelism ladder, delegate/stay-inline
  rules, role routing, autonomous lane use, verification guidance and
  anti-patterns; no file/config writes, the policy stays injected at runtime.

## 0.5.3 - 2026-12-23

- Clarify in the injected lane policy that it comes from the plugin on every
  request and stays in force even when another instruction source changes or
  stops applying.
- Add a **Change a role** section to the Lane spec tab: explains role model
  overrides in `opencode.jsonc` and shows a predefined prompt with a **Copy
  role prompt** button for editing `agents.<role>.model` with the user's own
  agent; README and SPEC document it.

## 0.5.2 - 2026-12-23

- Server plugin startup now automatically repairs an exact historical reference
  `opencode.jsonc`: removes the legacy global `subagent: *` deny that overrode
  the orchestrator's role allow-list and backs up the original to
  `opencode.jsonc.bak.<timestamp>`. Only files matching known shipped SHA-256
  hashes are changed; customized or symlinked config is untouched.
- This makes plugin upgrades repair the existing-session subagent blocker on
  next config reload without a manual config edit or new session.

## 0.5.1 - 2026-12-23

- Remove the global `subagent: *` deny from the optional reference
  `opencode.jsonc` and verifier: OpenCode applies config-level permissions after
  plugin transforms, so the legacy deny overrode the standalone orchestrator's
  role allow-list and hid the `subagent` tool.
- Extend `scripts/migrate-legacy.sh` to archive exact historical reference
  `opencode.jsonc` copies (which carry that global deny) along with legacy
  `AGENTS.md` / `agents/*.md` and old plugin symlinks; custom or differing
  config, extra agents and user files stay untouched.

## 0.5.0 - 2026-12-23

- Add a standalone server part (`plugin/server.mjs`) that registers the
  orchestrator and seven role agents and injects the concise lane policy into
  every session; no external `AGENTS.md`, role files or `opencode.jsonc` is
  required.
- Role agents inherit the session/default model; the plugin does not force a
  model on new or existing agents, and the orchestrator gets a subagent deny
  rule before its role allow-list.
- The Lane spec panel shows the plugin role cast and notes inherited models;
  the model-switch reminder no longer points at `AGENTS.md` or agent files.
- Package `plugin/server.mjs`, `plugin/lane-policy.mjs` and
  `plugin/lane-agents.mjs` alongside the GUI and docs; bump to 0.5.0.
- Add clone-only `scripts/migrate-legacy.sh` and `install.sh --migrate-legacy`
  (script `--dry-run`) to archive exact legacy reference `AGENTS.md` /
  `agents/*.md` copies and old Rune plugin symlinks under
  `~/.config/opencode/legacy/<timestamp>/`, preserving custom files, extra
  agents and `opencode.jsonc`; `opencode plugin update` does not clean them up.

## 0.4.9 - 2026-12-21

- On `session.model.selected` for the routed session, queue one
  `POST /api/session/<routed>/synthetic` reminder (`resume: false`, `queue`
  delivery) that the model switch changed neither instructions nor tools, and
  to re-read `AGENTS.md` / the agent `.md` and load needed skills.

## 0.4.8 - 2026-12-20

- Rename the Lanes metric label "Parent cache hit" to "Cache-hit".
- **Apply to all** now also switches the routed parent orchestrator, not only
  the direct child lanes; the parent is skipped when already on the target.
- No new endpoints or capabilities: still only
  \`POST /api/session/<id>/model\`.

## 0.4.7 - 2026-12-18

- Add **Apply to all** in the Lane models tab: sets every direct child lane to
  the selected provider, model and effort with one action.
- Each lane keeps its own previous model in history, so per-lane Undo still
  restores it; failures are reported per lane and summarized in a toast.
- Lanes already on the target model are skipped, and the selects, Apply and
  Undo are disabled while the all-lane action runs.
- Add `scripts/publish-plugin.sh` to stage the runtime plugin plus docs and
  publish the npm mirror.
- No new endpoints or capabilities: it uses the existing
  `POST /api/session/<lane>/model` write.

## 0.4.6 - 2026-12-18

- Ship the repository documentation (README, SPEC, CHANGELOG and LICENSE)
  with the npm package; `scripts/publish-plugin.sh` stages `plugin/` plus
  those files and runs `npm publish`.
- No runtime plugin changes.

## 0.4.5 - 2026-12-18

- Click a lane in the **Lanes** panel to open its child session in a tab via
  `Tabs.Open` instead of copying its session ID.
- Declare the `server-write` capability in `plugin.toml` so provider/model
  switching and lane compaction requests are allowed.
- Update the shipped sidebar layout to the OpenCode v2.6.4 schema
  (`settings.v3.navigation`: manual sort, project grouping via
  `manualGroupBy`, pin row action, hide action ask, subagents disabled) and
  drop the legacy `sidebar_view` state; `apply-rune-settings.py` and
  `verify-config.sh` now target v2.6.4.
- Make the repository stable-channel only: remove OpenCode Dev paths,
  `RUNE_DATA_HOME`, `opencode-dev` detection and `--channel`; `install.sh`
  links only the stable plugin folder.
- Re-approve the plugin in **Settings → Extensions → Plugins** after updating
  because `plugin.toml` changed.

## 0.4.4 - 2026-12-17

- Fix the Lanes and Lane models panels to read direct child lanes through
  `GET /api/session?parentID=<sid>&limit=1000` and the routed parent through
  `GET /api/session/<sid>`, so older child lanes are not hidden by the session
  API's default 50-row page.
- Update `rune-settings.json` for OpenCode v2.6.2 New navigation
  (`settings.v3.navigation`: explicit `experimentalEnabled`, project grouping,
  subagents) and apply/verify it in both OpenCode Dev and stable channel
  databases.
- Extend `apply-rune-settings.py` with `--channel dev|stable|all` (default all),
  `RUNE_STABLE_DATA_HOME`, detection of the stable `opencode` window alongside
  `opencode-dev`/`opencode-rune`, and `sidebar_view.show.subagents` enabled by
  default.
- Link `plugin/` into the stable channel's plugin folder when present (or when
  `RUNE_STABLE_DATA_HOME` is set) in `install.sh --plugin`.
- Update README and setup docs for OpenCode Dev + stable and the new navigation
  settings schema.

## 0.4.3 - 2026-12-16

- Update documentation and setup messages for OpenCode Dev (Rune contract
  1.15, `0.0.0-dev-1469`+; still compatible with older OpenCode (Rune)
  `0.0.0-dev-528`+).
- Make `apply-rune-settings.py` detect both `opencode-dev` and
  `opencode-rune` windows before writing the SQLite state.
- Remove the obsolete `opencode-rune --plugin-dir` one-off run instruction.
- No runtime plugin behavior changes beyond the version.

## 0.4.2 - 2026-12-15

- Add **Compact** per lane and **Compact all** in the Lanes tab, queuing
  `POST /api/session/<lane>/compact` with the API's default `steer` delivery.
- Align the Lane spec role catalog with `deepseek-v4.1-flash#max`.
- Make `apply-rune-settings.py` honor `RUNE_DATA_HOME` / `XDG_DATA_HOME` and
  point retry messages at the script itself.
- Clarify setup deployment docs and drop retired DSH references.

## 0.4.1 - 2026-12-13

- Unify the installer: `./install.sh --plugin`, `--setup` or `--all`; the
  setup deployment is copy-based and the README now documents it correctly.
- Add `scripts/check.sh` and a GitHub Actions workflow: JS syntax, bash and
  shellcheck, manifest/config/agent validation, installer dry-run and
  tag/archive tree equality.
- No runtime plugin changes beyond the version.

## 0.4.0 - 2026-12-07

- Reference setup hardening: every role agent declares an explicit `name:` id,
  so OpenCode no longer derives it from the file path (a moved or symlinked
  file can no longer rename the role).
- `setup/opencode/install.sh` deploys the policy, config and agents as copies
  instead of symlinks; re-run it after editing the repo.
- `opencode.jsonc` sets `"update": "notify"` so updates cannot change
  discovery silently.
- `setup/opencode/verify-config.sh` checks deployed copies (regular file +
  `cmp`), derives roles/models from the frontmatter, and asserts the resolved
  `opencode debug agents` set; `--smoke` still spawns a verifier child. It
  retries the config reload, so `install.sh && verify-config.sh` is
  deterministic.
- The runtime plugin is unchanged (contract 1.15).

## 0.3.0 - 2026-12-03

- Port the runtime plugin from Rune's Luau host to the Psychoscript JS API
  (contract 1.15, `entry = "init.js"`). Required for Rune `0.0.0-dev-528`+.
  Same Lanes, Lane models and Lane spec tabs, the same commands and the same
  read-only guarantee.

## 0.2.0 - 2026-12-01

- Add **Lane models** tab and `/lane-models` command: pick a lane, then
  choose its provider, model and effort. Undo discards pending selections or
  restores the previous/role-default model.
- Color-code lane chips and Lanes rows with a stable per-role color.
- Apply through `POST /api/session/<lane>/model`; the change starts on the
  lane's next model call and resets its prompt cache.
- Bump plugin contract to 1.12 for `ui.select`.
- Update the lane contract and docs: one model at a time; switching is allowed.
- No spawn, prompt, interrupt, delete or config/file writes.

## 0.1.0 - 2026-11-30

- Initial **OpenCode Agent Lanes** (`opencode-agent-lanes`) Rune plugin.
- Lanes tab: parent lane count, parent and per-lane cache hit rate, lane list,
  click-to-copy session IDs.
- Lane spec tab and `/lane-spec` command with the reusable-context contract.
- Self-contained OpenCode reference setup under `setup/opencode`: policy,
  config, eight role agents, Rune settings applier and verifier.
- Installer links only `plugin/` into Rune's user plugin folder.
