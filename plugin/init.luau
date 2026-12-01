--!strict
-- OpenCode Agent Lanes: the routed parent's subagent lanes, their cache hit rates,
-- the reusable-context contract, and per-lane provider/model/effort switching.
-- It reads lanes and switches a lane's model through the local OpenCode API;
-- nothing is spawned, prompted, interrupted or deleted.

local plugin = require("@opencode/plugin")
local ui = require("@opencode/ui")

local CONTRACT = {
	"A lane is a role's working session: one lane per role.",
	"Spawn it on its first real task; then keep it for the session.",
	"Reuse it by sessionID with a delta brief; never re-send shared context.",
	"Never close or delete a lane to tidy up or free a slot.",
	"Reset only when its context is stale or wrong, its model is wrong, or the user asks.",
	"Lanes cannot spawn lanes; name the need in the reply for the parent.",
	"A lane runs one model at a time; switching it applies from the next call and resets its cache.",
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

local function model_ref(model: any): string
	if not model then
		return "?"
	end
	local id = tostring(model.id or "?")
	local variant = tostring(model.variant or "")
	if #variant > 0 then
		return id .. "#" .. variant
	end
	return id
end

local function actual_model_key(model: any): string
	local m = model or {}
	return tostring(m.providerID or "") .. "\t" .. tostring(m.id or "") .. "\t" .. tostring(m.variant or "")
end

local LANE_COLORS = {
	planner = "#4F8EF7",
	verifier = "#9A6CE0",
	researcher = "#2FA8A8",
	implementer = "#38B26B",
	["test-runner"] = "#E2A33A",
	["asset-renderer"] = "#D95C5C",
	["app-operator"] = "#E07B39",
}

local FALLBACK_COLORS = { "#4F8EF7", "#9A6CE0", "#2FA8A8", "#38B26B", "#E2A33A", "#D95C5C", "#E07B39" }

local function lane_color(agent: string): string
	local fixed = LANE_COLORS[agent]
	if fixed then
		return fixed
	end
	local sum = 0
	for i = 1, #agent do
		sum = (sum + string.byte(agent, i)) % 100000
	end
	return FALLBACK_COLORS[(sum % #FALLBACK_COLORS) + 1]
end

return plugin.defineWindow(function(ctx)
	local Sessions = ctx:GetService("Sessions")
	local Server = ctx:GetService("Server")
	local System = ctx:GetService("System")
	local Layout = ctx:GetService("Layout")
	local changed = ctx:CreateSignal()
	local Toast = ctx:GetService("Toast")
	local drafts: { [string]: any } = {}
	local errors: { [string]: string } = {}
	local busy: { [string]: boolean } = {}
	local selected_lane: { [string]: string } = {}
	local history: { [string]: any } = {}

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

	ctx:AddCommand({
		id = "models",
		title = "Lanes: Change a lane's provider, model and effort",
		description = "Pick a lane, then change its provider, model and effort",
		keywords = "lanes models provider effort variant",
		section = "session",
		slash = { name = "lane-models" },
		requiresSession = true,
		run = function()
			Layout:TogglePanel("models", { transition = "default" })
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
							model_ref(lane.model),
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
							ui.box({
								w = 8,
								h = 8,
								radius = 4,
								fill = ui.hex(lane_color(tostring(lane.agent or ""))),
							}),
							ui.text(title, { size = 13, color = "text-strong" }),
							ui.text(detail, { size = 11, color = "text-weak" }),
						}))
					end
				end

				return ui.col({ w = "full", h = "full", scrollY = true, pad = 16, gap = 10, fill = "bg-base" }, {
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
					ui.row({ w = "full", gap = 8, align = "center" }, {
						ui.text("Click a lane to copy its sessionID.", {
							size = 11,
							color = "text-weak",
						}),
						ui.spacer(),
						ui.button({
							text = "Lane models",
							onPress = view:Handler(function()
								Layout:TogglePanel("models", { transition = "default" })
							end),
						}),
					}),
					table.unpack(rows),
				})
			end)
		end,
	})

	ctx:AddPanel({
		id = "models",
		title = "Lane models",
		description = "Pick a lane and change its provider, model and effort",
		icon = "window-analytics",
		order = 38,
		render = function(view, props)
			local sid = props.sessionId
			local version = string.format("%s:%s", sid, tostring(changed:Version()))
			local sessions = Server:Resource("/api/session", version)
			local catalog = Server:Resource("/api/model", version)
			local agents = Server:Resource("/api/agent", version)

			return view:Memo("lane-models", version, function()
				if sid == "" then
					return ui.text("Open a session to configure its lanes.", { size = 13, color = "text-weak", py = 12 })
				end
				if not sessions.json then
					return ui.text("Loading lanes…", { size = 13, color = "text-weak", py = 12 })
				end
				if not catalog.json then
					return ui.text("Loading model catalog…", { size = 13, color = "text-weak", py = 12 })
				end

				local data = sessions.json.data or {}
				local lanes = {}
				for _, item in data do
					if item.parentID == sid then
						table.insert(lanes, item)
					end
				end
				table.sort(lanes, function(a, b)
					local at = if a.time and a.time.updated then a.time.updated else 0
					local bt = if b.time and b.time.updated then b.time.updated else 0
					return at > bt
				end)

				local providers = {}
				local by_provider = {}
				local models_by_key = {}
				for _, m in catalog.json.data or {} do
					local capabilities = m.capabilities or {}
					if m.enabled ~= false and capabilities.tools == true then
						local provider = tostring(m.providerID or "")
						local model = tostring(m.id or "")
						if provider ~= "" and model ~= "" then
							if not by_provider[provider] then
								by_provider[provider] = {}
								table.insert(providers, provider)
							end
							table.insert(by_provider[provider], m)
							models_by_key[provider .. "\t" .. model] = m
						end
					end
				end
				table.sort(providers)
				for _, list in pairs(by_provider) do
					table.sort(list, function(a, b)
						local an = string.lower(tostring(a.name or a.id or ""))
						local bn = string.lower(tostring(b.name or b.id or ""))
						return an < bn
					end)
				end

				local agent_defaults = {}
				if agents.json then
					for _, agent in agents.json.data or {} do
						if agent.id and agent.model then
							agent_defaults[agent.id] = agent.model
						end
					end
				end

				local writable = Server:CanWrite()
				local selected = selected_lane[sid]
				local lane = nil
				for _, item in lanes do
					if item.id == selected then
						lane = item
					end
				end
				if not lane and #lanes > 0 then
					lane = lanes[1]
					selected_lane[sid] = lane.id
				end
				local rows = nil
				if lane then
					local actual = actual_model_key(lane.model)
					local draft = drafts[lane.id]
					if not draft or (not draft.dirty and draft.actual ~= actual) then
						local current = lane.model or {}
						draft = {
							provider = tostring(current.providerID or ""),
							model = tostring(current.id or ""),
							variant = tostring(current.variant or ""),
							actual = actual,
							dirty = false,
						}
						drafts[lane.id] = draft
					end

					local provider = draft.provider
					local model = draft.model
					local variant = draft.variant
					local provider_options = {}
					local has_provider = false
					for _, id in providers do
						if id == provider then
							has_provider = true
						end
						table.insert(provider_options, { value = id, label = id })
					end
					if provider ~= "" and not has_provider then
						table.insert(provider_options, 1, { value = provider, label = provider .. " (current)" })
					end

					local model_list = by_provider[provider] or {}
					local model_options = {}
					local has_model = false
					for _, m in model_list do
						local id = tostring(m.id or "")
						if id == model then
							has_model = true
						end
						table.insert(model_options, {
							value = id,
							label = string.format("%s (%s)", tostring(m.name or id), id),
						})
					end
					if model ~= "" and not has_model then
						table.insert(model_options, 1, { value = model, label = model .. " (current)" })
					end

					local entry = models_by_key[provider .. "\t" .. model]
					local variants = if entry and entry.variants then entry.variants else {}
					local effort_options = { { value = "", label = "default" } }
					local has_effort = variant == ""
					for _, v in variants do
						local id = tostring(v.id or "")
						if id ~= "" then
							if id == variant then
								has_effort = true
							end
							table.insert(effort_options, { value = id, label = id })
						end
					end
					if variant ~= "" and not has_effort then
						table.insert(effort_options, 2, { value = variant, label = variant .. " (current)" })
					end

					local lane_busy = busy[lane.id] == true
					local editable = writable and not lane_busy
					local role = tostring(lane.agent or "?")
					local title = tostring(lane.title or lane.id)
					local role_default = agent_defaults[role]
					local undo_target = history[lane.id] or role_default
					local undo_available = draft.dirty or (undo_target ~= nil and actual_model_key(undo_target) ~= actual)
					local lane_chips = {}
					for _, item in lanes do
						local item_role = tostring(item.agent or "?")
						local item_color = lane_color(item_role)
						local is_selected = item.id == lane.id
						table.insert(lane_chips, ui.box({
							key = item.id,
							role = "button",
							label = item_role .. " · " .. tostring(item.title or item.id),
							selected = is_selected,
							fill = ui.hex(item_color .. (if is_selected then "2E" else "14")),
							border = ui.hex(item_color),
							borderWidth = if is_selected then 2 else 1,
							radius = 999,
							px = 8,
							py = 4,
							onPress = view:Handler(function()
								selected_lane[sid] = item.id
								changed:Fire()
							end),
						}, {
							ui.box({ w = 8, h = 8, radius = 4, fill = ui.hex(item_color) }),
							ui.text(item_role, { size = 11, color = "text-strong" }),
						}))
					end

					rows = {
						ui.settingsRow({
							id = "lane-picker",
							title = "Lane",
							description = "Choose the lane to change.",
						}, nil),
						ui.row({ w = "full", wrap = true, gap = 6, py = 4 }, lane_chips),
						ui.settingsRow({
							id = lane.id .. "-provider",
							title = "Provider",
							description = "Provider used by this lane.",
						}, ui.select({
							value = provider,
							placeholder = "Provider",
							options = provider_options,
							disabled = not editable,
							w = 190,
							onChange = view:Handler(function(event)
								local value = event.value
								if not value or value == "" then
									return
								end
								local next_models = by_provider[value] or {}
								draft.provider = value
								draft.model = if #next_models > 0 then tostring(next_models[1].id or "") else ""
								draft.variant = ""
								draft.dirty = true
								changed:Fire()
							end),
						})),
						ui.settingsRow({
							id = lane.id .. "-model",
							title = "Model",
							description = "Model used by this lane.",
						}, ui.select({
							value = model,
							placeholder = "Model",
							options = model_options,
							disabled = not editable or #model_options == 0,
							w = 190,
							onChange = view:Handler(function(event)
								local value = event.value
								if not value or value == "" then
									return
								end
								draft.model = value
								draft.variant = ""
								draft.dirty = true
								changed:Fire()
							end),
						})),
						ui.settingsRow({
							id = lane.id .. "-effort",
							title = "Effort",
							description = "Model variant or reasoning effort.",
						}, ui.select({
							value = variant,
							placeholder = "Effort",
							options = effort_options,
							disabled = not editable or #effort_options <= 1,
							w = 190,
							onChange = view:Handler(function(event)
								draft.variant = event.value or ""
								draft.dirty = true
								changed:Fire()
							end),
						})),
					}

					if errors[lane.id] then
						table.insert(rows, ui.text("Update failed: " .. errors[lane.id], {
							size = 11,
							color = "text-weak",
							py = 4,
						}))
					end

					table.insert(rows, ui.row({
						w = "full",
						gap = 8,
						align = "center",
						py = 4,
					}, {
						ui.button({
							text = if lane_busy then "Applying…" else "Apply",
							disabled = not editable or not draft.dirty or draft.model == "",
							loading = lane_busy,
							onPress = view:Handler(function()
								busy[lane.id] = true
								errors[lane.id] = nil
								changed:Fire()
								local previous = if lane.model then {
									providerID = lane.model.providerID,
									id = lane.model.id,
									variant = lane.model.variant,
								} else nil
								local body = {
									model = {
										id = draft.model,
										providerID = draft.provider,
									},
								}
								if draft.variant ~= "" then
									body.model.variant = draft.variant
								end
								local ok, response = pcall(function()
									return Server:RequestAsync("POST", "/api/session/" .. lane.id .. "/model", body)
								end)
								busy[lane.id] = nil
								if ok and response and response.ok then
									if previous and actual_model_key(previous) ~= actual_model_key({ providerID = draft.provider, id = draft.model, variant = draft.variant }) then
										history[lane.id] = previous
									else
										history[lane.id] = nil
									end
									drafts[lane.id] = nil
									Server:Invalidate("/api/session")
									Toast:Success("Lane model updated", role .. " · " .. model_ref(body.model))
								else
									local message
									if not ok then
										message = tostring(response)
									elseif response then
										message = response.error or ("HTTP " .. tostring(response.status))
									else
										message = "No response"
									end
									errors[lane.id] = message
									Toast:Error("Lane model update failed", message)
								end
								changed:Fire()
							end),
						}),
						ui.button({
							text = "Undo",
							disabled = not editable or not undo_available,
							onPress = view:Handler(function()
								errors[lane.id] = nil
								if draft.dirty then
									local current = lane.model or {}
									draft.provider = tostring(current.providerID or "")
									draft.model = tostring(current.id or "")
									draft.variant = tostring(current.variant or "")
									draft.dirty = false
									changed:Fire()
									return
								end
								local target = history[lane.id] or role_default
								if not target then
									return
								end
								busy[lane.id] = true
								changed:Fire()
								local body = {
									model = {
										id = tostring(target.id or ""),
										providerID = tostring(target.providerID or ""),
									},
								}
								local variant = tostring(target.variant or "")
								if variant ~= "" then
									body.model.variant = variant
								end
								local ok, response = pcall(function()
									return Server:RequestAsync("POST", "/api/session/" .. lane.id .. "/model", body)
								end)
								busy[lane.id] = nil
								if ok and response and response.ok then
									history[lane.id] = nil
									drafts[lane.id] = nil
									Server:Invalidate("/api/session")
									Toast:Success("Lane model restored", role .. " · " .. model_ref(target))
								else
									local message
									if not ok then
										message = tostring(response)
									elseif response then
										message = response.error or ("HTTP " .. tostring(response.status))
									else
										message = "No response"
									end
									errors[lane.id] = message
									Toast:Error("Lane model undo failed", message)
								end
								changed:Fire()
							end),
						}),
						ui.spacer(),
						ui.text("Current: " .. model_ref(lane.model), {
							size = 11,
							color = "text-weak",
						}),
					}))

					rows = ui.settingsList({
						title = role .. " · " .. title,
					}, rows)
				end

				local children = {
					ui.text("Lane models", { size = 14, color = "text-strong" }),
					ui.text("Pick a lane, then choose provider, model and effort. Changes apply from the lane's next model call and reset its prompt cache.", {
						size = 11,
						color = "text-weak",
						py = 2,
					}),
				}
				if not writable then
					table.insert(children, ui.text("This server is read-only; model switching is disabled.", {
						size = 11,
						color = "text-weak",
						py = 2,
					}))
				end
				if lane and rows then
					table.insert(children, rows)
				else
					table.insert(children, ui.text("No lanes for this session.", {
						size = 13,
						color = "text-weak",
						py = 8,
					}))
				end
				return ui.col({ w = "full", h = "full", scrollY = true, pad = 16, gap = 10, fill = "bg-base" }, children)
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
			table.insert(lines, ui.text("Reference cast (role defaults)", { size = 13, color = "text-strong", py = 6 }))
			table.insert(lines, ui.text("Switch a live lane in the Lane models tab.", { size = 11, color = "text-faint", pb = 4 }))
			for _, line in ROLES do
				table.insert(lines, ui.text("• " .. line, { size = 12, color = "text-weak", py = 2 }))
			end
			return ui.col({ w = "full", h = "full", scrollY = true, pad = 16, gap = 8, fill = "bg-base" }, {
				ui.text("Reusable context per lane", { size = 14, color = "text-strong" }),
				ui.text("Shipped as SPEC.md with this plugin.", { size = 11, color = "text-faint" }),
				table.unpack(lines),
			})
		end,
	})
end)
