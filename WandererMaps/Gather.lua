local _, ns = ...

-- Where the herbs and the veins grow, from the Professions module (its public table: GatherJobs, GatherSpots), drawn on the
-- atlas (a layer) and on the minimap (Minimap.lua). One setting, per character, for both (settings.gather, the layer's
-- button and the option are the same switch). Only the trades you have: nothing at all (and no layer offered) with
-- neither herbalism nor mining, or without the Professions module. A trade learned, forgotten or a rank gained is
-- followed from the game's skill event.

local W = Wanderer
local U = W and W.Util

local ATLAS_MOST = 400 -- marks of the atlas on one map (the confirmed and the near ones first)
local ICONS = { herb = "Interface\\Icons\\Trade_Herbalism", ore = "Interface\\Icons\\Trade_Mining" }
ns.GATHER_ICONS = ICONS

local function Api()
	local found = _G.WandererProfessions
	return type(found) == "table" and found.GatherSpots and found.GatherJobs and found or nil
end

local jobs -- the gathering trades you have (read again when the skills change)
local function Jobs()
	if jobs == nil then
		local api = Api()
		local ok, found = pcall(function() return api and api.GatherJobs() end)
		jobs = ok and type(found) == "table" and found or {}
	end
	return jobs
end

-- The layer can be offered: the Maps module on, the Professions module there, a gathering trade learned.
function ns.GatherAvailable()
	local settings = ns.Settings()
	return settings and settings.enabled and Api() ~= nil and Jobs()[1] ~= nil or false
end

-- The one switch: offered, and not turned off.
function ns.GatherOn()
	local settings = ns.Settings()
	return ns.GatherAvailable() and settings.gather ~= false
end

-- (written in every profile of this character, as the option's check box does)
function ns.GatherToggle()
	if not ns.Settings() then return end
	local function Flip() local settings = ns.Settings() if settings then settings.gather = settings.gather == false end end
	W.ChangeEverywhere(Flip)
	ns.GatherChanged()
end

-- The gathering trades you have (for the tour and the places learned).
function ns.GatherJobList() return Jobs() end

-- The spots of a map, for your trades: the Professions module's (nothing when it fails), each with its key (GatherAssist.lua
-- keeps what is known of it), and the places you or your other characters found that the data does not have.
function ns.GatherSpotsIn(map)
	local api = map and Api()
	if not api then return {} end
	local ok, list = pcall(api.GatherSpots, map)
	list = ok and type(list) == "table" and list or {}
	for _, spot in ipairs(list) do spot.key = ns.GatherKey(map, spot.item, spot.x, spot.y) end
	for _, spot in ipairs(ns.GatherLearnedOn(map)) do list[#list + 1] = spot end
	return list
end

-- What grows on a map for your trades, whatever your rank (World.lua's zone facts): the Professions module's
-- GatherZone, empty without it.
function ns.GatherZoneOn(map)
	local api = map and Api()
	if not (api and api.GatherZone) then return {} end
	local ok, list = pcall(api.GatherZone, map)
	return ok and type(list) == "table" and list or {}
end

-- (the same, while the one switch is on)
function ns.GatherSpotsOn(map)
	if not (map and ns.GatherOn()) then return {} end
	return ns.GatherSpotsIn(map)
end

local capped = false
local view -- what the atlas last showed: { map, any = a place worth a tour } (GatherAssist.lua's tour button)
function ns.GatherNoCap() capped = false view = nil end
function ns.GatherCapped() return capped and ns.GatherOn() end
function ns.GatherView() return view end

local ZOOM_NEAR = 1.6 -- (the atlas's zoom where the small places come)
local AROUND = 0.07 -- (a spot this close to you, in the map's own width, is drawn at any zoom)
local DOT = "Interface\\Buttons\\WHITE8X8"
-- (on the minimap the tint alone tells an herb from a vein: a pair for each colour-vision mode)
local TINTS = {
	normal = { herb = { 0.62, 0.9, 0.6 }, ore = { 0.85, 0.8, 0.65 } },
	redgreen = { herb = { 0.5, 0.75, 1 }, ore = { 0.9, 0.82, 0.55 } },
	blueyellow = { herb = { 0.4, 0.9, 0.5 }, ore = { 0.95, 0.7, 0.8 } },
}
function ns.GatherTint(kind)
	local set = W.Skin.ModeSet(TINTS)
	return set[kind] or set.herb
end
local STATE_WORDS = { confirmed = "GATHER_STATE_CONFIRMED", back = "GATHER_STATE_BACK", empty = "GATHER_STATE_EMPTY", taken = "GATHER_STATE_TAKEN" }

-- One spot as a mark of the atlas, by what is known of it: a confirmed one is a real icon; the data's own, only a
-- small pale dot (drawn from a closer zoom, or at once when it is around you); a gathered one is grayed away.
local function Mark(spot, state, around, map)
	local line = ("%s %d"):format(spot.job or "", spot.skill or 0)
	local tip = { spot.name, ns.TipLine(line, spot.reachable and "blue" or "muted") }
	local words = STATE_WORDS[state] and ns.L[STATE_WORDS[state]]
	if words then tip[#tip + 1] = ns.TipLine(words, "soft") end
	local data = { kind = "other", source = "Wanderer", gatherKind = spot.kind, x = spot.x, y = spot.y, title = spot.name, level = 8, tip = tip,
		place = { map = map, x = spot.x, y = spot.y, title = spot.name } }
	if state == "confirmed" or state == "taken" or state == "back" then
		data.file, data.coords, data.size = ICONS[spot.kind], { 0.08, 0.92, 0.08, 0.92 }, state == "confirmed" and 16 or 13
		data.faded = state ~= "confirmed" or not spot.reachable
		data.alpha = state == "confirmed" and (spot.reachable and 1 or 0.75) or (state == "taken" and 0.4 or 0.8)
		data.least = state ~= "confirmed" and not around and ZOOM_NEAR or nil
	else
		local tint = ns.GatherTint(spot.kind)
		data.file, data.size, data.tint = DOT, state == "empty" and 5 or 6, { tint[1], tint[2], tint[3], 1 }
		data.alpha = state == "empty" and 0.4 or (spot.reachable and 0.72 or 0.45)
		data.least = not around and ZOOM_NEAR or nil
	end
	return data
end

-- The marks of the atlas on a map, for DrawLayers: the confirmed places first, then the ones around you, then the
-- rest.
function ns.GatherAtlasPins(map)
	capped = false
	view = nil
	local spots = ns.GatherSpotsOn(map)
	if not spots[1] then return {} end
	local hereMap, hx, hy = U.HereOnMap()
	local ranks, any = { {}, {}, {}, {} }, false
	for _, spot in ipairs(spots) do
		local state = ns.GatherState(spot)
		local around = hereMap == map and hx and (spot.x - hx) ^ 2 + (spot.y - hy) ^ 2 <= AROUND * AROUND
		local rank = state == "confirmed" and 1 or (around and 2) or ((state == "taken" or state == "back" or state == "empty") and 3) or 4
		local at = ranks[rank]
		at[#at + 1] = Mark(spot, state, around, map)
		if state ~= "taken" and state ~= "empty" then any = true end
	end
	view = { map = map, any = any }
	local list = {}
	for _, group in ipairs(ranks) do
		for _, data in ipairs(group) do
			if #list >= ATLAS_MOST then capped = true break end
			list[#list + 1] = data
		end
	end
	return list
end

-- What your gathering trades are, as a word: kind and rank of each (a weapon skill or cooking gained is not one).
local signature
local function Signature()
	local parts = {}
	for _, job in ipairs(Jobs()) do parts[#parts + 1] = tostring(job.kind) .. ":" .. tostring(job.rank) end
	table.sort(parts)
	return table.concat(parts, ",")
end

-- A change (the switch, a trade, a rank): the atlas and the minimap draw again.
function ns.GatherChanged()
	jobs = nil
	ns.GatherForget()
	signature = Signature()
	-- (the switch off, or the trade lost: a tour going on is ended, its button would be gone)
	if ns.GatherTourActive and not ns.GatherOn() and ns.GatherTourActive() then ns.GatherTourStop() end
	local window = ns.AtlasFrame and ns.AtlasFrame()
	if window and window:IsShown() and ns.AtlasRefresh then ns.AtlasRefresh() end
	if ns.RefreshMinimap then ns.RefreshMinimap() end
	-- (the words beside the zone's name on the game's map)
	if ns.RefreshWorld then ns.RefreshWorld() end
end

-- The game's skills changed: nothing is done unless a gathering trade or its rank did.
function ns.GatherSkillsChanged()
	jobs = nil
	if Signature() ~= signature then ns.GatherChanged() end
end

local soon
local function Skills()
	soon = soon or U.Debounce(1, ns.GatherSkillsChanged)
	soon()
end
-- (listened to once the Maps module starts, not at load)
function ns.InitGather()
	local events = CreateFrame("Frame")
	events:RegisterEvent("SKILL_LINES_CHANGED")
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:SetScript("OnEvent", Skills)
end
