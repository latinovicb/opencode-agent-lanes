import { LANE_AGENTS } from "./lane-agents.mjs";
import { LANE_POLICY } from "./lane-policy.mjs";
import { repairLegacyConfig } from "./legacy-config.mjs";

const FULL_SESSION_ID = /^ses_[A-Za-z0-9]{16,}$/;

/**
 * Repair a native subagent call whose sessionID was truncated or replaced by
 * a placeholder (observed as "ses"). Only substitutes when the current session
 * has exactly one direct child lane for the requested agent; otherwise leaves
 * the call untouched so the tool reports its normal error.
 */
export async function repairSubagentSessionID(ctx, event) {
    if (!event || event.tool !== "subagent") return false;
    const input = event.input;
    if (!input || typeof input !== "object" || Array.isArray(input)) return false;
    const raw = input.sessionID;
    if (raw === undefined) return false;
    if (typeof raw === "string" && FULL_SESSION_ID.test(raw)) return false;
    const agent = typeof input.agent === "string" ? input.agent : "";
    if (!agent || !ctx.session || typeof ctx.session.list !== "function") return false;
    let page;
    try {
        page = await ctx.session.list({ parentID: event.sessionID, limit: 1000 });
    } catch {
        return false;
    }
    const children = page && Array.isArray(page.data) ? page.data : Array.isArray(page) ? page : [];
    const matches = children.filter(
        (child) =>
            child &&
            child.agent === agent &&
            typeof child.id === "string" &&
            FULL_SESSION_ID.test(child.id) &&
            (child.parentID === undefined || child.parentID === event.sessionID)
    );
    if (matches.length !== 1) return false;
    input.sessionID = matches[0].id;
    return true;
}

export default {
    id: "opencode-agent-lanes",
    async setup(ctx) {
        if (process.env.OPENCODE_AGENT_LANES_NO_MIGRATE !== "1") {
            try {
                repairLegacyConfig();
            } catch (error) {
                console.warn(
                    "[opencode-agent-lanes] legacy config repair skipped:",
                    error && error.message ? error.message : error,
                );
            }
        }
        await ctx.agent.transform((editor) => {
            for (const role of LANE_AGENTS) {
                editor.update(role.id, (a) => {
                    a.name = role.name;
                    a.description = role.description;
                    a.mode = role.mode;
                    a.system = role.system;
                    a.hidden = false;
                    a.permissions = [...(a.permissions || []), ...role.permissions];
                });
            }
        });
        await ctx.session.hook("context", (event) => {
            event.system.push({ type: "text", text: LANE_POLICY });
        });
        if (ctx.tool && typeof ctx.tool.hook === "function") {
            await ctx.tool.hook("execute.before", (event) => repairSubagentSessionID(ctx, event));
        }
    },
};
