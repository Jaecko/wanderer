local _, ns = ...

-- Where the herbs and the veins grow, for the Maps module (the atlas and the minimap): GatherData.lua holds the places by
-- packs, read the first time they are asked for. Only the trades you have count: herbs for an herbalist, veins for a
-- miner; what your rank cannot gather yet is told apart (and left out unless you asked for it).

local L = ns.L
local W = Wanderer
local U = W and W.Util

local HERBALISM, MINING = 182, 186 -- (the skill lines)
local KINDS = { [HERBALISM] = 1, [MINING] = 2 } -- (1 herb, 2 ore)
local KIND_NAMES = { [1] = "herb", [2] = "ore" }
local AHEAD = 50 -- skill points above your rank still shown, grayed, when you asked for them
local REDRAWN = { -- the old map's bounds of the maps Forever redrew: { continent, min x, min y, max x, max y }
	[1519] = { 0, -9175.2, 36.7, -8278.9, 1381 }, [215] = { 1, -3697.9, -3089.6, -272.9, 2048 },
	[139] = { 0, 1218.8, -6056.3, 3800, -2185.4 }, [44] = { 0, -10022.9, -3741.7, -8575, -1570.8 },
}
local EMPTY = {}

local Read = U and U.ReadSource

local data
local function Data()
	if not data then
		data = Read(ns.GATHER_SOURCE) or { t = {}, s = {} }
		ns.GATHER_SOURCE = nil
	end
	return data
end
ns.GatherData = Data

-- Whether this addon is on (Wanderer's settings answer for it, and its own switch is on).
local function Live() return W and W.Settings and W.Settings("professions") ~= nil and ns.On() end

-- Your gathering trades: { { kind = 1 | 2, name, rank } } (none: nothing to show anywhere).
function ns.GatherJobs()
	local jobs = {}
	if not (Live() and U and U.Professions) then return jobs end
	for _, known in ipairs(U.Professions()) do
		local kind = known.line and KINDS[known.line]
		if kind then jobs[#jobs + 1] = { kind = kind, name = known.name, rank = known.rank or 0 } end
	end
	return jobs
end

-- A place of the old map Forever redrew, on the new one (0 to 1): nil when the game cannot say.
local function Redrawn(old, x, y, map)
	local wy, wx = old[5] - (x / 100) * (old[5] - old[3]), old[4] - (y / 100) * (old[4] - old[2])
	local _, mx, my = U.WorldToMap(old[1], wx, wy, map)
	return mx, my
end

local seen = {} -- map -> { { type, x, y (0 to 1) } } (every node of the data on it, made once)
local function Nodes(map)
	if seen[map] then return seen[map] end
	local list = {}
	local places = Data().s
	local resolved, failed = 0, false
	for index = 1, #(Data().t) do
		local entry = places[index] or EMPTY
		for at = 1, #entry, 2 do
			local zone, points = entry[at], entry[at + 1]
			local zoneMap = U.MapOfArea(math.abs(zone))
			if zoneMap then resolved = resolved + 1 end
			if zoneMap == map then
				-- (a zone written negative: already on the map Forever redrew)
				local old = zone > 0 and REDRAWN[zone]
				for p = 1, #points, 2 do
					local x, y = points[p] / 100, points[p + 1] / 100
					if old then
						x, y = Redrawn(old, points[p], points[p + 1], map)
						if not x then failed = true end
					end
					if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then list[#list + 1] = { index, x, y } end
				end
			end
		end
	end
	-- (kept once complete: the game answered for the zones, and for every place of an old map; else asked again)
	if resolved > 0 and not failed then seen[map] = list end
	return list
end

-- A kind of node's name in the game's language (the node's own, "Filon de cuivre"); nil for a language the data
-- does not have (then the game's name of what it gives, else the English one).
local LOCALE_OF = { esMX = "esES", enGB = "enUS" }
local function LocalName(index)
	local locale = GetLocale and GetLocale() or "enUS"
	local all = Data().n
	local list = type(all) == "table" and all[LOCALE_OF[locale] or locale]
	return list and list[index] or nil
end

-- A kind's name as the player reads it. An herb is named as the plant it gives: the game's own word, in its
-- language (asked of the game once, see AskNames). A vein is not an item: the data's word in that language when
-- it has one of its own (some languages of the data kept English words), else the name of the ore it gives.
local function KindName(index, kind, item, english)
	if kind == 1 then return U.ItemName(item) or LocalName(index) or english end
	local own = LocalName(index)
	local locale = GetLocale and GetLocale() or "enUS"
	if own and (own ~= english or locale == "enUS" or locale == "enGB") then return own end
	return U.ItemName(item) or own or english
end

-- The game is asked once for the herbs' names, for a character that gathers: they are known when a map is drawn.
local asked = false
local function AskNames()
	if asked then return end
	asked = true
	for _, kind in ipairs(Data().t) do U.LoadItem(kind[2]) end
end

-- The continent of a zone, as the game has it (nil: none, or the game cannot say).
local function Continent(map)
	local types, info = Enum and Enum.UIMapType, C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
	while types and info and info.parentMapID and info.parentMapID > 0 do
		local parent = info.parentMapID
		info = C_Map.GetMapInfo(parent)
		if info and info.mapType == types.Continent then return parent end
	end
end

-- The kinds that truly grow on a zone ({ [type] = true }): the data also holds, on a zone's map, the places at its
-- edge that are the neighbour's. One place on the zone's own land is enough. nil (nothing left out) while the game
-- cannot say.
local inland = {}
local function Inland(map, nodes)
	if inland[map] then return inland[map] end
	local continent = Continent(map)
	if not (continent and C_Map.GetMapInfoAtPosition and C_Map.GetMapRectOnMap) then return end
	local left, right, top, bottom = C_Map.GetMapRectOnMap(map, continent)
	if not (left and right and top and bottom) then return end
	local found
	for _, node in ipairs(nodes) do
		if not (found and found[node[1]]) then
			local info = C_Map.GetMapInfoAtPosition(continent, left + node[2] * (right - left), top + node[3] * (bottom - top))
			-- (a city or a cave of the zone counts as the zone)
			while info and info.mapID ~= map do info = info.parentMapID and C_Map.GetMapInfo(info.parentMapID) end
			if info then
				found = found or {}
				found[node[1]] = true
			end
		end
	end
	-- (kept once the places are all read)
	if found and seen[map] == nodes then inland[map] = found end
	return found
end

-- The gathering spots of a map, for your trades: { { kind = "herb" | "ore", item, name, job, skill, x, y (0 to 1), reachable } }.
-- reachable: your rank gathers it now; the ones a little above it only when asked for (the setting).
function ns.GatherSpots(map)
	local out = {}
	local jobs = ns.GatherJobs()
	if not (map and jobs[1] and U) then return out end
	local byKind = {}
	for _, job in ipairs(jobs) do byKind[job.kind] = job end
	AskNames()
	local ahead = ns.Settings().gatherAhead == true
	local types = Data().t
	local names = {}
	for _, node in ipairs(Nodes(map)) do
		local kind, item, skill, label = unpack(types[node[1]])
		local job = byKind[kind]
		if job and (skill <= job.rank or (ahead and skill <= job.rank + AHEAD)) then
			if names[node[1]] == nil then names[node[1]] = KindName(node[1], kind, item, label) end
			out[#out + 1] = { kind = KIND_NAMES[kind], item = item, name = names[node[1]], job = job.name, skill = skill,
				x = node[2], y = node[3], reachable = skill <= job.rank }
		end
	end
	return out
end

-- What grows on a map for your trades, whatever your rank (herbs first): { { kind = "herb" | "ore", job, rank,
-- nodes = { { name, skill } } (by rank asked) } }; a trade with nothing on that map is left out.
function ns.GatherZone(map)
	local out = {}
	local jobs = ns.GatherJobs()
	if not (map and jobs[1]) then return out end
	table.sort(jobs, function(a, b) return a.kind < b.kind end)
	AskNames()
	local types, nodes = Data().t, Nodes(map)
	local grows = Inland(map, nodes)
	for _, job in ipairs(jobs) do
		local list, known = {}, {}
		for _, node in ipairs(nodes) do
			local kind, item, skill, label = unpack(types[node[1]])
			if kind == job.kind and (not grows or grows[node[1]]) then
				local name = KindName(node[1], kind, item, label)
				local entry = known[name]
				if not entry then
					known[name] = { name = name, skill = skill }
					list[#list + 1] = known[name]
				elseif skill < entry.skill then
					entry.skill = skill
				end
			end
		end
		table.sort(list, function(a, b)
			if a.skill ~= b.skill then return a.skill < b.skill end
			return a.name < b.name
		end)
		if list[1] then out[#out + 1] = { kind = KIND_NAMES[job.kind], job = job.name, rank = job.rank, nodes = list } end
	end
	return out
end

-- What each node gives, by item: { [item] = { kind = "herb" | "ore", skill, name } } (the lowest rank when several nodes give
-- the same item). The Maps module tells a gathered item from the others by it, and names a place it learned.
function ns.GatherKinds()
	local out = {}
	for index, node in ipairs(Data().t) do
		local kind, item, skill, label = unpack(node)
		local known = out[item]
		if not known or skill < known.skill then out[item] = { kind = KIND_NAMES[kind], skill = skill, name = KindName(index, kind, item, label) } end
	end
	return out
end

-- A node's skill asked, by its name in the game's tooltip: { [name] = { [kind] = skill } } (the lowest when several
-- kinds share a name). Made again while a herb's name is not known by the game yet.
local byName, namesComplete
local function SkillOfName(name, kind)
	if not namesComplete then
		byName, namesComplete = {}, true
		for index, node in ipairs(Data().t) do
			local nodeKind, item, skill, label = unpack(node)
			if nodeKind == 1 and not U.ItemName(item) then namesComplete = false end
			for _, word in ipairs({ KindName(index, nodeKind, item, label), LocalName(index) or label, label }) do
				local kinds = byName[word] or {}
				byName[word] = kinds
				if not kinds[nodeKind] or skill < kinds[nodeKind] then kinds[nodeKind] = skill end
			end
		end
	end
	return byName[name] and byName[name][kind]
end

-- The color of a gathering skill against the node, as for a recipe: red (not yet), orange (a point each time), yellow
-- (likely), green (rare), grey (no more points).
local GATHER_STEPS = { { 25, "orange" }, { 50, "yellow" }, { 100, "green" } } -- (points above the skill asked)
function ns.GatherColor(rank, skill)
	if rank < skill then return "red" end
	for _, step in ipairs(GATHER_STEPS) do
		if rank < skill + step[1] then return step[2] end
	end
	return "grey"
end

-- Hovering an herb or a vein (Wanderer's label asks): for your trade of that skill line, { skill, color, word, r, g, b };
-- nil for a trade you do not have or a node the data does not know. written: the skill the game's own line wrote, first.
function ns.GatherTip(name, line, written)
	local kind = KINDS[line]
	if not (kind and type(name) == "string" and U) then return nil end
	local job
	for _, known in ipairs(ns.GatherJobs()) do
		if known.kind == kind then job = known end
	end
	if not job then return nil end
	AskNames()
	local skill = tonumber(written) or SkillOfName(name, kind)
	if not skill then return nil end
	local color = ns.GatherColor(job.rank, skill)
	local r, g, b = unpack(ns.SKILL_COLORS[color])
	local word = color == "red" and L.COLOR_RED:format(skill) or L["COLOR_" .. color:upper()]
	return { skill = skill, rank = job.rank, color = color, word = word, r = r, g = g, b = b }
end

_G.WandererProfessions = { IsOn = function() return Live() and true or false end, GatherJobs = function() return ns.GatherJobs() end, GatherSpots = function(map) return ns.GatherSpots(map) end,
	GatherKinds = function() return Live() and ns.GatherKinds() or {} end, GatherZone = function(map) return ns.GatherZone(map) end,
	GatherTip = function(name, line, written) return ns.GatherTip(name, line, written) end,
	-- (spell -> { name = true }: who in the guild said they can make it, this session)
	GuildAnswers = function() return Live() and ns.GuildAnswersAll and ns.GuildAnswersAll() or {} end,
	-- (the recipes this character learned, as the game showed them: their spell ids, for the Guilds module's sharing)
	KnownRecipes = function()
		local out = {}
		if not Live() then return out end
		for _, book in pairs(ns.DB and ns.DB().seen or {}) do
			for id, row in pairs(type(book) == "table" and book.recipes or {}) do
				if type(row) == "table" and row.l then out[#out + 1] = id end
			end
		end
		table.sort(out)
		return out
	end,
	-- (what this character can make, for the Auction module's page of where the money is: { id (the item), made, name, trade, reagents,
	-- can (how many now), open(), shop() })
	Crafts = function() return Live() and ns.LearnedCrafts() or nil end,
	-- (the merchants' rare stock, opened on an item)
	OpenRare = function(item) if Live() then ns.OpenRare(item) end end }

-- The setting changed: the maps draw their spots again (the Maps module, when it is there).
function ns.GatherChanged()
	local maps = _G.WandererMaps
	if type(maps) == "table" and maps.GatherChanged then maps.GatherChanged() end
end

-- (a character that gathers: the herbs' names asked of the game a moment after arriving, before any map is drawn)
local arrival = CreateFrame("Frame")
arrival:RegisterEvent("PLAYER_ENTERING_WORLD")
arrival:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_ENTERING_WORLD")
	C_Timer.After(8, function() if ns.GatherJobs()[1] then AskNames() end end)
end)
