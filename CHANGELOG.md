# Changelog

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
