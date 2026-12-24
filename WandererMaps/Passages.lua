local _, ns = ...

-- The crossings you learned by walking: where a character on foot or on a mount went from the map of one zone to the
-- map of another one (never on a taxi, a boat, a zeppelin, by a teleport, dead, in an instance or in the air). The
-- point of the world and the two maps are kept for the account; readings of the same crossing close together make one
-- (their mean and how many times it was seen), a few at most for a pair of zones, and a jump too long for the speed
-- of a walk between two readings is not a crossing. The guided route (Router.lua) walks from one zone to another
-- through a crossing known between them, else as the crow flies. Learned from events only: nothing runs between them.

local W = Wanderer
local U = W and W.Util
local Safe, Clean = U and U.Safe, U and U.Clean

local MERGE = 60 -- yards: readings this close are one crossing
local MOST = 6 -- crossings kept for a pair of zones
local COUNT_MOST = 999
local GROUND_MOST = 22 -- yards a second: faster is not a walk or a ride (a boat, a taxi, a fall)
local SPEED_MOST, SLACK = 22, 80 -- yards a second a jump may be, and what a reading's delay is worth in yards
local FRESH = 3600 -- seconds: an older reading of the zone left is no measure

local function Store() return U.Sub(ns.Data(), "passages") end

-- A pair of zones, whichever way it is crossed.
local function Key(a, b)
	if a > b then a, b = b, a end
	return a .. ":" .. b, a, b
end

local function Spot(spot)
	return type(spot) == "table" and tonumber(spot.wx) and tonumber(spot.wy) and tonumber(spot.n) and true or false
end

local placed = setmetatable({}, { __mode = "k" }) -- a crossing's place on the world's maps, worked out once

-- A crossing known: its zones, its point (the world's, as the route counts it), how many times it was seen.
-- Returns false when it is not kept (a jump too long, the same zone...).
function ns.AddPassage(a, b, wx, wy, instance)
	a, b = tonumber(a), tonumber(b)
	if not (a and b and a ~= b and tonumber(wx) and tonumber(wy)) then return false end
	local store = Store()
	local key, low, high = Key(a, b)
	local pair = store[key]
	if type(pair) ~= "table" or type(pair.spots) ~= "table" then
		pair = { a = low, b = high, spots = {} }
		store[key] = pair
	end
	local best, bestGap = nil, MERGE
	for _, spot in ipairs(pair.spots) do
		if Spot(spot) and spot.instance == instance then
			local gap = math.sqrt((spot.wx - wx) ^ 2 + (spot.wy - wy) ^ 2)
			if gap <= bestGap then best, bestGap = spot, gap end
		end
	end
	if best then
		best.wx = (best.wx * best.n + wx) / (best.n + 1)
		best.wy = (best.wy * best.n + wy) / (best.n + 1)
		best.n = math.min(COUNT_MOST, best.n + 1)
		best.t = time()
		placed[best] = nil
		return true
	end
	pair.spots[#pair.spots + 1] = { wx = wx, wy = wy, instance = instance, n = 1, t = time() }
	-- (past the most: the one seen least goes, the oldest of them)
	if #pair.spots > MOST then
		local worst = 1
		for at, spot in ipairs(pair.spots) do
			local other = pair.spots[worst]
			if (spot.n or 0) < (other.n or 0) or ((spot.n or 0) == (other.n or 0) and (spot.t or 0) < (other.t or 0)) then worst = at end
		end
		table.remove(pair.spots, worst)
	end
	return true
end

-- Whether two readings are one walk: the distance between them against what a walk covers in the time between.
function ns.PassagePlausible(before, now)
	local seconds = (tonumber(now.t) or 0) - (tonumber(before.t) or 0)
	if seconds < 0 or seconds > FRESH or before.instance ~= now.instance then return false end
	return math.sqrt((now.wx - before.wx) ^ 2 + (now.wy - before.wy) ^ 2) <= SPEED_MOST * seconds + SLACK
end

local function IsZone(map) return U.MapKind(map) == U.MAP_TYPES.zone end

-- A crossing read: you were on the map of one zone (before), now on the map of another (now); each { map, wx, wy,
-- instance, t }. True when it was learned.
function ns.LearnCrossing(before, now)
	if not (before and now) or before.map == now.map or not (IsZone(before.map) and IsZone(now.map)) then return false end
	if not ns.PassagePlausible(before, now) then return false end
	return ns.AddPassage(before.map, now.map, now.wx, now.wy, now.instance)
end

-- The crossings between two zones: { { wx, wy, instance, n } } (none: nil).
function ns.PassagesBetween(a, b)
	if not (tonumber(a) and tonumber(b)) then return nil end
	local pair = Store()[(Key(tonumber(a), tonumber(b)))]
	if type(pair) ~= "table" or type(pair.spots) ~= "table" or not pair.spots[1] then return nil end
	return pair.spots
end

-- Every crossing known: { { a, b, wx, wy, instance, n } } (the route's graph).
function ns.PassageList()
	local list = {}
	for _, pair in pairs(Store()) do
		if type(pair) == "table" and tonumber(pair.a) and tonumber(pair.b) and type(pair.spots) == "table" then
			for _, spot in ipairs(pair.spots) do
				if Spot(spot) then list[#list + 1] = { a = pair.a, b = pair.b, wx = spot.wx, wy = spot.wy, instance = spot.instance, n = spot.n, spot = spot } end
			end
		end
	end
	return list
end

-- A crossing's place on the world's maps: map, x, y (nil: the game does not place it).
function ns.PassagePlace(entry)
	local spot = entry.spot or entry
	local at = placed[spot]
	if at == nil then
		-- (the world's x and y as the game counts them, swapped from the route's)
		local map, x, y = U.WorldToMap(spot.instance, spot.wy, spot.wx)
		at = map and { map, x, y } or false
		placed[spot] = at
	end
	if not at then return nil end
	return at[1], at[2], at[3]
end

-- Whether you stand in a zone (on its map, or on a part of it).
function ns.InZone(zone)
	local map = zone and C_Map and Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	if not map then return false end
	return (ns.ZoneOf and ns.ZoneOf(map) or map) == zone
end

-- The look -------------------------------------------------------------------------------------------------------

local last -- where you were last read on foot: { map, wx, wy, instance, t }

-- A reading when one may be taken now: alive, outdoors, on your feet or a ground mount, moving.
local function Take()
	local settings = ns.Settings()
	if not (settings and settings.enabled and settings.passages ~= false) then return nil end
	if Clean(Safe(UnitIsDeadOrGhost, "player")) or Clean(Safe(IsInInstance)) or Clean(Safe(UnitOnTaxi, "player"))
		or Clean(Safe(IsFlying)) then return nil end
	local speed = Clean(Safe(GetUnitSpeed, "player"))
	if type(speed) ~= "number" or speed <= 0 or speed > GROUND_MOST then return nil end
	local px, py, here = ns.Here()
	local map = C_Map and Clean(Safe(C_Map.GetBestMapForUnit, "player"))
	if not (px and here and map) then return nil end
	return { map = ns.ZoneOf and ns.ZoneOf(map) or map, wx = px, wy = py, instance = here, t = GetTime() }
end

local function OnEvent(_, event)
	-- (a loading screen: nothing is learned from one side of it to the other)
	if event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_ENTERING_WORLD" then
		last = nil
		return
	end
	local now = Take()
	local before = last
	last = now
	if event == "ZONE_CHANGED_NEW_AREA" and before and now then ns.LearnCrossing(before, now) end
end

function ns.InitPassages()
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_LEAVING_WORLD", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", OnEvent)
end
