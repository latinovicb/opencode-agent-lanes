// OpenCode Agent Lanes: the routed parent's subagent lanes, their cache hit rates,
// the reusable-context contract, per-lane provider/model/effort switching, and
// lane compaction. It reads lanes through the local OpenCode API, switches a
// lane's model, queues lane compaction, and queues one instruction reminder
// when the routed session's model changes; nothing is spawned, interrupted or
// deleted.
//
// Rune 0.0.0-dev-528+ runs Psychoscript JS plugins (contract 1.15); the previous
// Luau host is gone. This file is the port of init.luau.

const plugin = require("@opencode/plugin");
const ui = require("@opencode/ui");

const CONTRACT = [
    "A lane is a role's working session: one lane per role.",
    "Spawn it on its first real task; then keep it for the session.",
    "Reuse it by sessionID with a delta brief; never re-send shared context.",
    "Never close or delete a lane to tidy up or free a slot.",
    "Reset only when its context is stale or wrong, its model is wrong, or the user asks.",
    "Lanes cannot spawn lanes; name the need in the reply for the parent.",
    "A lane runs one model at a time; switching it applies from the next call and resets its cache.",
    "Spawning pays a cold prefix; reuse pays only the delta.",
];

const ROLES = [
    "planner — plans, design/review/risky decisions; never executes",
    "verifier — independent PASS/FAIL verification with evidence",
    "researcher — read-only investigation and evidence summaries",
    "implementer — well-specified code changes and file transforms",
    "test-runner — runs checks, triages failures, reports exit codes",
    "asset-renderer — image/video/audio production and self-verification",
    "app-operator — live app/MCP operation, inspection and saving",
];

const ROLE_PROMPT = [
    "Update an OpenCode Agent Lanes role agent.",
    "Role: <role> (one of orchestrator, planner, verifier, researcher, implementer, test-runner, asset-renderer, app-operator)",
    "New model and effort: <provider/model#variant>",
    'Edit ~/.config/opencode/opencode.jsonc and set agents.<role>.model under the existing "agents" object; keep everything else unchanged.',
    "Then run `opencode reload` and confirm `opencode api get /api/agent` shows the new model for <role>.",
].join("\n");

const LANE_COLORS = {
    planner: "#4F8EF7",
    verifier: "#9A6CE0",
    researcher: "#2FA8A8",
    implementer: "#38B26B",
    "test-runner": "#E2A33A",
    "asset-renderer": "#D95C5C",
    "app-operator": "#E07B39",
};

const FALLBACK_COLORS = ["#4F8EF7", "#9A6CE0", "#2FA8A8", "#38B26B", "#E2A33A", "#D95C5C", "#E07B39"];

function cacheRate(tokens) {
    if (!tokens) {
        return null;
    }
    const cache = tokens.cache || {};
    const read = cache.read || 0;
    const input = tokens.input || 0;
    const total = read + input;
    if (total <= 0) {
        return null;
    }
    return (read / total) * 100;
}

function rateLabel(rate) {
    if (rate == null) {
        return "—";
    }
    return `${rate.toFixed(1)}%`;
}

function normalizeVariant(value) {
    return value == null || value === "default" ? "" : String(value);
}

function modelRef(model) {
    if (!model) {
        return "?";
    }
    const id = String(model.id || "?");
    const variant = normalizeVariant(model.variant);
    if (variant.length > 0) {
        return `${id}#${variant}`;
    }
    return id;
}

function actualModelKey(model) {
    const m = model || {};
    return `${m.providerID || ""}\t${m.id || ""}\t${normalizeVariant(m.variant)}`;
}

function responseMessage(response) {
    if (!response) {
        return "No response";
    }
    if (response.error) {
        return response.error;
    }
    const body = response.json;
    if (body && typeof body === "object") {
        if (typeof body.error === "string" && body.error) {
            return body.error;
        }
        if (typeof body.message === "string" && body.message) {
            return body.message;
        }
    } else if (typeof body === "string" && body.trim() !== "") {
        return body.slice(0, 300);
    }
    if (typeof response.text === "string" && response.text.trim() !== "") {
        return response.text.slice(0, 300);
    }
    return `HTTP ${response.status}`;
}

function laneColor(agent) {
    const fixed = LANE_COLORS[agent];
    if (fixed) {
        return fixed;
    }
    let sum = 0;
    for (let i = 0; i < agent.length; i += 1) {
        sum = (sum + agent.charCodeAt(i)) % 100000;
    }
    return FALLBACK_COLORS[sum % FALLBACK_COLORS.length];
}

module.exports = plugin.defineWindow((ctx) => {
    const Sessions = ctx.GetService("Sessions");
    const Server = ctx.GetService("Server");
    const System = ctx.GetService("System");
    const Tabs = ctx.GetService("Tabs");
    const Layout = ctx.GetService("Layout");
    const Toast = ctx.GetService("Toast");
    const changed = ctx.CreateSignal();

    const drafts = new Map();
    const errors = new Map();
    const busy = new Map();
    const selectedLane = new Map();
    const history = new Map();
    const compactBusy = new Map();
    const compactErrors = new Map();
    let compactAllBusy = false;
    let applyAllBusy = false;

    async function requestCompaction(lane) {
        try {
            const response = await Server.RequestAsync("POST", `/api/session/${lane.id}/compact`, {});
            if (response && response.ok) {
                return "";
            }
            const message = responseMessage(response);
            compactErrors.set(lane.id, message);
            return message;
        } catch (error) {
            const message = String(error);
            compactErrors.set(lane.id, message);
            return message;
        }
    }

    Sessions.Changed.Connect(() => changed.Fire());
    Sessions.RoutedChanged.Connect(() => changed.Fire());

    const MODEL_SWITCH_REMINDER =
        "The model for this session was switched. Your instructions, tools, skills, role agents and lane policy are unchanged: " +
        "this is not a context reset, and you can continue the current task.";

    Server.OnEvent("session.model.selected").Connect((event) => {
        const sessionID = event && event.data && event.data.sessionID;
        if (!sessionID || !Server.CanWrite()) {
            return;
        }
        const routed = Sessions.Routed();
        if (!routed || routed.id !== sessionID) {
            return;
        }
        Server.RequestAsync("POST", `/api/session/${Server.EncodeUri(sessionID)}/synthetic`, {
            text: MODEL_SWITCH_REMINDER,
            description: "Model switched — instruction reminder",
            delivery: "queue",
            resume: false,
        }).catch(() => {});
    });

    ctx.AddCommand({
        id: "open",
        title: "Lanes: Toggle dashboard",
        description: "Lane count, cache hit rates and the lane contract",
        keywords: "lanes subagents cache tokens reuse",
        section: "session",
        group: "session",
        slash: { name: "lanes" },
        requiresSession: true,
        run: () => {
            Layout.TogglePanel("main", { transition: "default" });
        },
    });

    ctx.AddCommand({
        id: "spec",
        title: "Lanes: Show reusable-context contract",
        description: "Open the lane contract shipped with this plugin",
        keywords: "lanes contract reuse specification",
        section: "session",
        group: "session",
        slash: { name: "lane-spec" },
        requiresSession: true,
        run: () => {
            Layout.TogglePanel("spec", { transition: "default" });
        },
    });

    ctx.AddCommand({
        id: "models",
        title: "Lanes: Change a lane's provider, model and effort",
        description: "Pick a lane, then change its provider, model and effort",
        keywords: "lanes models provider effort variant",
        section: "session",
        group: "session",
        slash: { name: "lane-models" },
        requiresSession: true,
        run: () => {
            Layout.TogglePanel("models", { transition: "default" });
        },
    });

    ctx.AddPanel({
        id: "main",
        title: "Lanes",
        description: "Subagent lanes and their cache hit rates",
        icon: "window-analytics",
        order: 36,
        render: (view, props) => {
            const sid = props.sessionId;
            const version = `${sid}:${changed.Version()}`;
            const childrenResource =
                sid === ""
                    ? null
                    : Server.Resource(`/api/session?parentID=${Server.EncodeUri(sid)}&limit=1000`, version);
            const parentResource = sid === "" ? null : Server.Resource(`/api/session/${Server.EncodeUri(sid)}`, version);
            const memoVersion = `${version}:${childrenResource ? childrenResource.generation : 0}:${
                parentResource ? parentResource.generation : 0
            }`;

            return view.Memo("lanes", memoVersion, () => {
                if (sid === "") {
                    return ui.text("Open a session to see its lanes.", { size: 13, color: "text-weak", py: 12 });
                }
                if (!childrenResource.json) {
                    return ui.text("Loading lanes…", { size: 13, color: "text-weak", py: 12 });
                }

                const data = childrenResource.json.data || [];
                const parent =
                    parentResource.json && parentResource.json.data ? parentResource.json.data : null;
                const lanes = data.filter((item) => item.parentID === sid);
                lanes.sort((a, b) => {
                    const at = (a.time && a.time.updated) || 0;
                    const bt = (b.time && b.time.updated) || 0;
                    return bt - at;
                });

                const writable = Server.CanWrite();
                const parentRate = cacheRate(parent && parent.tokens);
                const lanesCompacting = lanes.some((item) => compactBusy.get(item.id) === true);
                const rows = [];
                if (lanes.length === 0) {
                    rows.push(ui.text("No lanes for this session.", { size: 13, color: "text-weak", py: 8 }));
                } else {
                    for (const lane of lanes) {
                        const title = lane.title && lane.title.length > 0 ? lane.title : lane.id;
                        const detail = `${lane.agent || "?"} · ${modelRef(lane.model)} · cache ${rateLabel(cacheRate(lane.tokens))}`;
                        const compacting = compactBusy.get(lane.id) === true;
                        const error = compactErrors.get(lane.id);
                        const laneChildren = [
                            ui.row({ w: "full", gap: 8, align: "center" }, [
                                ui.row(
                                    {
                                        key: `open-${lane.id}`,
                                        role: "button",
                                        label: `Open ${title} (${detail})`,
                                        grow: 1,
                                        h: 30,
                                        px: 8,
                                        gap: 8,
                                        align: "center",
                                        radius: 4,
                                        hover: "surface-hover",
                                        press: "surface-press",
                                        hoverGroup: true,
                                        onPress: view.Handler(() => {
                                            Tabs.Open({ sessionId: lane.id });
                                        }),
                                    },
                                    [
                                        ui.box({
                                            w: 8,
                                            h: 8,
                                            radius: 4,
                                            fill: ui.hex(laneColor(String(lane.agent || ""))),
                                        }),
                                        ui.text(title, { size: 13, color: "text-strong" }),
                                        ui.text(detail, { size: 11, color: "text-weak" }),
                                    ]
                                ),
                                ui.button({
                                    key: `compact-${lane.id}`,
                                    text: compacting ? "Compacting…" : "Compact",
                                    help: "Queue a context compaction for this lane",
                                    loading: compacting,
                                    disabled: !writable || compactAllBusy || compacting,
                                    onPress: view.Handler(async () => {
                                        if (
                                            !Server.CanWrite() ||
                                            compactAllBusy ||
                                            compactBusy.get(lane.id) === true
                                        ) {
                                            return;
                                        }
                                        compactBusy.set(lane.id, true);
                                        compactErrors.delete(lane.id);
                                        changed.Fire();
                                        try {
                                            const message = await requestCompaction(lane);
                                            if (message === "") {
                                                Server.Invalidate("/api/session");
                                                Toast.Success(
                                                    "Compaction queued",
                                                    `${lane.agent || "?"} · ${title}`
                                                );
                                            } else {
                                                Toast.Error("Lane compaction failed", message);
                                            }
                                        } finally {
                                            compactBusy.delete(lane.id);
                                            changed.Fire();
                                        }
                                    }),
                                }),
                            ]),
                        ];
                        if (error) {
                            laneChildren.push(
                                ui.text(`Compact failed: ${error}`, {
                                    size: 11,
                                    color: "text-weak",
                                    px: 8,
                                    py: 2,
                                })
                            );
                        }
                        rows.push(ui.col({ key: `lane-${lane.id}`, w: "full", gap: 2 }, laneChildren));
                    }
                }

                const children = [
                    ui.row({ w: "full", gap: 24 }, [
                        ui.col({ grow: 1, gap: 3 }, [
                            ui.text("Lanes", { size: 11, color: "text-weak" }),
                            ui.metric({
                                value: lanes.length,
                                text: String(lanes.length),
                                size: 20,
                                weight: "semibold",
                                color: "text-strong",
                            }),
                        ]),
                        ui.col({ grow: 1, gap: 3 }, [
                            ui.text("Cache-hit", { size: 11, color: "text-weak" }),
                            ui.metric({
                                value: parentRate || 0,
                                text: rateLabel(parentRate),
                                size: 20,
                                weight: "semibold",
                                color: "text-strong",
                            }),
                        ]),
                    ]),
                    ui.row({ w: "full", gap: 8, align: "center" }, [
                        ui.text("Click a lane to open it in a tab.", { size: 11, color: "text-weak" }),
                        ui.spacer(),
                        ui.button({
                            key: "compact-all",
                            text: compactAllBusy ? "Compacting all…" : "Compact all",
                            help: "Queue a context compaction for every child lane",
                            loading: compactAllBusy,
                            disabled: !writable || compactAllBusy || lanes.length === 0 || lanesCompacting,
                            onPress: view.Handler(async () => {
                                if (
                                    !Server.CanWrite() ||
                                    compactAllBusy ||
                                    lanes.length === 0 ||
                                    lanes.some((item) => compactBusy.get(item.id) === true)
                                ) {
                                    return;
                                }
                                compactAllBusy = true;
                                for (const item of lanes) {
                                    compactBusy.set(item.id, true);
                                    compactErrors.delete(item.id);
                                }
                                changed.Fire();
                                try {
                                    const results = await Promise.all(
                                        lanes.map((item) => requestCompaction(item))
                                    );
                                    const succeeded = results.filter((message) => message === "").length;
                                    const failed = results.length - succeeded;
                                    const firstError = results.find((message) => message !== "") || "";
                                    if (succeeded > 0) {
                                        Server.Invalidate("/api/session");
                                    }
                                    if (failed === 0) {
                                        Toast.Success(
                                            "Compaction queued",
                                            `${succeeded} ${succeeded === 1 ? "lane" : "lanes"}`
                                        );
                                    } else if (succeeded === 0) {
                                        Toast.Error(
                                            "Lane compaction failed",
                                            `${failed} ${failed === 1 ? "lane" : "lanes"}${firstError ? `: ${firstError}` : ""}`
                                        );
                                    } else {
                                        Toast.Error(
                                            "Lane compaction partially queued",
                                            `${succeeded} queued, ${failed} failed${firstError ? `: ${firstError}` : ""}`
                                        );
                                    }
                                } finally {
                                    compactAllBusy = false;
                                    for (const item of lanes) {
                                        compactBusy.delete(item.id);
                                    }
                                    changed.Fire();
                                }
                            }),
                        }),
                        ui.button({
                            text: "Lane models",
                            onPress: view.Handler(() => {
                                Layout.TogglePanel("models", { transition: "default" });
                            }),
                        }),
                    ]),
                ];
                if (!writable) {
                    children.push(
                        ui.text("This server is read-only; compaction is disabled.", {
                            size: 11,
                            color: "text-weak",
                            py: 2,
                        })
                    );
                }
                children.push(...rows);
                return ui.col(
                    { w: "full", h: "full", scrollY: true, pad: 16, gap: 10, fill: "bg-base" },
                    children
                );
            });
        },
    });

    ctx.AddPanel({
        id: "models",
        title: "Lane models",
        description: "Pick a lane and change its provider, model and effort",
        icon: "window-analytics",
        order: 38,
        render: (view, props) => {
            const sid = props.sessionId;
            const version = `${sid}:${changed.Version()}`;
            const childrenResource =
                sid === ""
                    ? null
                    : Server.Resource(`/api/session?parentID=${Server.EncodeUri(sid)}&limit=1000`, version);
            const parentResource = sid === "" ? null : Server.Resource(`/api/session/${Server.EncodeUri(sid)}`, version);
            const catalog = Server.Resource("/api/model", version);
            const agents = Server.Resource("/api/agent", version);
            const memoVersion = `${version}:${childrenResource ? childrenResource.generation : 0}:${
                parentResource ? parentResource.generation : 0
            }:${catalog.generation}:${agents.generation}`;

            return view.Memo("lane-models", memoVersion, () => {
                if (sid === "") {
                    return ui.text("Open a session to configure its lanes.", { size: 13, color: "text-weak", py: 12 });
                }
                if (!childrenResource.json) {
                    return ui.text("Loading lanes…", { size: 13, color: "text-weak", py: 12 });
                }
                if (!catalog.json) {
                    return ui.text("Loading model catalog…", { size: 13, color: "text-weak", py: 12 });
                }

                const data = childrenResource.json.data || [];
                const lanes = data.filter((item) => item.parentID === sid);
                lanes.sort((a, b) => {
                    const at = (a.time && a.time.updated) || 0;
                    const bt = (b.time && b.time.updated) || 0;
                    return bt - at;
                });
                const parent =
                    parentResource && parentResource.json && parentResource.json.data ? parentResource.json.data : null;

                const providers = [];
                const byProvider = new Map();
                const modelsByKey = new Map();
                for (const m of catalog.json.data || []) {
                    const capabilities = m.capabilities || {};
                    if (m.enabled !== false && capabilities.tools === true) {
                        const provider = String(m.providerID || "");
                        const model = String(m.id || "");
                        if (provider !== "" && model !== "") {
                            if (!byProvider.has(provider)) {
                                byProvider.set(provider, []);
                                providers.push(provider);
                            }
                            byProvider.get(provider).push(m);
                            modelsByKey.set(`${provider}\t${model}`, m);
                        }
                    }
                }
                providers.sort();
                for (const list of byProvider.values()) {
                    list.sort((a, b) => {
                        const an = String(a.name || a.id || "").toLowerCase();
                        const bn = String(b.name || b.id || "").toLowerCase();
                        return an < bn ? -1 : an > bn ? 1 : 0;
                    });
                }

                const agentDefaults = new Map();
                if (agents.json) {
                    for (const agent of agents.json.data || []) {
                        if (agent.id && agent.model) {
                            agentDefaults.set(agent.id, agent.model);
                        }
                    }
                }

                const writable = Server.CanWrite();
                const selected = selectedLane.get(sid);
                let lane = lanes.find((item) => item.id === selected) || null;
                if (!lane && lanes.length > 0) {
                    lane = lanes[0];
                    selectedLane.set(sid, lane.id);
                }
                let rows = null;
                if (lane) {
                    const actual = actualModelKey(lane.model);
                    let draft = drafts.get(lane.id);
                    if (!draft || (!draft.dirty && draft.actual !== actual)) {
                        const current = lane.model || {};
                        draft = {
                            provider: String(current.providerID || ""),
                            model: String(current.id || ""),
                            variant: normalizeVariant(current.variant),
                            actual,
                            dirty: false,
                        };
                        drafts.set(lane.id, draft);
                    }

                    const provider = draft.provider;
                    const model = draft.model;
                    const variant = draft.variant;
                    const providerOptions = [];
                    let hasProvider = false;
                    for (const id of providers) {
                        if (id === provider) {
                            hasProvider = true;
                        }
                        providerOptions.push({ value: id, label: id });
                    }
                    if (provider !== "" && !hasProvider) {
                        providerOptions.unshift({ value: provider, label: `${provider} (current)` });
                    }

                    const modelList = byProvider.get(provider) || [];
                    const modelOptions = [];
                    let hasModel = false;
                    for (const m of modelList) {
                        const id = String(m.id || "");
                        if (id === model) {
                            hasModel = true;
                        }
                        modelOptions.push({
                            value: id,
                            label: `${String(m.name || id)} (${id})`,
                        });
                    }
                    if (model !== "" && !hasModel) {
                        modelOptions.unshift({ value: model, label: `${model} (current)` });
                    }

                    const entry = modelsByKey.get(`${provider}\t${model}`);
                    const variants = entry && entry.variants ? entry.variants : [];
                    const effortOptions = [{ value: "", label: "default" }];
                    let hasEffort = variant === "";
                    for (const v of variants) {
                        const id = String(v.id || "");
                        if (id !== "" && id !== "default") {
                            if (id === variant) {
                                hasEffort = true;
                            }
                            effortOptions.push({ value: id, label: id });
                        }
                    }
                    if (variant !== "" && !hasEffort) {
                        effortOptions.splice(1, 0, { value: variant, label: `${variant} (current)` });
                    }

                    const laneBusy = busy.get(lane.id) === true;
                    const editable = writable && !laneBusy && !applyAllBusy;
                    const role = String(lane.agent || "?");
                    const title = lane.title && lane.title.length > 0 ? lane.title : lane.id;
                    const roleDefault = agentDefaults.get(role);
                    const undoTarget = history.get(lane.id) || roleDefault;
                    const undoAvailable =
                        draft.dirty || (undoTarget != null && actualModelKey(undoTarget) !== actual);
                    const laneChips = [];
                    for (const item of lanes) {
                        const itemRole = String(item.agent || "?");
                        const itemColor = laneColor(itemRole);
                        const isSelected = item.id === lane.id;
                        laneChips.push(
                            ui.box(
                                {
                                    key: item.id,
                                    role: "button",
                                    label: `${itemRole} · ${String(item.title || item.id)}`,
                                    selected: isSelected,
                                    fill: ui.hex(itemColor + (isSelected ? "2E" : "14")),
                                    border: ui.hex(itemColor),
                                    borderWidth: isSelected ? 2 : 1,
                                    radius: 999,
                                    px: 8,
                                    py: 4,
                                    onPress: view.Handler(() => {
                                        selectedLane.set(sid, item.id);
                                        changed.Fire();
                                    }),
                                },
                                [
                                    ui.box({ w: 8, h: 8, radius: 4, fill: ui.hex(itemColor) }),
                                    ui.text(itemRole, { size: 11, color: "text-strong" }),
                                ]
                            )
                        );
                    }

                    rows = [
                        ui.settingsRow({
                            id: "lane-picker",
                            title: "Lane",
                            description: "Choose the lane to change.",
                        }),
                        ui.row({ w: "full", wrap: true, gap: 6, py: 4 }, laneChips),
                        ui.settingsRow(
                            {
                                id: `${lane.id}-provider`,
                                title: "Provider",
                                description: "Provider used by this lane.",
                            },
                            ui.select({
                                value: provider,
                                placeholder: "Provider",
                                options: providerOptions,
                                disabled: !editable,
                                w: 190,
                                onChange: view.Handler((event) => {
                                    const value = event.value;
                                    if (!value || value === "") {
                                        return;
                                    }
                                    const nextModels = byProvider.get(value) || [];
                                    draft.provider = value;
                                    draft.model = nextModels.length > 0 ? String(nextModels[0].id || "") : "";
                                    draft.variant = "";
                                    draft.dirty = true;
                                    changed.Fire();
                                }),
                            })
                        ),
                        ui.settingsRow(
                            {
                                id: `${lane.id}-model`,
                                title: "Model",
                                description: "Model used by this lane.",
                            },
                            ui.select({
                                value: model,
                                placeholder: "Model",
                                options: modelOptions,
                                disabled: !editable || modelOptions.length === 0,
                                w: 190,
                                onChange: view.Handler((event) => {
                                    const value = event.value;
                                    if (!value || value === "") {
                                        return;
                                    }
                                    draft.model = value;
                                    draft.variant = "";
                                    draft.dirty = true;
                                    changed.Fire();
                                }),
                            })
                        ),
                        ui.settingsRow(
                            {
                                id: `${lane.id}-effort`,
                                title: "Effort",
                                description: "Model variant or reasoning effort.",
                            },
                            ui.select({
                                value: variant,
                                placeholder: "Effort",
                                options: effortOptions,
                                disabled: !editable || effortOptions.length <= 1,
                                w: 190,
                                onChange: view.Handler((event) => {
                                    draft.variant = event.value || "";
                                    draft.dirty = true;
                                    changed.Fire();
                                }),
                            })
                        ),
                    ];

                    if (errors.get(lane.id)) {
                        rows.push(
                            ui.text(`Update failed: ${errors.get(lane.id)}`, {
                                size: 11,
                                color: "text-weak",
                                py: 4,
                            })
                        );
                    }

                    rows.push(
                        ui.row({ w: "full", gap: 8, align: "center", py: 4 }, [
                            ui.button({
                                text: laneBusy ? "Applying…" : "Apply",
                                disabled: !editable || !draft.dirty || draft.model === "",
                                loading: laneBusy,
                                onPress: view.Handler(async () => {
                                    busy.set(lane.id, true);
                                    errors.delete(lane.id);
                                    changed.Fire();
                                    const previous = lane.model
                                        ? {
                                              providerID: lane.model.providerID,
                                              id: lane.model.id,
                                              variant: normalizeVariant(lane.model.variant),
                                          }
                                        : null;
                                    const body = {
                                        model: {
                                            id: draft.model,
                                            providerID: draft.provider,
                                        },
                                    };
                                    if (draft.variant !== "") {
                                        body.model.variant = draft.variant;
                                    }
                                    try {
                                        const response = await Server.RequestAsync(
                                            "POST",
                                            `/api/session/${lane.id}/model`,
                                            body
                                        );
                                        if (response && response.ok) {
                                            if (
                                                previous &&
                                                actualModelKey(previous) !==
                                                    actualModelKey({
                                                        providerID: draft.provider,
                                                        id: draft.model,
                                                        variant: draft.variant,
                                                    })
                                            ) {
                                                history.set(lane.id, previous);
                                            }
                                            drafts.delete(lane.id);
                                            Server.Invalidate("/api/session");
                                            Toast.Success("Lane model updated", `${role} · ${modelRef(body.model)}`);
                                        } else {
                                            const message = responseMessage(response);
                                            errors.set(lane.id, message);
                                            Toast.Error("Lane model update failed", message);
                                        }
                                    } catch (error) {
                                        const message = String(error);
                                        errors.set(lane.id, message);
                                        Toast.Error("Lane model update failed", message);
                                    } finally {
                                        busy.delete(lane.id);
                                        changed.Fire();
                                    }
                                }),
                            }),
                            ui.button({
                                text: "Undo",
                                disabled: !editable || !undoAvailable,
                                onPress: view.Handler(async () => {
                                    errors.delete(lane.id);
                                    if (draft.dirty) {
                                        const current = lane.model || {};
                                        draft.provider = String(current.providerID || "");
                                        draft.model = String(current.id || "");
                                        draft.variant = normalizeVariant(current.variant);
                                        draft.dirty = false;
                                        changed.Fire();
                                        return;
                                    }
                                    const target = history.get(lane.id) || roleDefault;
                                    if (!target) {
                                        return;
                                    }
                                    busy.set(lane.id, true);
                                    changed.Fire();
                                    const body = {
                                        model: {
                                            id: String(target.id || ""),
                                            providerID: String(target.providerID || ""),
                                        },
                                    };
                                    const targetVariant = normalizeVariant(target.variant);
                                    if (targetVariant !== "") {
                                        body.model.variant = targetVariant;
                                    }
                                    try {
                                        const response = await Server.RequestAsync(
                                            "POST",
                                            `/api/session/${lane.id}/model`,
                                            body
                                        );
                                        if (response && response.ok) {
                                            history.delete(lane.id);
                                            drafts.delete(lane.id);
                                            Server.Invalidate("/api/session");
                                            Toast.Success("Lane model restored", `${role} · ${modelRef(target)}`);
                                        } else {
                                            const message = responseMessage(response);
                                            errors.set(lane.id, message);
                                            Toast.Error("Lane model undo failed", message);
                                        }
                                    } catch (error) {
                                        const message = String(error);
                                        errors.set(lane.id, message);
                                        Toast.Error("Lane model undo failed", message);
                                    } finally {
                                        busy.delete(lane.id);
                                        changed.Fire();
                                    }
                                }),
                            }),
                            ui.button({
                                text: applyAllBusy ? "Applying to all…" : "Apply to all",
                                help: "Set every lane and the parent orchestrator to this provider, model and effort",
                                disabled:
                                    !writable ||
                                    applyAllBusy ||
                                    laneBusy ||
                                    lanes.length === 0 ||
                                    draft.model === "",
                                loading: applyAllBusy,
                                onPress: view.Handler(async () => {
                                    if (
                                        !Server.CanWrite() ||
                                        applyAllBusy ||
                                        busy.get(lane.id) === true ||
                                        lanes.length === 0 ||
                                        draft.model === ""
                                    ) {
                                        return;
                                    }
                                    const body = {
                                        model: {
                                            id: draft.model,
                                            providerID: draft.provider,
                                        },
                                    };
                                    if (draft.variant !== "") {
                                        body.model.variant = draft.variant;
                                    }
                                    const targetKey = actualModelKey({
                                        providerID: draft.provider,
                                        id: draft.model,
                                        variant: draft.variant,
                                    });
                                    const targets = [];
                                    if (parent && actualModelKey(parent.model) !== targetKey) {
                                        targets.push(parent);
                                    }
                                    for (const item of lanes) {
                                        if (actualModelKey(item.model) !== targetKey) {
                                            targets.push(item);
                                        }
                                    }
                                    if (targets.length === 0) {
                                        Toast.Success(
                                            "Lane models unchanged",
                                            `${modelRef(body.model)} is already set on every lane and the parent`
                                        );
                                        return;
                                    }
                                    applyAllBusy = true;
                                    for (const item of targets) {
                                        busy.set(item.id, true);
                                        errors.delete(item.id);
                                    }
                                    changed.Fire();
                                    const previous = new Map(
                                        targets.map((item) => [
                                            item.id,
                                            item.model
                                                ? {
                                                      providerID: item.model.providerID,
                                                      id: item.model.id,
                                                      variant: normalizeVariant(item.model.variant),
                                                  }
                                                : null,
                                        ])
                                    );
                                    try {
                                        const results = await Promise.all(
                                            targets.map(async (item) => {
                                                try {
                                                    const response = await Server.RequestAsync(
                                                        "POST",
                                                        `/api/session/${item.id}/model`,
                                                        body
                                                    );
                                                    if (response && response.ok) {
                                                        const prev = previous.get(item.id);
                                                        if (prev && actualModelKey(prev) !== targetKey) {
                                                            history.set(item.id, prev);
                                                        }
                                                        drafts.delete(item.id);
                                                        return "";
                                                    }
                                                    const message = responseMessage(response);
                                                    errors.set(item.id, message);
                                                    return message;
                                                } catch (error) {
                                                    const message = String(error);
                                                    errors.set(item.id, message);
                                                    return message;
                                                }
                                            })
                                        );
                                        const succeeded = results.filter((message) => message === "").length;
                                        const failed = results.length - succeeded;
                                        const firstError = results.find((message) => message !== "") || "";
                                        if (succeeded > 0) {
                                            Server.Invalidate("/api/session");
                                        }
                                        if (failed === 0) {
                                            Toast.Success(
                                                "Lane models updated",
                                                `${succeeded} ${succeeded === 1 ? "session" : "sessions"} · ${modelRef(body.model)}`
                                            );
                                        } else if (succeeded === 0) {
                                            Toast.Error(
                                                "Lane model update failed",
                                                `${failed} ${failed === 1 ? "session" : "sessions"}${firstError ? `: ${firstError}` : ""}`
                                            );
                                        } else {
                                            Toast.Error(
                                                "Lane models partially updated",
                                                `${succeeded} updated, ${failed} failed${firstError ? `: ${firstError}` : ""}`
                                            );
                                        }
                                    } finally {
                                        applyAllBusy = false;
                                        for (const item of targets) {
                                            busy.delete(item.id);
                                        }
                                        changed.Fire();
                                    }
                                }),
                            }),
                            ui.spacer(),
                            ui.text(`Current: ${modelRef(lane.model)}`, { size: 11, color: "text-weak" }),
                        ])
                    );

                    rows = ui.settingsList({ title: `${role} · ${title}` }, rows);
                }

                const children = [
                    ui.text("Lane models", { size: 14, color: "text-strong" }),
                    ui.text(
                        "Pick a lane, then choose provider, model and effort. Changes apply from the lane's next model call and reset its prompt cache.",
                        { size: 11, color: "text-weak", py: 2 }
                    ),
                ];
                if (!writable) {
                    children.push(
                        ui.text("This server is read-only; model switching is disabled.", {
                            size: 11,
                            color: "text-weak",
                            py: 2,
                        })
                    );
                }
                if (lane && rows) {
                    children.push(rows);
                } else {
                    children.push(ui.text("No lanes for this session.", { size: 13, color: "text-weak", py: 8 }));
                }
                return ui.col({ w: "full", h: "full", scrollY: true, pad: 16, gap: 10, fill: "bg-base" }, children);
            });
        },
    });

    ctx.AddPanel({
        id: "spec",
        title: "Lane spec",
        description: "The reusable-context contract",
        icon: "window-analytics",
        order: 37,
        render: (view) => {
            const lines = [];
            for (const line of CONTRACT) {
                lines.push(ui.text(`• ${line}`, { size: 12, color: "text-weak", py: 2 }));
            }
            lines.push(ui.text("Plugin role cast", { size: 13, color: "text-strong", py: 6 }));
            lines.push(
                ui.text("Models follow the session/default; switch a live lane in the Lane models tab.", {
                    size: 11,
                    color: "text-faint",
                    pb: 4,
                })
            );
            for (const line of ROLES) {
                lines.push(ui.text(`• ${line}`, { size: 12, color: "text-weak", py: 2 }));
            }
            lines.push(ui.text("Change a role", { size: 13, color: "text-strong", py: 6 }));
            lines.push(
                ui.text(
                    "Roles are registered by the plugin's server part; models inherit the session/default model. Set a role's model in ~/.config/opencode/opencode.jsonc under agents.<role>.model, or paste the prompt below to your own agent. For a live lane without changing defaults, use the Lane models tab. Changing a role's prompt, permissions or name means editing plugin/lane-agents.mjs in a checkout and reinstalling the plugin.",
                    { size: 11, color: "text-weak", py: 2 }
                )
            );
            lines.push(ui.text("Prompt to paste to your agent:", { size: 11, color: "text-faint", py: 4 }));
            for (const line of ROLE_PROMPT.split("\n")) {
                lines.push(ui.text(line, { size: 11, color: "text-weak", py: 1 }));
            }
            lines.push(
                ui.row({ w: "full", gap: 8, align: "center", py: 4 }, [
                    ui.button({
                        key: "copy-role-prompt",
                        text: "Copy role prompt",
                        help: "Copy the role-change prompt to the clipboard",
                        onPress: view.Handler(() => {
                            System.CopyText(ROLE_PROMPT);
                            Toast.Success("Role prompt copied", "Paste it to your agent and fill in <role>.");
                        }),
                    }),
                ])
            );
            return ui.col({ w: "full", h: "full", scrollY: true, pad: 16, gap: 8, fill: "bg-base" }, [
                ui.text("Reusable context per lane", { size: 14, color: "text-strong" }),
                ui.text("Shipped as SPEC.md with this plugin.", { size: 11, color: "text-faint" }),
                ...lines,
            ]);
        },
    });
});
