# Reusable-context lane setup

This is the lane setup shipped with the Agent Lanes plugin. It is
self-contained: the dashboard, the contract and the catalog below travel
together with the plugin.

## 1. The lane model

- A lane is a **role's working session**, not a task.
- There is **one lane per role**.
- A lane is created on its first real task, never pre-warmed.
- The lane keeps its accumulated context for the whole parent session.

## 2. Roles

Reference cast; role bindings belong in the harness configuration.

| Role | Purpose | Model in this setup |
|---|---|---|
| planner | plans, design/review/risky decisions; never executes | glm-5.3 |
| verifier | independent PASS/FAIL verification with evidence | glm-5.3 |
| researcher | read-only investigation and evidence summaries | deepseek-v4.1-flash |
| implementer | well-specified code changes and file transforms | deepseek-v4.1-flash |
| test-runner | runs checks, triages failures, reports exit codes | deepseek-v4.1-flash |
| asset-renderer | image/video/audio production and self-verification | deepseek-v4.1-flash |
| app-operator | live app/MCP operation, state inspection and saving | deepseek-v4.1-flash |

Keep at most one lane per role. A second same-role lane is a deliberate
parallel split, not the default.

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
- Keep one model per lane. A model change invalidates its cache.
- Route by affinity: send the task to the lane whose context covers it.
- A wave of independent tasks is one task per existing lane in one message.

## 5. Reset, never tidy

- **Never close or delete a lane to tidy up or free a slot.**
- **DSH:** close_subagent releases the resident slot but keeps the session;
  the same lane rehydrates warm on the next send_message.
- **OpenCode:** there is no close; session delete permanently destroys the
  lane and its context, so it is not cleanup.
- Reset a lane only when its context is stale or wrong, its model is wrong, or
  the user asks.

## 6. Delegation depth

- Only the top-level session spawns lanes.
- A lane cannot create another lane or child. If it needs one, it names the
  role, task and reason in its reply; the parent decides and spawns.
- OpenCode enforces this with experimental.subagent_depth: 1 plus a
  subagent: * deny in every role agent.

## 7. Cache economics

Spawning pays a cold prefix: system prompt, tool catalog and orientation.
Every later turn in the same lane reuses that prefix and usually reads it from
cache. A fresh child per task pays the cold prefix again.

Cache hit rate in this dashboard:

    cache.read / (cache.read + input)

Zero means no cached prompt tokens; 100% means every prompt token was a cache
read. New tool output is always full price; a lane saves re-orientation and the
fixed prefix, not the work itself.

## 8. Inventory

- OpenCode: opencode api get /api/session; lanes are children whose parentID
  is the parent session.
- DSH: list_agents (when mounted).
- Forgetting a lane after a resume or compaction is not a reason to spawn a new
  one; recover the existing sessionID first.

## 9. Dashboard

- **Lanes** tab / /lanes: lane count, parent cache hit, per-lane cache hit,
  and the lane list. Clicking a lane copies its sessionID.
- **Lane spec** tab / /lane-spec: this contract.
- Read-only: no spawn, prompt, interrupt or delete.
