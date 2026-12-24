local _, ns = ...

-- The marks of other addons on the atlas, which takes the big map's place (their own marks live on the game's map,
-- which it no longer shows): GatherMate2's nodes and HandyNotes' notes with all its plugins. Only their public
-- ways are used, while the atlas draws a map and only when they are loaded; none of their code or frames is
-- touched, and whatever they raise is caught: one broken plugin never breaks the atlas.

local U = Wanderer and Wanderer.Util

local MAX = 500 -- marks of other addons on one map (more: the panel says so)
local STEPS = 20000 -- most nodes one source is read through (a runaway iterator never hangs the game)
local BASE = 20 -- a mark's size in pixels before the other addon's own scale
local LEVEL = 13

local function Table(name)
	local value = rawget(_G, name)
	return type(value) == "table" and value or nil
end

local function InBounds(x, y) return type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1 end
local function Sized(scale, user)
	scale = (tonumber(scale) or 1) * (tonumber(user) or 1)
	return math.max(8, math.min(BASE * scale, 48))
end
local function Fade(alpha, user)
	return math.max(0, math.min((tonumber(alpha) or 1) * (tonumber(user) or 1), 1))
end

-- Whether one of them is loaded (the atlas shows its layer then).
function ns.OthersAvailable()
	return (Table("GatherMate2") or Table("HandyNotes")) ~= nil
end

-- What the pins do under the mouse: their own addon's (called as it calls them, the pin first).
local function Enter(pin)
	local data = pin.data
	if data and data.handler and data.handler.OnEnter then pcall(data.handler.OnEnter, pin, data.uiMapID, data.coord) end
end
local function Leave(pin)
	local data = pin.data
	if data and data.handler and data.handler.OnLeave then pcall(data.handler.OnLeave, pin, data.uiMapID, data.coord) end
end
local function Click(pin, button)
	local data = pin.data
	if data and data.handler and data.handler.OnClick then pcall(data.handler.OnClick, pin, button, false, data.uiMapID, data.coord) end
end

-- The count of marks taken for a map and whether some were left out.
local room, capped
local function Take()
	if room >= MAX then
		capped = true
		return false
	end
	room = room + 1
	return true
end

-- Every node as an iterator gives them (coord, value...): each step caught.
local function Each(iter, state, key, take)
	for _ = 1, STEPS do
		local ok, coord, a, b, c, d, e = pcall(iter, state, key)
		if not ok or coord == nil then return end
		key = coord
		if not take(coord, a, b, c, d, e) then return end
	end
end

-- GatherMate2: the nodes of its types shown and filtered as it shows them on its own world map.
local function FromGatherMate(list, map)
	local gm = Table("GatherMate2")
	if not (gm and type(gm.GetNodesForZone) == "function" and type(gm.db_types) == "table") then return end
	local profile = type(gm.db) == "table" and gm.db.profile
	-- (its own switch for the world map: off, none of its nodes are wanted here)
	if type(profile) ~= "table" or profile.showWorldMap == false then return end
	-- (which types show: its own display works them out again before its world map draws, from your settings and
	-- professions; the same call here, its own and harmless, so a map never opened in the game is not left stale)
	if type(gm.GetModule) == "function" then
		local ok, display = pcall(gm.GetModule, gm, "Display", true)
		if ok and type(display) == "table" and type(display.UpdateVisibility) == "function" then pcall(display.UpdateVisibility, display) end
	end
	local visible = gm.Visible
	if type(visible) ~= "table" then return end
	local zone = type(gm.phasing) == "table" and gm.phasing[map] or map
	local textures = type(gm.nodeTextures) == "table" and gm.nodeTextures or {}
	local replaced = type(gm.nodeIDReplacementMap) == "table" and gm.nodeIDReplacementMap or {}
	for _, kind in ipairs(gm.db_types) do
		if visible[kind] then
			local ok, iter, state, key = pcall(gm.GetNodesForZone, gm, zone, kind)
			if ok and type(iter) == "function" then
				Each(iter, state, key, function(coord, nodeID)
					if not Take() then return false end
					local okXY, x, y = pcall(gm.DecodeLoc, gm, coord)
					nodeID = replaced[nodeID] or nodeID
					local okName, name = pcall(gm.GetNameForNode, gm, kind, nodeID)
					name = okName and type(name) == "string" and name or nil
					if okXY and InBounds(x, y) then
						local texture = type(textures[kind]) == "table" and textures[kind][nodeID] or nil
						list[#list + 1] = { kind = "other", source = "GatherMate2", x = x, y = y, title = name, file = texture,
							size = Sized(1, profile.scale), alpha = Fade(1, profile.alpha), level = LEVEL, tip = { name },
							place = { map = map, x = x, y = y, title = name } }
					else
						room = room - 1
					end
					return true
				end)
			end
		end
	end
end

-- HandyNotes: every plugin it keeps enabled (its own notes are one of them), as its world map draws them.
local function FromHandyNotes(list, map)
	local hn = Table("HandyNotes")
	if not (hn and type(hn.plugins) == "table") then return end
	local profile = type(hn.db) == "table" and hn.db.profile
	if type(profile) ~= "table" or profile.enabled == false then return end
	local enabled = type(profile.enabledPlugins) == "table" and profile.enabledPlugins or {}
	local names = {}
	for name, handler in pairs(hn.plugins) do
		if type(handler) == "table" and type(handler.GetNodes2) == "function" and enabled[name] then names[#names + 1] = name end
	end
	table.sort(names, function(a, b) return tostring(a) < tostring(b) end)
	local hbd = U.Library("HereBeDragons-2.0")
	for _, name in ipairs(names) do
		local handler = hn.plugins[name]
		local ok, iter, state, key = pcall(handler.GetNodes2, handler, map, false)
		if ok and type(iter) == "function" then
			Each(iter, state, key, function(coord, uiMapID, icon, scale, alpha)
				if type(coord) ~= "number" then return true end
				if not Take() then return false end
				local okXY, x, y = pcall(hn.getXY, hn, coord)
				if not okXY then x, y = nil, nil end
				local from = type(uiMapID) == "number" and uiMapID or map
				-- (a mark of another map, a continent's plugin: carried onto this one)
				if from ~= map then
					local okMove, mx, my
					if x and hbd and hbd.TranslateZoneCoordinates then okMove, mx, my = pcall(hbd.TranslateZoneCoordinates, hbd, x, y, from, map) end
					x, y = nil, nil
					if okMove then x, y = mx, my end
				end
				if not InBounds(x, y) then
					room = room - 1
					return true
				end
				local data = { kind = "other", source = name, plugin = name, x = x, y = y, coord = coord, uiMapID = from, handler = handler,
					size = Sized(scale, profile.icon_scale), alpha = Fade(alpha, profile.icon_alpha), level = LEVEL,
					place = { map = map, x = x, y = y } }
				if type(icon) == "table" then
					data.file = icon.icon
					if icon.tCoordLeft then data.coords = { icon.tCoordLeft, icon.tCoordRight, icon.tCoordTop, icon.tCoordBottom } end
					if icon.r then data.tint = { icon.r, icon.g, icon.b, icon.a } end
				else
					data.file = icon
				end
				if type(handler.OnEnter) == "function" then data.enter = Enter end
				if type(handler.OnLeave) == "function" then data.leave = Leave end
				if type(handler.OnClick) == "function" then data.click = Click end
				list[#list + 1] = data
				return true
			end)
		end
	end
end

-- The marks of both on a map: list, and whether some were left out (past the most kept).
function ns.OtherPins(map)
	local list = {}
	room, capped = 0, false
	if not map then return list, false end
	ns.OthersListen()
	pcall(FromHandyNotes, list, map)
	pcall(FromGatherMate, list, map)
	return list, capped
end

-- When either changes its marks the atlas draws them again (soon: a burst of changes makes one look).
local soon
local function Changed()
	soon = soon or U.Debounce(0.5, function() if ns.AtlasOthersChanged then ns.AtlasOthersChanged() end end)
	soon()
end

local MESSAGES = { "GatherMate2NodeAdded", "GatherMate2NodeDeleted", "GatherMate2ConfigChanged", "GatherMate2DataImport",
	"GatherMate2Cleanup", "HandyNotes_NotifyUpdate" }
local listener, listening = {}, false
-- Their own messages (through AceEvent, which they use to tell the game's map): looked for once they are loaded.
function ns.OthersListen()
	if listening or not ns.OthersAvailable() then return end
	local ace = U.Library("AceEvent-3.0")
	if not (ace and type(ace.RegisterMessage) == "function") then return end
	listening = true
	for _, message in ipairs(MESSAGES) do pcall(ace.RegisterMessage, listener, message, Changed) end
end
