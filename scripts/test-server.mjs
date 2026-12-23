import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

import server from "../plugin/server.mjs";
import { LANE_AGENTS } from "../plugin/lane-agents.mjs";
import { LANE_POLICY } from "../plugin/lane-policy.mjs";

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

function parseAgentFile(name) {
    const text = readFileSync(path.join(repo, "setup/opencode/agents", `${name}.md`), "utf8");
    const match = text.match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/);
    assert.ok(match, `${name}.md is missing frontmatter`);
    const fields = {};
    const permissions = [];
    const lines = match[1].split("\n");
    let index = 0;
    while (index < lines.length) {
        const line = lines[index];
        if (line.startsWith("permissions:")) {
            index += 1;
            while (index < lines.length && lines[index].startsWith("  - ")) {
                const action = lines[index].split(": ")[1];
                const resource = lines[index + 1].trim().split(": ")[1].replace(/^"|"$/g, "");
                const effect = lines[index + 2].trim().split(": ")[1];
                permissions.push({ action, resource, effect });
                index += 3;
            }
            continue;
        }
        const separator = line.indexOf(": ");
        if (!line.startsWith(" ") && separator > 0) {
            fields[line.slice(0, separator)] = line.slice(separator + 2);
        }
        index += 1;
    }
    return { fields, body: match[2].trim(), permissions };
}

assert.equal(server.id, "opencode-agent-lanes");
assert.equal(typeof server.setup, "function");
assert.equal(LANE_AGENTS.length, 8);

for (const role of LANE_AGENTS) {
    const source = parseAgentFile(role.id);
    assert.equal(role.name, source.fields.name);
    assert.equal(role.description, source.fields.description);
    assert.equal(role.mode, source.fields.mode);
    assert.equal(role.system, source.body);
    const expectedPermissions =
        role.id === "orchestrator"
            ? [{ action: "subagent", resource: "*", effect: "deny" }, ...source.permissions]
            : source.permissions;
    assert.deepEqual(role.permissions, expectedPermissions);
    assert.ok(!Object.prototype.hasOwnProperty.call(role, "model"));
}

const customSeed = {
    id: "custom",
    name: "Custom Agent",
    description: "User-defined agent",
    mode: "subagent",
    system: "Custom prompt",
    hidden: false,
    permissions: [{ action: "edit", resource: "docs/*", effect: "deny" }],
};
const existingPermissions = [{ action: "edit", resource: "docs/*", effect: "deny" }];
const existingModel = { providerID: "custom", id: "keep-me", variant: "max" };
const agents = new Map();
agents.set("custom", structuredClone(customSeed));
agents.set("implementer", {
    id: "implementer",
    name: "Old Implementer",
    description: "Old prompt",
    mode: "subagent",
    system: "Old prompt",
    hidden: true,
    permissions: structuredClone(existingPermissions),
    model: structuredClone(existingModel),
});

function defaultAgent(id) {
    return {
        id,
        name: id,
        description: "",
        mode: "primary",
        system: "",
        hidden: true,
        permissions: [{ action: "env-read", resource: "*", effect: "allow" }],
    };
}

const editor = {
    list: () => [...agents.keys()],
    get: (id) => agents.get(id),
    update(id, transform) {
        let agent = agents.get(id);
        if (!agent) {
            agent = defaultAgent(id);
            agents.set(id, agent);
        }
        transform(agent);
        return agent;
    },
};

let transformSeen = false;
let contextHook = null;
let toolHook = null;
const parentSessionID = "ses_parent0000000000000000";
const researcherChildID = "ses_researcher000000000001";
const verifierChildID = "ses_verifier00000000000002";
let sessionChildren = [
    { id: researcherChildID, parentID: parentSessionID, agent: "researcher", title: "lane" },
    { id: verifierChildID, parentID: parentSessionID, agent: "verifier", title: "lane" },
];
const ctx = {
    agent: {
        async transform(transform) {
            transformSeen = true;
            await transform(editor);
        },
    },
    session: {
        async hook(eventName, callback) {
            assert.equal(eventName, "context");
            contextHook = callback;
        },
        async list(input) {
            return { data: sessionChildren.filter((child) => child.parentID === input.parentID) };
        },
    },
    tool: {
        async hook(eventName, callback) {
            assert.equal(eventName, "execute.before");
            toolHook = callback;
        },
    },
};

process.env.OPENCODE_AGENT_LANES_NO_MIGRATE = "1";
await server.setup(ctx);
assert.equal(transformSeen, true);
assert.equal(typeof contextHook, "function");
assert.equal(typeof toolHook, "function");
assert.equal(agents.size, 9);
assert.deepEqual(agents.get("custom"), customSeed);
assert.deepEqual(agents.get("implementer").model, existingModel);
assert.deepEqual(agents.get("implementer").permissions.slice(0, existingPermissions.length), existingPermissions);
assert.ok(agents.get("implementer").permissions.some((p) => p.action === "subagent" && p.resource === "*" && p.effect === "deny"));

for (const role of LANE_AGENTS) {
    const agent = agents.get(role.id);
    assert.ok(agent, `${role.id} is missing`);
    assert.equal(agent.name, role.name);
    assert.equal(agent.description, role.description);
    assert.equal(agent.mode, role.mode);
    assert.equal(agent.system, role.system);
    assert.equal(agent.hidden, false);
    assert.ok(agent.system.length > 0);
    assert.ok(agent.description.length > 0);
    assert.ok(
        agent.permissions.some((p) => p.action === "subagent" && p.resource === "*" && p.effect === "deny"),
        `${role.id} does not deny subagent spawning`
    );
    if (role.id !== "implementer") {
        assert.ok(!Object.prototype.hasOwnProperty.call(agent, "model"), `${role.id} has a forced model`);
        assert.ok(
            agent.permissions.some((p) => p.action === "env-read" && p.resource === "*" && p.effect === "allow"),
            `${role.id} lost default permissions`
        );
    }
}

const orchestrator = agents.get("orchestrator");
for (const roleId of ["planner", "verifier", "researcher", "implementer", "test-runner", "asset-renderer", "app-operator"]) {
    assert.ok(
        orchestrator.permissions.some(
            (p) => p.action === "subagent" && p.resource === roleId && p.effect === "allow"
        ),
        `orchestrator cannot spawn ${roleId}`
    );
}
for (const roleId of ["planner", "verifier", "researcher", "test-runner"]) {
    assert.ok(
        agents.get(roleId).permissions.some((p) => p.action === "edit" && p.resource === "*" && p.effect === "deny"),
        `${roleId} is not read-only`
    );
}
assert.ok(
    agents.get("planner").permissions.some((p) => p.action === "shell" && p.resource === "*" && p.effect === "deny"),
    "planner can run shell commands"
);

const system = [];
contextHook({ system });
assert.equal(system.length, 1);
assert.deepEqual(system[0], { type: "text", text: LANE_POLICY });
assert.ok(LANE_POLICY.length > 0);
for (const phrase of [
    "one lane per role",
    "delta brief",
    "Never close or delete",
    "Only the top-level session spawns",
    "same files",
    "One model at a time",
    "verifier",
    "lane mode:",
    "no role fits",
    "planner",
    "verifier",
    "researcher",
    "implementer",
    "test-runner",
    "asset-renderer",
    "app-operator",
]) {
    assert.ok(LANE_POLICY.toLowerCase().includes(phrase.toLowerCase()), `policy is missing ${phrase}`);
}
for (const phrase of ["opencode api get", "$OPENCODE_SESSION_ID", "never truncate", "full ses_..."]) {
    assert.ok(LANE_POLICY.includes(phrase), `policy is missing ${phrase}`);
}
assert.ok(!LANE_POLICY.includes("AGENTS.md"), "policy references AGENTS.md");
assert.ok(!/\.md\b/.test(LANE_POLICY), "policy references .md files");
assert.ok(!LANE_POLICY.includes("Minimize reasoning tokens"), "policy includes personal token discipline");

const truncated = { agent: "researcher", description: "Reuse", prompt: "hi", sessionID: "ses" };
assert.equal(
    await toolHook({ tool: "subagent", sessionID: parentSessionID, input: truncated }),
    true,
    "truncated sessionID was not repaired"
);
assert.equal(truncated.sessionID, researcherChildID);

const full = { agent: "verifier", description: "Reuse", prompt: "hi", sessionID: verifierChildID };
assert.equal(await toolHook({ tool: "subagent", sessionID: parentSessionID, input: full }), false);
assert.equal(full.sessionID, verifierChildID);

const missing = { agent: "planner", description: "Reuse", prompt: "hi", sessionID: "ses" };
assert.equal(await toolHook({ tool: "subagent", sessionID: parentSessionID, input: missing }), false);
assert.equal(missing.sessionID, "ses");

sessionChildren = [...sessionChildren, { id: "ses_researcher000000000002", parentID: parentSessionID, agent: "researcher" }];
const ambiguous = { agent: "researcher", description: "Reuse", prompt: "hi", sessionID: "ses" };
assert.equal(await toolHook({ tool: "subagent", sessionID: parentSessionID, input: ambiguous }), false);
assert.equal(ambiguous.sessionID, "ses");

const newLane = { agent: "researcher", description: "New", prompt: "hi" };
assert.equal(await toolHook({ tool: "subagent", sessionID: parentSessionID, input: newLane }), false);
assert.equal(Object.hasOwn(newLane, "sessionID"), false);
assert.equal(await toolHook({ tool: "shell", sessionID: parentSessionID, input: { command: "echo hi" } }), false);

console.log("server plugin test passed");
