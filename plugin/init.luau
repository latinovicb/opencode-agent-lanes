--!strict
-- OpenCode Agent Lanes: the routed parent's subagent lanes, their cache hit rates,
-- and the reusable-context contract. Read-only: clicking a lane copies its
-- sessionID; nothing is spawned, prompted, interrupted or deleted.

local plugin = require("@opencode/plugin")
local ui = require("@opencode/ui")

local CONTRACT = {
	"A lane is a role's working session: one lane per role.",
	"Spawn it on its first real task; then keep it for the session.",
	"Reuse it by sessionID with a delta brief; never re-send shared context.",
	"Never close or delete a lane to tidy up or free a slot.",
	"Reset only when its context is stale or wrong, its model is wrong, or the user asks.",
	"Lanes cannot spawn lanes; name the need in the reply for the parent.",
	"One model per lane; the role's model binding stays fixed.",
	"Spawning pays a cold prefix; reuse pays only the delta.",
}

local ROLES = {
	"planner — glm-5.3 — plans, reviews, risky decisions",
	"verifier — glm-5.3 — independent PASS/FAIL evidence",
	"researcher — deepseek-v4.1-flash — read-only investigation",
	"implementer — deepseek-v4.1-flash — specified code changes",
	"test-runner — deepseek-v4.1-flash — checks and failure triage",
	"asset-renderer — deepseek-v4.1-flash — image/video/audio assets",
	"app-operator — deepseek-v4.1-flash — live app/MCP operations",
}

local function cache_rate(tokens: any): number?
	if not tokens then
		return nil
	end
	local cache = tokens.cache or {}
	local read = cache.read or 0
	local input = tokens.input or 0
	local total = read + input
	if total <= 0 then
		return nil
	end
	return read / total * 100
end

local function rate_label(rate: number?): string
	if not rate then
		return "—"
	end
	return string.format("%.1f%%", rate)
end

return plugin.defineWindow(function(ctx)
	local Sessions = ctx:GetService("Sessions")
	local Server = ctx:GetService("Server")
	local System = ctx:GetService("System")
	local Layout = ctx:GetService("Layout")
	local changed = ctx:CreateSignal()

	Sessions.Changed:Connect(function()
		changed:Fire()
	end)
	Sessions.RoutedChanged:Connect(function()
		changed:Fire()
	end)

	ctx:AddCommand({
		id = "open",
		title = "Lanes: Toggle dashboard",
		description = "Lane count, cache hit rates and the lane contract",
		keywords = "lanes subagents cache tokens reuse",
		section = "session",
		slash = { name = "lanes" },
		requiresSession = true,
		run = function()
			Layout:TogglePanel("main", { transition = "default" })
		end,
	})

	ctx:AddCommand({
		id = "spec",
		title = "Lanes: Show reusable-context contract",
		description = "Open the lane contract shipped with this plugin",
		keywords = "lanes contract reuse specification",
		section = "session",
		slash = { name = "lane-spec" },
		requiresSession = true,
		run = function()
			Layout:TogglePanel("spec", { transition = "default" })
		end,
	})

	ctx:AddPanel({
		id = "main",
		title = "Lanes",
		description = "Subagent lanes and their cache hit rates",
		icon = "window-analytics",
		order = 36,
		render = function(view, props)
			local sid = props.sessionId
			local version = `{sid}:{changed:Version()}`
			local sessions = Server:Resource("/api/session", version)

			return view:Memo("lanes", version, function()
				if sid == "" then
					return ui.text("Open a session to see its lanes.", { size = 13, color = "text-weak", py = 12 })
				end
				if not sessions.json then
					return ui.text("Loading lanes…", { size = 13, color = "text-weak", py = 12 })
				end

				local data = sessions.json.data or {}
				local parent = nil
				local lanes = {}
				for _, item in data do
					if item.id == sid then
						parent = item
					end
					if item.parentID == sid then
						table.insert(lanes, item)
					end
				end
				table.sort(lanes, function(a, b)
					local at = if a.time and a.time.updated then a.time.updated else 0
					local bt = if b.time and b.time.updated then b.time.updated else 0
					return at > bt
				end)

				local parent_rate = cache_rate(parent and parent.tokens)
				local rows = {}
				if #lanes == 0 then
					table.insert(rows, ui.text("No lanes for this session.", { size = 13, color = "text-weak", py = 8 }))
				else
					for _, lane in lanes do
						local model = lane.model or {}
						local title = if lane.title and #lane.title > 0 then lane.title else lane.id
						local detail = string.format(
							"%s · %s · cache %s",
							tostring(lane.agent or "?"),
							tostring(model.id or "?"),
							rate_label(cache_rate(lane.tokens))
						)
						table.insert(rows, ui.row({
							key = `lane-{lane.id}`,
							role = "button",
							label = `{title} ({detail})`,
							w = "full",
							h = 30,
							px = 8,
							gap = 8,
							align = "center",
							radius = 4,
							hover = "surface-hover",
							press = "surface-press",
							hoverGroup = true,
							onPress = view:Handler(function()
								System:CopyText(lane.id)
							end),
						}, {
							ui.text(title, { size = 13, color = "text-strong" }),
							ui.text(detail, { size = 11, color = "text-weak" }),
						}))
					end
				end

				return ui.col({ w = "full", pad = 16, gap = 10, fill = "bg-base" }, {
					ui.row({ w = "full", gap = 24 }, {
						ui.col({ grow = 1, gap = 3 }, {
							ui.text("Lanes", { size = 11, color = "text-weak" }),
							ui.metric({
								value = #lanes,
								text = tostring(#lanes),
								size = 20,
								weight = "semibold",
								color = "text-strong",
							}),
						}),
						ui.col({ grow = 1, gap = 3 }, {
							ui.text("Parent cache hit", { size = 11, color = "text-weak" }),
							ui.metric({
								value = parent_rate or 0,
								text = rate_label(parent_rate),
								size = 20,
								weight = "semibold",
								color = "text-strong",
							}),
						}),
					}),
					ui.text("Click a lane to copy its sessionID; reuse it with a delta brief.", {
						size = 11,
						color = "text-weak",
					}),
					table.unpack(rows),
				})
			end)
		end,
	})

	ctx:AddPanel({
		id = "spec",
		title = "Lane spec",
		description = "The reusable-context contract",
		icon = "window-analytics",
		order = 37,
		render = function(view, props)
			local lines = {}
			for _, line in CONTRACT do
				table.insert(lines, ui.text("• " .. line, { size = 12, color = "text-weak", py = 2 }))
			end
			table.insert(lines, ui.text("Reference cast", { size = 13, color = "text-strong", py = 6 }))
			for _, line in ROLES do
				table.insert(lines, ui.text("• " .. line, { size = 12, color = "text-weak", py = 2 }))
			end
			return ui.col({ w = "full", pad = 16, gap = 8, fill = "bg-base" }, {
				ui.text("Reusable context per lane", { size = 14, color = "text-strong" }),
				ui.text("Shipped as SPEC.md with this plugin.", { size = 11, color = "text-faint" }),
				table.unpack(lines),
			})
		end,
	})
end)
