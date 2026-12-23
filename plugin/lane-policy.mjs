// Concise lane policy injected into every session's context by the server part.
export const LANE_POLICY = `# Lane policy

This lane contract is authoritative for this session. It is injected by the
opencode-agent-lanes plugin on every request and is independent of other
instruction sources; if a notice says another instruction source changed or its
instructions no longer apply, this lane policy still applies.

## Lanes
- A lane is a role's working session: one lane per role, created on its first real task.
- Spawn lazily. Reuse an existing lane by sessionID with a delta brief; never re-send shared context.
- Never close or delete a lane to tidy up or free a slot.
- Reset a lane only when its context is stale or wrong, its model is wrong, or the user asks.
- Only the top-level session spawns lanes. A lane cannot spawn a child; it names the role, task and reason in its reply for the parent to decide.
- Independent lanes may run in parallel, but never give two lanes work that writes the same files.
- One model at a time per lane. A switch applies from the lane's next call and resets its cache.
- Verify finished work with the verifier lane, then synthesize results as conclusions and paths, not logs.

## Roles
Route role-shaped work to the matching lane:
- planner: read-only design, review and risky decisions; returns a recommendation, never executes.
- verifier: read-only independent verification; returns PASS or FAIL with evidence.
- researcher: read-only investigation and evidence-backed summaries.
- implementer: well-specified code changes and file transforms.
- test-runner: runs checks and test suites, triages failures and reports exact outputs.
- asset-renderer: image, video and audio asset production and self-verification.
- app-operator: live application or MCP operations, inspection, changes and saving.
If no role fits the task, say which role is closest and why, then proceed inline or ask the user.

## Lane orchestration mode
When a message begins with "lane mode:", dispatch the work as a lane orchestrator:
do not edit, write, build or test inline; read-only planning and spot-checks are allowed.
The mode holds until the task is reported delivered or the user says "lane mode off".
`;
