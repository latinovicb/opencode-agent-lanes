import { LANE_AGENTS } from "./lane-agents.mjs";
import { LANE_POLICY } from "./lane-policy.mjs";
import { repairLegacyConfig } from "./legacy-config.mjs";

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
    },
};
