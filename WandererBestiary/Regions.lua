local _, ns = ...

-- The world cut into regions, the bestiary's chapters: each zone and dungeon with its creatures, how many you met and killed there, by
-- what you can do now (where you are, at your level, later, become easy, all met), and the one creature worth hunting next in it.
-- "Keep the surprise" holds here too: a creature it hides (ns.Hidden) is never the one proposed, only counted.

local W = Wanderer
local U = W and W.Util

local Clean = U and U.Clean

-- (the dungeons the data write by another area than the core's levels, tales and pictures: its inside, not its door)
local SAME = { [491] = 1717, [721] = 133, [1176] = 978, [1337] = 1517, [17803] = 1584, [17804] = 1583 }
local AHEAD = 3 -- (a creature that many levels above you is still a fair hunt)
local LEVELS = 60

local regions, byPlain

-- The levels of a place the core knows none of (a city, a battleground): those of most of its creatures.
local function Span(region)
	local known = W.ZoneLevels and W.ZoneLevels(region.area)
	if known and known.low then return known.low, known.high or known.low end
	local lows, highs = {}, {}
	for _, creature in ipairs(region.creatures) do lows[#lows + 1], highs[#highs + 1] = creature.low, creature.high end
	table.sort(lows)
	table.sort(highs)
	return lows[math.ceil(#lows * 0.1)], highs[math.ceil(#highs * 0.9)]
end

-- Every region, made once: { area (the core's), areas (the data's), name, plain, low, high, creatures }.
local function Regions()
	-- (none: the game had not named its places yet, asked again)
	if regions and regions[1] then return regions end
	regions, byPlain = {}, {}
	for _, creature in ipairs(ns.All()) do
		for _, area in ipairs(creature.zones) do
			local plain = ns.PlainArea(area)
			if plain and plain ~= "" then
				local region = byPlain[plain]
				if not region then
					region = { area = SAME[area] or area, areas = {}, name = U.AreaName(area), plain = plain, creatures = {} }
					byPlain[plain], regions[#regions + 1] = region, region
				end
				region.areas[area] = true
				if region.creatures[#region.creatures] ~= creature then region.creatures[#region.creatures + 1] = creature end
			end
		end
	end
	for _, region in ipairs(regions) do region.low, region.high = Span(region) end
	return regions
end

function ns.PlayerLevel() return Clean(U.Safe(UnitLevel, "player")) or 1 end

-- The zone you are in: its map, its name (plain), to find the creatures living there. A dungeon has no map of its own:
-- its name alone.
local function Here()
	local map = C_Map and Clean(U.Safe(C_Map.GetBestMapForUnit, "player"))
	local zone = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
	local info = map and U.Safe(C_Map.GetMapInfo, map)
	-- (a part of a zone: the zone around it)
	while type(info) == "table" and (Clean(info.mapType) or zone) > zone and Clean(info.parentMapID) do
		local parent = U.Safe(C_Map.GetMapInfo, Clean(info.parentMapID))
		if type(parent) ~= "table" then break end
		map, info = Clean(info.parentMapID), parent
	end
	local name = type(info) == "table" and U.PlainName(Clean(info.name)) or nil
	local real = U.PlainName(Clean(U.Safe(GetRealZoneText)))
	if Clean(U.Safe(IsInInstance)) then return nil, real end
	return map, name or real
end

-- The region you are in; nil in a place without any creature of ours.
function ns.RegionHere()
	local all = Regions()
	local map, name = Here()
	if name and byPlain[name] then return byPlain[name] end
	for _, region in ipairs(map and all or {}) do
		if U.MapOfArea(region.area) == map then return region end
	end
	return nil
end

function ns.RegionOf(area) Regions() return byPlain[ns.PlainArea(area) or false] end

local function Higher(a, b)
	if a.low ~= b.low then return a.low > b.low end
	return a.name < b.name
end
local function Lower(a, b)
	if a.low ~= b.low then return a.low < b.low end
	return a.name < b.name
end

-- The regions counted anew, in their groups: { { key ("here", "level", "later", "easy", "whole"), regions } }, the empty ones left out.
function ns.RegionGroups()
	local db, level, here = ns.Journal(), ns.PlayerLevel(), ns.RegionHere()
	local groups = { here = {}, level = {}, later = {}, easy = {}, whole = {} }
	for _, region in ipairs(Regions()) do
		region.met, region.killed, region.of = 0, 0, #region.creatures
		for _, creature in ipairs(region.creatures) do
			local kills = db.kills[creature.id]
			if kills or db.seen[creature.id] then region.met = region.met + 1 end
			if kills then region.killed = region.killed + 1 end
		end
		region.whole = region.met == region.of
		region.far = region.low > level
		local key = region == here and "here" or region.whole and "whole" or region.far and "later" or region.high < level and "easy" or "level"
		table.insert(groups[key], region)
	end
	local out = {}
	for _, key in ipairs({ "here", "level", "later", "easy", "whole" }) do
		table.sort(groups[key], (key == "level" or key == "easy") and Higher or Lower)
		if groups[key][1] then out[#out + 1] = { key = key, regions = groups[key] } end
	end
	return out
end

-- What to hunt next in a region: "hunt", creature, met (one never met, else met and never killed, the nearest to your level); "later",
-- level (nothing left but too strong for you); "secret", count (only those the surprise keeps); "done".
function ns.NextHunt(region)
	local db, level = ns.Journal(), ns.PlayerLevel()
	local best, least, later, secret
	for _, creature in ipairs(region.creatures) do
		if not db.kills[creature.id] then
			local met = db.seen[creature.id] ~= nil
			if ns.Hidden(creature, met) then secret = (secret or 0) + 1
			elseif creature.low > level + AHEAD then later = math.min(later or LEVELS, creature.low - AHEAD)
			else
				-- (one whose place is known first, an ordinary one before those that ask for a group)
				local cost = math.max(0, creature.low - level, level - creature.high) + (met and 100 or 0) + (creature.rank > 0 and 20 or 0)
					+ (region.areas[creature.place[3] or false] and 0 or 1000)
				if not least or cost < least then best, least = creature, cost end
			end
		end
	end
	if best then return "hunt", best, db.seen[best.id] ~= nil end
	if later or secret and region.low > level + AHEAD then return "later", math.max(later or 1, math.min(LEVELS, region.low)) end
	if secret then return "secret", secret end
	return "done"
end

-- A region's creatures: those you met (the ones you killed most first), then those still in shadow by level, the surprise's last.
function ns.RegionCreatures(region)
	local db, met, shadow = ns.Journal(), {}, {}
	for _, creature in ipairs(region.creatures) do
		local kills = db.kills[creature.id]
		local known = kills ~= nil or db.seen[creature.id] ~= nil
		table.insert(known and met or shadow, { id = creature.id, creature = creature, met = known, kills = kills or 0, hidden = ns.Hidden(creature, known) })
	end
	table.sort(met, function(a, b)
		if a.kills ~= b.kills then return a.kills > b.kills end
		if a.creature.low ~= b.creature.low then return a.creature.low < b.creature.low end
		return a.id < b.id
	end)
	table.sort(shadow, function(a, b)
		if a.hidden ~= b.hidden then return b.hidden end
		-- (hidden: in no order that would tell their levels)
		if not a.hidden and a.creature.low ~= b.creature.low then return a.creature.low < b.creature.low end
		return a.id < b.id
	end)
	return met, shadow
end

-- The two kinds of creatures most found there, in your language.
function ns.RegionKinds(region)
	if region.kinds then return region.kinds end
	local count, kinds = {}, {}
	for _, creature in ipairs(region.creatures) do
		if rawget(ns.LOCALES.enUS, "KIND_" .. creature.kind) then
			if not count[creature.kind] then kinds[#kinds + 1] = creature.kind end
			count[creature.kind] = (count[creature.kind] or 0) + 1
		end
	end
	table.sort(kinds, function(a, b)
		if count[a] ~= count[b] then return count[a] > count[b] end
		return a < b
	end)
	local words = {}
	for at = 1, math.min(2, #kinds) do words[at] = ns.L["KIND_" .. kinds[at]] end
	region.kinds = table.concat(words, ", ")
	return region.kinds
end
