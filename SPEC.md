# Reusable-context lane setup

This is the lane setup shipped with the OpenCode Agent Lanes plugin. It is
self-contained: the dashboard, the contract and the catalog below travel
together with the plugin.

## 1. The lane model

- A lane is a **role's working session**, not a task.
- There is **one lane per role**.
- A lane is created on its first real task, never pre-warmed.
- The lane keeps its accumulated context for the whole parent session.
- A lane runs one model at a time. The Lane models tab can switch it; the
  switch applies from the next model call and resets the prompt cache.

## 2. Roles

The plugin runtime registers the orchestrator and the seven role agents below,
including their prompts, modes and permission rules, and injects the concise
lane policy. Role agents inherit the session/default model; an optional role
agent override or the optional reference setup can pin a model such as
`deepseek-v4.1-flash#max`.

| Role | Purpose |
|---|---|
| planner | plans, design/review/risky decisions; never executes |
| verifier | independent PASS/FAIL verification with evidence |
| researcher | read-only investigation and evidence summaries |
| implementer | well-specified code changes and file transforms |
| test-runner | runs checks, triages failures, reports exit codes |
| asset-renderer | image/video/audio production and self-verification |
| app-operator | live app/MCP operation, state inspection and saving |

Keep at most one lane per role. A second same-role lane is a deliberate
parallel split, not the default.

### Changing a role

Role models can be overridden in `~/.config/opencode/opencode.jsonc` under
`agents.<role>.model`; the plugin registers each role's prompt, mode and
permissions in `plugin/lane-agents.mjs` and omits role models so they inherit
the session/default model. Paste this prompt to your own agent for a model or
effort change:

```text
Update an OpenCode Agent Lanes role agent.
Role: <role> (one of orchestrator, planner, verifier, researcher, implementer, test-runner, asset-renderer, app-operator)
New model and effort: <provider/model#variant>
Edit ~/.config/opencode/opencode.jsonc and set agents.<role>.model under the existing "agents" object; keep everything else unchanged.
Then run `opencode reload` and confirm `opencode api get /api/agent` shows the new model for <role>.
```

The Lane spec tab shows the same prompt with a **Copy role prompt** button.
For a live lane without changing defaults, use the Lane models tab. Changing a
role's prompt, permissions or name means editing `plugin/lane-agents.mjs` in a
checkout and reinstalling the plugin.

## 3. Lifecycle

1. **Cast lazily.** Start a lane on its first real task.
2. **Orient first.** The first brief carries project purpose, conventions, key
   paths and how to verify. That cold prefix is capital.
3. **Keep the id.** The durable sessionID is the lane handle. Keep it in the
   conversation; after a resume or compaction, recover it from the inventory.
4. **Reuse.** Every later task goes back to the same lane.

## 4. Reuse protocol

- Continue the lane with a **delta brief**: goal, exact paths, constraints,
  deliverable, verification, and what changed since its last task.
- Open the brief with: **"New task — prior context may not apply."**
- Never re-send context the lane already holds.
- Keep one model at a time per lane. A switch is allowed, but it applies from
  the lane's next call and invalidates its cache.
- Route by affinity: send the task to the lane whose context covers it.
- A wave of independent tasks is one task per existing lane in one message.

## 5. Reset, never tidy

- **Never close or delete a lane to tidy up or free a slot.**
- **OpenCode:** there is no close; session delete permanently destroys the
  lane and its context, so it is not cleanup.
- Reset a lane only when its context is stale or wrong, its model is wrong, or
  the user asks.

## 6. Delegation depth

- Only the top-level session spawns lanes.
- A lane cannot create another lane or child. If it needs one, it names the
  role, task and reason in its reply; the parent decides and spawns.
- The plugin gives every role agent a `subagent: *` deny; the orchestrator has
  that deny before its allow-list for the seven roles. The optional reference
  setup adds `experimental.subagent_depth: 1` and must not add a global
  `subagent` deny (config-level permissions apply after plugin transforms and
  would override the orchestrator's role allow-list).

## 7. Context reuse and cache economics

A reused lane is the same child session, so its accumulated conversation and
tool history stay with it. Sending a delta brief continues that context instead
of rebuilding it. The point is to reduce full-price input tokens and
re-orientation: a fresh child per task pays the system prompt, tool catalog and
orientation again, while a reused lane sends the cached portion of that prefix
as `cache.read` instead of fresh input.

- Cache warmth depends on the model and provider; the dashboard's hit rate
  shows what actually happened. The delta brief and new tool output are fresh
  input.
- A model switch invalidates the cache; use the Lane models tab deliberately.
- New tool output is always full price; reuse saves the prefix, not the work.
- A lane whose context is stale or wrong should be reset; cache savings are not
  a reason to keep bad context.

Cache hit rate in this dashboard:

    cache.read / (cache.read + input)

Zero means no cached prompt tokens; 100% means every prompt token was a cache
read.

## 8. Inventory

- OpenCode: opencode api get /api/session; lanes are children whose parentID
  is the parent session.
- Forgetting a lane after a resume or compaction is not a reason to spawn a new
  one; recover the existing sessionID first.

## 9. Dashboard

- **Lanes** tab / /lanes: lane count, the parent's **Cache-hit** metric, per-lane cache hit,
  and the lane list. Each lane has a stable color dot, a **Compact** button,
  and clicking the lane opens it in a tab. **Compact all** queues a
  compaction for every direct child lane.
- **Lane models** tab / /lane-models: colored lane chips, then provider, model
  and effort. Each lane keeps a stable per-role color. Apply sends only the
  lane's session model switch. Undo discards pending selections, or restores
  the previous/role-default model.
- **Lane spec** tab / /lane-spec: this contract and the plugin role cast.
- Side effects: no spawn, interrupt or delete; no shell or network use. The 0.5.2 server
  part may rewrite an exact historical reference `opencode.jsonc` on load to remove the
  legacy global `subagent` deny, keeping a `.bak.<timestamp>` copy; customized config is
  never changed. Other setup effects are in-memory role registration, context policy
  injection, and repair of a truncated/placeholder `sessionID` on native `subagent` calls
  when exactly one direct child lane matches the requested role (0.5.6).
  Writes are `POST /api/session/<lane>/model` on model Apply,
  `POST /api/session/<lane>/compact` on Compact or Compact all, and one queued
  `POST /api/session/<routed>/synthetic` reminder (`resume: false`) when the
  routed session's model changes.

## 10. Per-lane model selection

- Options come from `GET /api/model`: provider id, model id and the model's
  variant/effort ids.
- Apply uses `POST /api/session/<lane>/model`; the lane keeps its accumulated
  context, but its prompt cache is invalidated because the model changed.
- The change starts from the lane's next model call. It does not rewrite the
  role's agent file or change the defaults for future lanes.
- One model at a time per lane. A switch is not a context reset; reset the lane
  separately when its context is stale or wrong.
- Undo first discards unapplied changes. With no pending changes it switches
  back to the model recorded before the last Apply, or to the role's configured
  default when no history exists.
- **Apply to all** sends the same model switch for every direct child lane and
  the routed parent orchestrator. Lanes already on the target are skipped. Each
  lane records its own previous model, so Undo remains per lane; failures are
  kept per lane and summarized in a toast.

## 11. Lane compaction

- **Compact** queues a summary of one lane's history with
  `POST /api/session/<lane>/compact` and an empty JSON body `{}`;
  **Compact all** sends the same request for every direct child lane.
- The API's default `steer` delivery is used: compaction runs before the lane's
  next model call, ahead of queued messages. It is queued, not immediate.
- Compaction keeps the lane and its session; it does not delete or reset it.
- Both actions are disabled when `Server.CanWrite()` is false or when no lane
  exists. Requests show loading state and keep failures inline per lane;
  Compact all continues through failures and reports how many lanes queued and
  how many failed.
