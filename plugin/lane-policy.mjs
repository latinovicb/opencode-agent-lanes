// Concise lane policy injected into every session's context by the server part.
export const LANE_POLICY = `# Lane policy

This lane contract is authoritative for this session. It is injected by the
opencode-agent-lanes plugin on every request and is independent of other
instruction sources; if a notice says another instruction source changed or its
instructions no longer apply, this lane policy still applies.

## Lanes
- A lane is a role's working session: one lane per role, created on its first real task.
- Spawn lazily. Reuse an existing lane by sessionID with a delta brief; never re-send shared context.
- Before every subagent call, re-check the existing lanes inventory: run opencode api get "/api/session?parentID=$OPENCODE_SESSION_ID&limit=1000" (or use the Lanes tab). If a lane for the target role already exists, pass its full ses_... sessionID with a delta brief; never truncate the sessionID. Do not spawn a fresh lane. Omitting sessionID creates a duplicate and is only for a deliberate parallel split — say why in one line.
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

## Parallelism ladder and delegation
Take the lowest rung of the ladder that fits. Delegate role-shaped work to the
matching lane on your own; do not wait for the user to ask or remind you.
1. Inline parallel tool calls for lookups, small edits, quick commands and checks.
2. A lane when work matches a role below, needs a separate context, LLM judgment, or independent verification.
Use the lanes accordingly:
- design, review, or a risky or irreversible decision: planner;
- open-ended investigation or evidence gathering: researcher;
- well-specified code changes or file transforms: implementer;
- running checks or tests and triaging failures: test-runner;
- independent verification of finished work: verifier;
- asset production: asset-renderer;
- live application or MCP operations: app-operator.
Stay inline for a trivial edit, lookup or quick sequential command; if a larger
task stays inline, say why in one line.

## Verification
Use the verifier lane for independent verification of finished work: give it the
artifact and acceptance criteria, reuse the existing verifier lane by sessionID
with a delta brief, and report its PASS/FAIL verdict with evidence, not logs.
Fix FAIL findings and re-verify in the same lane.

## Anti-patterns
- One fresh child per task or a duplicate lane for one role.
- Calling subagent without checking the existing lanes inventory first.
- Passing a truncated or placeholder lane sessionID (always copy the full ses_... id).
- Waiting for the user to ask for a lane, or staying inline when a role clearly fits.
- Re-sending shared context instead of a delta brief.
- Bypassing the role allow-list.

## Lane orchestration mode
When a message begins with "lane mode:", dispatch the work as a lane orchestrator:
do not edit, write, build or test inline; read-only planning and spot-checks are allowed.
The mode holds until the task is reported delivered or the user says "lane mode off".
`;
